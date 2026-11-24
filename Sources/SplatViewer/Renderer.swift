import Foundation
import Metal
import simd

/// Must match `Uniforms` in Shaders.metal.
struct Uniforms {
    var view: simd_float4x4
    var viewport: SIMD2<Float>
    var focal: Float
    var near: Float
}

/// Must match `SortUniforms` in Shaders.metal.
struct SortUniforms {
    var depthRow: SIMD4<Float>
    var count: UInt32
    var shift: UInt32 = 0
    var groupCount: UInt32
    var superCount: UInt32
    var keyScale: Float
}

/// Draws a splat cloud as one instanced quad per splat, blended back to front.
/// The depth sort runs on the GPU as compute passes ahead of the draw.
final class Renderer {
    static let colorFormat: MTLPixelFormat = .bgra8Unorm   // blend in display space, as trained
    static let background = MTLClearColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1)

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    // Depth sort kernels, see Shaders.metal.
    private let keysKernel: MTLComputePipelineState
    private let histogramKernel: MTLComputePipelineState
    private let blockOffsetsKernel: MTLComputePipelineState
    private let superOffsetsKernel: MTLComputePipelineState
    private let digitOffsetsKernel: MTLComputePipelineState
    private let scatterKernel: MTLComputePipelineState
    private static let sortGroup = 256      // must match SORT_GROUP
    private static let sortRadix = 256      // must match SORT_RADIX
    private static let sortSuper = 256      // must match SORT_SUPER
    private static let sortPasses = 3       // 8 bits each over a 24-bit key
    private static let sortKeyMax: Float = 16_777_215

    private var splatBuffer: MTLBuffer?
    private var count = 0
    private var sortGroups = 0              // thread groups covering all splats
    private var sortSupers = 0              // runs of sortSuper groups
    private var center = SIMD3<Float>.zero  // bounding sphere, for the key range
    private var radius: Float = 1

    // Sort keys and splat indices, each as a pair the passes ping-pong between.
    private var keyBuffers: [MTLBuffer] = []
    private var indexBuffers: [MTLBuffer] = []
    private var sortedIndices: MTLBuffer { indexBuffers[Renderer.sortPasses % 2] }
    private var tableBuffer: MTLBuffer?     // per group and digit: counts, then offsets
    private var superBuffer: MTLBuffer?     // per run and digit: totals, then offsets
    private var totalsBuffer: MTLBuffer?    // per digit: totals, then offsets
    private var sortedView: simd_float4x4?

    init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw LoadError("Could not create a Metal command queue.") }
        self.queue = queue

        // Shaders.metal is compiled to default.metallib at build time.
        let library = try device.makeDefaultLibrary(bundle: Bundle.module)

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "splatVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "splatFragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = Renderer.colorFormat
        attachment.isBlendingEnabled = true                  // premultiplied "over"
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)

        func kernel(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else {
                throw LoadError("Shader function \(name) is missing.")
            }
            return try device.makeComputePipelineState(function: function)
        }
        keysKernel = try kernel("sortKeys")
        histogramKernel = try kernel("sortHistogram")
        blockOffsetsKernel = try kernel("sortBlockOffsets")
        superOffsetsKernel = try kernel("sortSuperOffsets")
        digitOffsetsKernel = try kernel("sortDigitOffsets")
        scatterKernel = try kernel("sortScatter")
        guard min(histogramKernel.maxTotalThreadsPerThreadgroup,
                  scatterKernel.maxTotalThreadsPerThreadgroup) >= Renderer.sortGroup else {
            throw LoadError("This GPU cannot run thread groups of \(Renderer.sortGroup) for the depth sort.")
        }
    }

    func setCloud(_ cloud: SplatCloud) throws {
        let splatBytes = cloud.count * MemoryLayout<GPUSplat>.stride
        let wordBytes = cloud.count * MemoryLayout<UInt32>.stride
        let groups = (cloud.count + Renderer.sortGroup - 1) / Renderer.sortGroup
        let supers = (groups + Renderer.sortSuper - 1) / Renderer.sortSuper
        guard let splats = cloud.splats.withUnsafeBytes({
            device.makeBuffer(bytes: $0.baseAddress!, length: splatBytes, options: .storageModeShared)
        }) else { throw LoadError("Could not allocate GPU memory for \(cloud.count) splats.") }
        func words(_ bytes: Int) throws -> MTLBuffer {
            guard let buffer = device.makeBuffer(length: bytes, options: .storageModeShared) else {
                throw LoadError("Could not allocate GPU memory for the depth sort.")
            }
            return buffer
        }
        keyBuffers = [try words(wordBytes), try words(wordBytes)]
        indexBuffers = [try words(wordBytes), try words(wordBytes)]
        tableBuffer = try words(groups * Renderer.sortRadix * MemoryLayout<UInt32>.stride)
        superBuffer = try words(supers * Renderer.sortRadix * MemoryLayout<UInt32>.stride)
        totalsBuffer = try words(Renderer.sortRadix * MemoryLayout<UInt32>.stride)
        sortGroups = groups
        sortSupers = supers
        center = cloud.bounds.center
        radius = cloud.splats.reduce(Float(1e-6)) { max($0, simd_distance($1.position.xyz, center)) }
        splatBuffer = splats
        count = cloud.count
        sortedView = nil
    }

    /// Encodes one frame into `pass` and returns the command buffer, uncommitted,
    /// so the caller can present a drawable or read the texture back.
    func draw(camera: Camera, pass: MTLRenderPassDescriptor, size: SIMD2<Float>) -> MTLCommandBuffer? {
        guard let commands = queue.makeCommandBuffer() else { return nil }
        let visible = splatBuffer != nil && count > 0 && size.x > 0 && size.y > 0
        let view = camera.viewMatrix
        // The order only changes when the camera does. Command buffers run in
        // the order they are committed, so reusing the sort buffers is safe.
        if visible, sortedView != view {
            encodeSort(view: view, into: commands)
            sortedView = view
        }
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if visible {
            var uniforms = Uniforms(view: view, viewport: size,
                                    focal: size.y / (2 * tan(camera.fovY / 2)),
                                    near: camera.distance * 0.01)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(splatBuffer, offset: 0, index: 0)
            encoder.setVertexBuffer(sortedIndices, offset: 0, index: 1)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        encoder.endEncoding()
        return commands
    }

    /// Encodes the radix sort: one pass to build the keys, then per byte of the
    /// key a histogram, three offset scans and a scatter. Leaves the splat
    /// indices in `sortedIndices`, farthest first.
    private func encodeSort(view: simd_float4x4, into commands: MTLCommandBuffer) {
        guard let encoder = commands.makeComputeCommandEncoder() else { return }
        // Keys cover the depth range of the bounding sphere, far (0) to near.
        let row = SIMD3(view[0][2], view[1][2], view[2][2])
        var uniforms = SortUniforms(depthRow: SIMD4(row, radius - simd_dot(row, center)),
                                    count: UInt32(count),
                                    groupCount: UInt32(sortGroups), superCount: UInt32(sortSupers),
                                    keyScale: Renderer.sortKeyMax / (2 * radius))
        let uniformBytes = MemoryLayout<SortUniforms>.stride

        func run(_ kernel: MTLComputePipelineState, threads: Int, by height: Int = 1) {
            encoder.setComputePipelineState(kernel)
            encoder.dispatchThreads(
                MTLSize(width: threads, height: height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: kernel.threadExecutionWidth, height: 1, depth: 1))
        }
        // Whole groups only, so that every digit has a thread in every group.
        func runGroups(_ kernel: MTLComputePipelineState) {
            encoder.setComputePipelineState(kernel)
            encoder.dispatchThreadgroups(
                MTLSize(width: sortGroups, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: Renderer.sortGroup, height: 1, depth: 1))
        }

        encoder.setBuffer(splatBuffer, offset: 0, index: 0)
        encoder.setBuffer(keyBuffers[0], offset: 0, index: 1)
        encoder.setBuffer(indexBuffers[0], offset: 0, index: 2)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 3)
        run(keysKernel, threads: count)

        for pass in 0..<Renderer.sortPasses {
            let source = pass % 2, target = 1 - source
            uniforms.shift = UInt32(pass * 8)

            encoder.setBuffer(keyBuffers[source], offset: 0, index: 0)
            encoder.setBuffer(tableBuffer, offset: 0, index: 1)
            encoder.setBytes(&uniforms, length: uniformBytes, index: 2)
            runGroups(histogramKernel)

            encoder.setBuffer(tableBuffer, offset: 0, index: 0)
            encoder.setBuffer(superBuffer, offset: 0, index: 1)
            encoder.setBytes(&uniforms, length: uniformBytes, index: 2)
            run(blockOffsetsKernel, threads: sortSupers, by: Renderer.sortRadix)

            encoder.setBuffer(superBuffer, offset: 0, index: 0)
            encoder.setBuffer(totalsBuffer, offset: 0, index: 1)
            encoder.setBytes(&uniforms, length: uniformBytes, index: 2)
            run(superOffsetsKernel, threads: Renderer.sortRadix)

            encoder.setBuffer(totalsBuffer, offset: 0, index: 0)
            run(digitOffsetsKernel, threads: 1)

            encoder.setBuffer(keyBuffers[source], offset: 0, index: 0)
            encoder.setBuffer(indexBuffers[source], offset: 0, index: 1)
            encoder.setBuffer(keyBuffers[target], offset: 0, index: 2)
            encoder.setBuffer(indexBuffers[target], offset: 0, index: 3)
            encoder.setBuffer(tableBuffer, offset: 0, index: 4)
            encoder.setBuffer(superBuffer, offset: 0, index: 5)
            encoder.setBuffer(totalsBuffer, offset: 0, index: 6)
            encoder.setBytes(&uniforms, length: uniformBytes, index: 7)
            runGroups(scatterKernel)
        }
        encoder.endEncoding()
    }

    /// Runs the sort on its own and checks the result on the CPU: every splat
    /// must appear exactly once, in far-to-near order. Returns the GPU time.
    func verifySort(camera: Camera) -> (sorted: Bool, gpuSeconds: Double)? {
        guard let splatBuffer, count > 0, let commands = queue.makeCommandBuffer() else { return nil }
        let view = camera.viewMatrix
        encodeSort(view: view, into: commands)
        commands.commit()
        commands.waitUntilCompleted()
        sortedView = view

        let splats = splatBuffer.contents().bindMemory(to: GPUSplat.self, capacity: count)
        let order = sortedIndices.contents().bindMemory(to: UInt32.self, capacity: count)
        let row = SIMD3(view[0][2], view[1][2], view[2][2])
        // Allow for the 24-bit key steps and for CPU/GPU rounding differences.
        let tolerance = (2 * radius + camera.distance) * 2e-6
        var seen = [Bool](repeating: false, count: count)
        var farthest = -Float.infinity
        var sorted = true
        for i in 0..<count {
            let index = Int(order[i])
            guard index < count, !seen[index] else { sorted = false; break }
            seen[index] = true
            let z = simd_dot(row, splats[index].position.xyz)
            guard z >= farthest - tolerance else { sorted = false; break }
            farthest = max(farthest, z)
        }
        return (sorted, commands.gpuEndTime - commands.gpuStartTime)
    }

    /// Renders one frame offscreen and returns the texture and the GPU time taken.
    private func renderOffscreen(camera: Camera, width: Int, height: Int) -> (texture: MTLTexture, gpuSeconds: Double)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.colorFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = Renderer.background
        guard let commands = draw(camera: camera, pass: pass, size: SIMD2(Float(width), Float(height))) else { return nil }
        commands.commit()
        commands.waitUntilCompleted()
        return (texture, commands.gpuEndTime - commands.gpuStartTime)
    }

    /// GPU time for one offscreen frame, including the sort if the camera moved.
    func gpuFrameTime(camera: Camera, width: Int, height: Int) -> Double? {
        renderOffscreen(camera: camera, width: width, height: height)?.gpuSeconds
    }

    /// Renders offscreen and returns BGRA8 pixels (rows top to bottom).
    func snapshot(camera: Camera, width: Int, height: Int) -> [UInt8]? {
        guard let texture = renderOffscreen(camera: camera, width: width, height: height)?.texture else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return pixels
    }
}
