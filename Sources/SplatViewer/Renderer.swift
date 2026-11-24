import Foundation
import Metal
import simd

/// Must match `Uniforms` in Shaders.metal.
struct Uniforms {
    var view: simd_float4x4
    var viewport: SIMD2<Float>
    var focal: Float
    var near: Float
    var depthRow: SIMD4<Float>
    var keyScale: Float
    var count: UInt32
}

/// Draws a splat cloud as one instanced quad per splat, blended back to front.
/// Compute passes ahead of the draw discard the splats that are off screen and
/// depth-sort the rest, all on the GPU.
final class Renderer {
    static let colorFormat: MTLPixelFormat = .bgra8Unorm   // blend in display space, as trained
    static let background = MTLClearColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1)

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let cullKernel: MTLComputePipelineState
    private let sorter: RadixSorter
    private static let sortPasses = 3       // 8 bits each over a 24-bit key
    private static let sortKeyMax: Float = 16_777_215

    private var splatBuffer: MTLBuffer?
    private var count = 0
    private var center = SIMD3<Float>.zero  // bounding sphere, for the key range
    private var radius: Float = 1

    // Visible splats: depth keys and splat indices, each as a pair of buffers
    // the sort passes ping-pong between, and their GPU-side count.
    private var keyBuffers: [MTLBuffer] = []
    private var indexBuffers: [MTLBuffer] = []
    private var sortedIndices: MTLBuffer { indexBuffers[Renderer.sortPasses % 2] }
    private var visibleState: MTLBuffer?
    private var scratch: RadixSorter.Scratch?
    private var sortedFor: (view: simd_float4x4, size: SIMD2<Float>)?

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

        guard let cull = library.makeFunction(name: "cullSplats") else {
            throw LoadError("Shader function cullSplats is missing.")
        }
        cullKernel = try device.makeComputePipelineState(function: cull)
        sorter = try RadixSorter(device: device, library: library)
    }

    func setCloud(_ cloud: SplatCloud) throws {
        let splatBytes = cloud.count * MemoryLayout<GPUSplat>.stride
        let wordBytes = cloud.count * MemoryLayout<UInt32>.stride
        guard let splats = cloud.splats.withUnsafeBytes({
            device.makeBuffer(bytes: $0.baseAddress!, length: splatBytes, options: .storageModeShared)
        }) else { throw LoadError("Could not allocate GPU memory for \(cloud.count) splats.") }
        func words() throws -> MTLBuffer {
            guard let buffer = device.makeBuffer(length: wordBytes, options: .storageModeShared) else {
                throw LoadError("Could not allocate GPU memory for the depth sort.")
            }
            return buffer
        }
        keyBuffers = [try words(), try words()]
        indexBuffers = [try words(), try words()]
        visibleState = try RadixSorter.makeState(device: device)
        scratch = try sorter.makeScratch(device: device, capacity: cloud.count)
        center = cloud.bounds.center
        radius = cloud.splats.reduce(Float(1e-6)) { max($0, simd_distance($1.position.xyz, center)) }
        splatBuffer = splats
        count = cloud.count
        sortedFor = nil
    }

    private func uniforms(camera: Camera, size: SIMD2<Float>) -> Uniforms {
        let view = camera.viewMatrix
        // Sort keys cover the depth range of the bounding sphere, far (0) to near.
        let row = SIMD3(view[0][2], view[1][2], view[2][2])
        return Uniforms(view: view, viewport: size,
                        focal: size.y / (2 * tan(camera.fovY / 2)),
                        near: camera.distance * 0.01,
                        depthRow: SIMD4(row, radius - simd_dot(row, center)),
                        keyScale: Renderer.sortKeyMax / (2 * radius),
                        count: UInt32(count))
    }

    /// Encodes one frame into `pass` and returns the command buffer, uncommitted,
    /// so the caller can present a drawable or read the texture back.
    func draw(camera: Camera, pass: MTLRenderPassDescriptor, size: SIMD2<Float>) -> MTLCommandBuffer? {
        guard let commands = queue.makeCommandBuffer() else { return nil }
        let visible = splatBuffer != nil && count > 0 && size.x > 0 && size.y > 0
        var uniforms = uniforms(camera: camera, size: size)
        // The visible set and its order only change with the camera or the
        // viewport. Command buffers run in the order they are committed, so
        // reusing the buffers from frame to frame is safe.
        if visible, sortedFor?.view != uniforms.view || sortedFor?.size != size {
            encodeCullAndSort(uniforms: &uniforms, into: commands)
            sortedFor = (uniforms.view, size)
        }
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if visible, let visibleState {
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(splatBuffer, offset: 0, index: 0)
            encoder.setVertexBuffer(sortedIndices, offset: 0, index: 1)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
            // One instance per visible splat; the GPU supplies the count.
            encoder.drawPrimitives(type: .triangleStrip, indirectBuffer: visibleState,
                                   indirectBufferOffset: CountState.drawArgumentsOffset)
        }
        encoder.endEncoding()
        return commands
    }

    /// Encodes the passes that leave the visible splats' indices in
    /// `sortedIndices`, farthest first, and their count in `visibleState`.
    private func encodeCullAndSort(uniforms: inout Uniforms, into commands: MTLCommandBuffer) {
        guard let visibleState, let scratch, let encoder = commands.makeComputeCommandEncoder() else { return }
        sorter.encodeReset(encoder, state: visibleState)

        encoder.setComputePipelineState(cullKernel)
        encoder.setBuffer(splatBuffer, offset: 0, index: 0)
        encoder.setBuffer(keyBuffers[0], offset: 0, index: 1)
        encoder.setBuffer(indexBuffers[0], offset: 0, index: 2)
        encoder.setBuffer(visibleState, offset: 0, index: 3)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 4)
        encoder.dispatchThreads(
            MTLSize(width: count, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: cullKernel.threadExecutionWidth, height: 1, depth: 1))

        sorter.encodePrepare(encoder, state: visibleState)
        sorter.encodeSort(encoder, keys: keyBuffers, values: indexBuffers,
                          state: visibleState, scratch: scratch, passes: Renderer.sortPasses)
        encoder.endEncoding()
    }

    /// Runs the cull and sort on their own and checks the result on the CPU:
    /// the list must hold each visible splat exactly once, no culled ones, in
    /// far-to-near order. Returns the visible count.
    func verifySort(camera: Camera, size: SIMD2<Float>) -> (sorted: Bool, visible: Int)? {
        guard let splatBuffer, let visibleState, count > 0, let commands = queue.makeCommandBuffer() else { return nil }
        var uniforms = uniforms(camera: camera, size: size)
        encodeCullAndSort(uniforms: &uniforms, into: commands)
        commands.commit()
        commands.waitUntilCompleted()
        sortedFor = (uniforms.view, size)

        let splats = splatBuffer.contents().bindMemory(to: GPUSplat.self, capacity: count)
        let order = sortedIndices.contents().bindMemory(to: UInt32.self, capacity: count)
        let visible = Int(visibleState.contents().load(as: CountState.self).count)
        guard visible <= count else { return (false, visible) }

        // Where a splat sits relative to the cull bounds: -1 clearly culled,
        // +1 clearly visible, 0 too close to call given CPU/GPU rounding.
        func side(_ index: Int) -> Int {
            let v = uniforms.view * SIMD4(splats[index].position.xyz, 1)
            let depth = -v.z
            guard depth > 0 else { return -1 }
            let centre = simd_abs(uniforms.focal * SIMD2(v.x, v.y) / depth) / (uniforms.viewport * 0.5)
            let reach = max(centre.x, centre.y)
            if depth > uniforms.near * 1.001 && reach < 1.299 { return 1 }
            if depth < uniforms.near * 0.999 || reach > 1.301 { return -1 }
            return 0
        }

        let row = SIMD3(uniforms.view[0][2], uniforms.view[1][2], uniforms.view[2][2])
        // Allow for the 24-bit key steps and for CPU/GPU rounding differences.
        let tolerance = (2 * radius + camera.distance) * 2e-6
        var seen = [Bool](repeating: false, count: count)
        var farthest = -Float.infinity
        for i in 0..<visible {
            let index = Int(order[i])
            guard index < count, !seen[index], side(index) >= 0 else { return (false, visible) }
            seen[index] = true
            let z = simd_dot(row, splats[index].position.xyz)
            guard z >= farthest - tolerance else { return (false, visible) }
            farthest = max(farthest, z)
        }
        for index in 0..<count where !seen[index] && side(index) > 0 { return (false, visible) }
        return (true, visible)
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
