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

/// Draws a splat cloud as one instanced quad per splat, blended back to front.
final class Renderer {
    static let colorFormat: MTLPixelFormat = .bgra8Unorm   // blend in display space, as trained
    static let background = MTLClearColor(red: 0.07, green: 0.08, blue: 0.10, alpha: 1)

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    private var splatBuffer: MTLBuffer?
    private var positions: [SIMD3<Float>] = []
    private var count = 0

    // Depth-sorted splat indices. Rotated so a re-sort never writes into a
    // buffer the GPU may still be reading for an earlier frame.
    private var orderBuffers: [MTLBuffer] = []
    private var orderIndex = 0
    private var sortedView: simd_float4x4?

    init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw LoadError("Could not create a Metal command queue.") }
        self.queue = queue

        guard let url = Bundle.module.url(forResource: "Shaders", withExtension: "metal") else {
            throw LoadError("Shaders.metal is missing from the resource bundle.")
        }
        let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)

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
    }

    func setCloud(_ cloud: SplatCloud) throws {
        let splatBytes = cloud.count * MemoryLayout<GPUSplat>.stride
        let orderBytes = cloud.count * MemoryLayout<UInt32>.stride
        guard let splats = cloud.splats.withUnsafeBytes({
            device.makeBuffer(bytes: $0.baseAddress!, length: splatBytes, options: .storageModeShared)
        }) else { throw LoadError("Could not allocate GPU memory for \(cloud.count) splats.") }
        var orders: [MTLBuffer] = []
        for _ in 0..<3 {
            guard let buffer = device.makeBuffer(length: orderBytes, options: .storageModeShared) else {
                throw LoadError("Could not allocate GPU memory for the sort order.")
            }
            orders.append(buffer)
        }
        splatBuffer = splats
        orderBuffers = orders
        positions = cloud.splats.map { $0.position.xyz }
        count = cloud.count
        sortedView = nil
    }

    /// Encodes one frame into `pass` and returns the command buffer, uncommitted,
    /// so the caller can present a drawable or read the texture back.
    func draw(camera: Camera, pass: MTLRenderPassDescriptor, size: SIMD2<Float>) -> MTLCommandBuffer? {
        guard let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if let splatBuffer, count > 0, size.x > 0, size.y > 0 {
            let view = camera.viewMatrix
            if sortedView != view {
                orderIndex = (orderIndex + 1) % orderBuffers.count
                sortBackToFront(view: view, into: orderBuffers[orderIndex])
                sortedView = view
            }
            var uniforms = Uniforms(view: view, viewport: size,
                                    focal: size.y / (2 * tan(camera.fovY / 2)),
                                    near: camera.distance * 0.01)
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(splatBuffer, offset: 0, index: 0)
            encoder.setVertexBuffer(orderBuffers[orderIndex], offset: 0, index: 1)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        encoder.endEncoding()
        return commands
    }

    /// Counting sort on 16-bit quantised view depth: O(n), farthest first.
    private func sortBackToFront(view: simd_float4x4, into buffer: MTLBuffer) {
        let row = SIMD3(view[0][2], view[1][2], view[2][2])   // view-space z = dot(row, p) + const
        let bucketCount = 1 << 16
        var keys = [UInt16](repeating: 0, count: count)
        var starts = [UInt32](repeating: 0, count: bucketCount + 1)
        let order = buffer.contents().bindMemory(to: UInt32.self, capacity: count)

        positions.withUnsafeBufferPointer { positions in
            var lo = Float.infinity, hi = -Float.infinity
            for p in positions {
                let z = simd_dot(row, p)
                lo = min(lo, z)
                hi = max(hi, z)
            }
            // Most negative z is farthest, so ascending keys draw back to front.
            let scale = hi > lo ? Float(bucketCount - 1) / (hi - lo) : 0
            for i in 0..<count {
                let key = UInt16((simd_dot(row, positions[i]) - lo) * scale)
                keys[i] = key
                starts[Int(key) + 1] += 1
            }
            for b in 0..<bucketCount { starts[b + 1] += starts[b] }
            for i in 0..<count {
                let key = Int(keys[i])
                order[Int(starts[key])] = UInt32(i)
                starts[key] += 1
            }
        }
    }

    /// Renders offscreen and returns BGRA8 pixels (rows top to bottom).
    func snapshot(camera: Camera, width: Int, height: Int) -> [UInt8]? {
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
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return pixels
    }
}
