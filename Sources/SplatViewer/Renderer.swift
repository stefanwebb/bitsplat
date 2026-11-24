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
    var background: SIMD4<Float>
    var keyScale: Float
    var count: UInt32
    var minTileSize: UInt32
    var entryCapacity: UInt32
}

/// Must match `TileGrid` in Shaders.metal: the tile size the GPU chose.
struct TileGrid {
    var size: UInt32 = 0
    var wide: UInt32 = 0
    var high: UInt32 = 0
    var pad: UInt32 = 0
    var wanted: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0, 0, 0, 0)

    static let wantedOffset = 16
}

/// Must match `Projected` in Shaders.metal: a visible splat's screen footprint.
struct ProjectedSplat {
    var centre: SIMD2<Float>
    var conic: (Float, Float, Float)    // xx, xy, yy
    var pad: Float
    var color: SIMD4<Float16>
}

/// Renders a splat cloud with compute kernels only (see Shaders.metal).
///
/// When the camera moves, the splats are projected, culled, depth-sorted and
/// binned into screen tiles. Every frame, each pixel blends its tile's splats
/// front to back and stops once it is opaque.
final class Renderer {
    static let colorFormat: MTLPixelFormat = .bgra8Unorm   // blend in display space, as trained
    static let background = SIMD4<Float>(0.07, 0.08, 0.10, 1)

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let sorter: RadixSorter
    private let cullKernel: MTLComputePipelineState
    private let gridResetKernel: MTLComputePipelineState
    private let tileMeasureKernel: MTLComputePipelineState
    private let gridChooseKernel: MTLComputePipelineState
    private let tileCountKernel: MTLComputePipelineState
    private let tileScanGroupsKernel: MTLComputePipelineState
    private let tileScanRunsKernel: MTLComputePipelineState
    private let tileEmitKernel: MTLComputePipelineState
    private let tileClearKernel: MTLComputePipelineState
    private let tileRangesKernel: MTLComputePipelineState
    private let rasterKernel: MTLComputePipelineState

    private static let depthPasses = 2          // 8 bits each over a 16-bit depth key
    private static let depthKeyMax: Float = 65_535
    private static let tilePasses = 2           // 8 bits each, so at most 65,536 tiles
    private static let smallestTile = 4         // pixels; doubled until the tiles fit
    // Capacity for (tile, splat) entries. A generous budget matters: when the
    // entries do not fit, the GPU falls back to larger tiles, and very large
    // tiles make every pixel walk a very long list.
    private static let entriesPerSplat = 4
    private static let fewestEntries = 1 << 22
    private static let mostEntries = 1 << 24

    private var splatBuffer: MTLBuffer?
    private var count = 0
    private var center = SIMD3<Float>.zero      // bounding sphere, for the key range
    private var radius: Float = 1

    // Visible splats: footprints in arbitrary order, then depth keys and
    // footprint slot numbers as pairs of buffers the sort ping-pongs between.
    private var projectedBuffer: MTLBuffer?
    private var keyBuffers: [MTLBuffer] = []
    private var slotBuffers: [MTLBuffer] = []
    private var sortedSlots: MTLBuffer { slotBuffers[Renderer.depthPasses % 2] }
    private var visibleState: MTLBuffer?        // CountState: visible splats
    private var visibleScratch: RadixSorter.Scratch?

    // Tile entries: per visible splat, where its entries start (split over
    // three levels of running totals), then the entries themselves as
    // (tile, footprint slot) pairs for the sort, and each tile's range.
    private var offsetBuffer: MTLBuffer?
    private var groupTotalBuffer: MTLBuffer?
    private var runTotalBuffer: MTLBuffer?
    private var entryTileBuffers: [MTLBuffer] = []
    private var entrySlotBuffers: [MTLBuffer] = []
    private var sortedEntrySlots: MTLBuffer { entrySlotBuffers[Renderer.tilePasses % 2] }
    private var sortedEntryTiles: MTLBuffer { entryTileBuffers[Renderer.tilePasses % 2] }
    private var entryState: MTLBuffer?          // CountState: tile entries
    private var entryScratch: RadixSorter.Scratch?
    private var entryCapacity = 0
    private var gridBuffer: MTLBuffer?          // TileGrid: the tile size in use
    private var rangeBuffer: MTLBuffer?         // per tile: first and one-past-last entry
    private var rangeTiles = 0

    private var preparedFor: (view: simd_float4x4, size: SIMD2<Float>)?

    init(device: MTLDevice) throws {
        self.device = device
        guard let queue = device.makeCommandQueue() else { throw LoadError("Could not create a Metal command queue.") }
        self.queue = queue

        // Shaders.metal is compiled to default.metallib at build time.
        let library = try device.makeDefaultLibrary(bundle: Bundle.module)
        func kernel(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else {
                throw LoadError("Shader function \(name) is missing.")
            }
            return try device.makeComputePipelineState(function: function)
        }
        sorter = try RadixSorter(device: device, library: library)
        cullKernel = try kernel("cullSplats")
        gridResetKernel = try kernel("gridReset")
        tileMeasureKernel = try kernel("tileMeasure")
        gridChooseKernel = try kernel("gridChoose")
        tileCountKernel = try kernel("tileCount")
        tileScanGroupsKernel = try kernel("tileScanGroups")
        tileScanRunsKernel = try kernel("tileScanRuns")
        tileEmitKernel = try kernel("tileEmit")
        tileClearKernel = try kernel("tileClear")
        tileRangesKernel = try kernel("tileRanges")
        rasterKernel = try kernel("rasterTiles")
        guard tileCountKernel.maxTotalThreadsPerThreadgroup >= RadixSorter.group else {
            throw LoadError("This GPU cannot run thread groups of \(RadixSorter.group) for tile binning.")
        }
    }

    private func makeBuffer(_ bytes: Int) throws -> MTLBuffer {
        guard let buffer = device.makeBuffer(length: max(bytes, 16), options: .storageModeShared) else {
            throw LoadError("Could not allocate \(bytes / 1_048_576) MB of GPU memory.")
        }
        return buffer
    }

    func setCloud(_ cloud: SplatCloud) throws {
        let word = MemoryLayout<UInt32>.stride
        let groups = (cloud.count + RadixSorter.group - 1) / RadixSorter.group
        let runs = (groups + RadixSorter.superSize - 1) / RadixSorter.superSize
        let entries = min(max(cloud.count * Renderer.entriesPerSplat, Renderer.fewestEntries), Renderer.mostEntries)

        guard let splats = cloud.splats.withUnsafeBytes({
            device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)
        }) else { throw LoadError("Could not allocate GPU memory for \(cloud.count) splats.") }
        projectedBuffer = try makeBuffer(cloud.count * MemoryLayout<ProjectedSplat>.stride)
        keyBuffers = [try makeBuffer(cloud.count * word), try makeBuffer(cloud.count * word)]
        slotBuffers = [try makeBuffer(cloud.count * word), try makeBuffer(cloud.count * word)]
        visibleState = try RadixSorter.makeState(device: device)
        visibleScratch = try sorter.makeScratch(device: device, capacity: cloud.count)

        offsetBuffer = try makeBuffer(cloud.count * word)
        groupTotalBuffer = try makeBuffer(groups * word)
        runTotalBuffer = try makeBuffer(runs * word)
        entryTileBuffers = [try makeBuffer(entries * word), try makeBuffer(entries * word)]
        entrySlotBuffers = [try makeBuffer(entries * word), try makeBuffer(entries * word)]
        entryState = try RadixSorter.makeState(device: device)
        entryScratch = try sorter.makeScratch(device: device, capacity: entries)
        entryCapacity = entries
        gridBuffer = try makeBuffer(MemoryLayout<TileGrid>.stride)

        center = cloud.bounds.center
        radius = cloud.splats.reduce(Float(1e-6)) { max($0, simd_distance($1.position.xyz, center)) }
        splatBuffer = splats
        count = cloud.count
        preparedFor = nil
    }

    /// Splats that reached the screen, and tile entries wanted and kept, as
    /// of the last frame the GPU finished. Entries beyond the buffer capacity
    /// are dropped, farthest splats first.
    var statistics: (visible: Int, tileSize: Int, entriesWanted: Int, entriesKept: Int) {
        guard let visibleState, let entryState, let gridBuffer else { return (0, 0, 0, 0) }
        let entries = entryState.contents().load(as: CountState.self)
        return (Int(visibleState.contents().load(as: CountState.self).count),
                Int(gridBuffer.contents().load(as: TileGrid.self).size), Int(entries.wanted), Int(entries.count))
    }

    private func uniforms(camera: Camera, size: SIMD2<Float>) -> Uniforms {
        let view = camera.viewMatrix
        // Sort keys cover the part of the bounding sphere's depth range that
        // lies beyond the near plane, so the 16 bits are spent on depths that
        // can actually be drawn.
        let row = SIMD3(view[0][2], view[1][2], view[2][2])
        let near = camera.distance * 0.01
        let centreDepth = -(view * SIMD4(center, 1)).z
        let depthRange = max(centreDepth + radius - max(centreDepth - radius, near), radius * 1e-6)
        return Uniforms(view: view, viewport: size,
                        focal: size.y / (2 * tan(camera.fovY / 2)),
                        near: near,
                        depthRow: SIMD4(row, radius - simd_dot(row, center)),
                        background: Renderer.background,
                        keyScale: Renderer.depthKeyMax / depthRange,
                        count: UInt32(count),
                        minTileSize: UInt32(Renderer.minTileSize(for: size)),
                        entryCapacity: UInt32(entryCapacity))
    }

    private static func tileCount(for size: SIMD2<Float>, tile: Int) -> Int {
        ((Int(size.x) + tile - 1) / tile) * ((Int(size.y) + tile - 1) / tile)
    }

    /// The tile sort has 16-bit keys, so the smallest usable tile is the
    /// first doubling that divides the target into at most 65,536 tiles.
    private static func minTileSize(for size: SIMD2<Float>) -> Int {
        var tile = smallestTile
        while tileCount(for: size, tile: tile) > 1 << (8 * tilePasses) { tile *= 2 }
        return tile
    }

    /// Encodes one frame into `target` and returns the command buffer,
    /// uncommitted, so the caller can present a drawable or read the texture
    /// back. The texture must allow shader writes.
    func draw(camera: Camera, target: MTLTexture) -> MTLCommandBuffer? {
        let size = SIMD2(Float(target.width), Float(target.height))
        guard let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeComputeCommandEncoder() else { return nil }
        var uniforms = uniforms(camera: camera, size: size)
        do {
            // The tile lists only change with the camera or the target size.
            // Command buffers run in the order they are committed, so reusing
            // the buffers from frame to frame is safe.
            if count > 0, preparedFor?.view != uniforms.view || preparedFor?.size != size {
                try encodePrepare(encoder, uniforms: &uniforms)
                preparedFor = (uniforms.view, size)
            }
            if rangeBuffer == nil { rangeBuffer = try makeBuffer(16) }   // placeholders when nothing is loaded
            if gridBuffer == nil { gridBuffer = try makeBuffer(MemoryLayout<TileGrid>.stride) }
        } catch {
            encoder.endEncoding()
            return nil
        }

        encoder.setComputePipelineState(rasterKernel)
        encoder.setTexture(target, index: 0)
        encoder.setBuffer(projectedBuffer ?? rangeBuffer, offset: 0, index: 0)
        encoder.setBuffer(count > 0 ? sortedEntrySlots : rangeBuffer, offset: 0, index: 1)
        encoder.setBuffer(rangeBuffer, offset: 0, index: 2)
        encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 3)
        encoder.setBuffer(gridBuffer, offset: 0, index: 4)
        let width = rasterKernel.threadExecutionWidth
        encoder.dispatchThreads(
            MTLSize(width: target.width, height: target.height, depth: 1),
            threadsPerThreadgroup: MTLSize(width: width, height: rasterKernel.maxTotalThreadsPerThreadgroup / width, depth: 1))
        encoder.endEncoding()
        return commands
    }

    /// Encodes everything that depends on the camera: projection and culling,
    /// the depth sort, and binning into tiles.
    private func encodePrepare(_ encoder: MTLComputeCommandEncoder, uniforms: inout Uniforms) throws {
        guard let visibleState, let visibleScratch, let entryState, let entryScratch, let gridBuffer else { return }
        let uniformBytes = MemoryLayout<Uniforms>.stride
        // Room for the most tiles the GPU could choose.
        let tiles = Renderer.tileCount(for: uniforms.viewport, tile: Int(uniforms.minTileSize))
        if rangeBuffer == nil || rangeTiles != tiles {
            rangeBuffer = try makeBuffer(tiles * MemoryLayout<SIMD2<UInt32>>.stride)
            rangeTiles = tiles
        }

        func run(_ kernel: MTLComputePipelineState, threads: Int) {
            encoder.setComputePipelineState(kernel)
            encoder.dispatchThreads(
                MTLSize(width: threads, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: min(threads, kernel.threadExecutionWidth), height: 1, depth: 1))
        }
        // One thread per element of a GPU-side count, in groups of 256.
        func runGroups(_ kernel: MTLComputePipelineState, of state: MTLBuffer) {
            encoder.setComputePipelineState(kernel)
            encoder.dispatchThreadgroups(
                indirectBuffer: state, indirectBufferOffset: CountState.groupDispatchOffset,
                threadsPerThreadgroup: MTLSize(width: RadixSorter.group, height: 1, depth: 1))
        }

        // 1. Project and cull into a compact list of footprints.
        sorter.encodeReset(encoder, state: visibleState)
        encoder.setBuffer(splatBuffer, offset: 0, index: 0)
        encoder.setBuffer(keyBuffers[0], offset: 0, index: 1)
        encoder.setBuffer(slotBuffers[0], offset: 0, index: 2)
        encoder.setBuffer(visibleState, offset: 0, index: 3)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 4)
        encoder.setBuffer(projectedBuffer, offset: 0, index: 5)
        run(cullKernel, threads: count)
        sorter.encodePrepare(encoder, state: visibleState)

        // 2. Depth-sort them, nearest first.
        sorter.encodeSort(encoder, keys: keyBuffers, values: slotBuffers,
                          state: visibleState, scratch: visibleScratch, passes: Renderer.depthPasses)

        // 3. Choose the smallest tile size whose entries fit the buffers.
        encoder.setBuffer(gridBuffer, offset: 0, index: 0)
        run(gridResetKernel, threads: 1)
        encoder.setBuffer(projectedBuffer, offset: 0, index: 0)
        encoder.setBuffer(visibleState, offset: 0, index: 1)
        encoder.setBuffer(gridBuffer, offset: TileGrid.wantedOffset, index: 2)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 3)
        runGroups(tileMeasureKernel, of: visibleState)
        encoder.setBuffer(gridBuffer, offset: 0, index: 0)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 1)
        run(gridChooseKernel, threads: 1)

        // 4. Count the tiles each splat touches and turn the counts into the
        //    position of its first entry.
        encoder.setBuffer(projectedBuffer, offset: 0, index: 0)
        encoder.setBuffer(sortedSlots, offset: 0, index: 1)
        encoder.setBuffer(offsetBuffer, offset: 0, index: 2)
        encoder.setBuffer(groupTotalBuffer, offset: 0, index: 3)
        encoder.setBuffer(visibleState, offset: 0, index: 4)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 5)
        encoder.setBuffer(gridBuffer, offset: 0, index: 6)
        runGroups(tileCountKernel, of: visibleState)

        encoder.setComputePipelineState(tileScanGroupsKernel)
        encoder.setBuffer(groupTotalBuffer, offset: 0, index: 0)
        encoder.setBuffer(runTotalBuffer, offset: 0, index: 1)
        encoder.setBuffer(visibleState, offset: 0, index: 2)
        encoder.dispatchThreadgroups(
            indirectBuffer: visibleState, indirectBufferOffset: CountState.superDispatchOffset,
            threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))

        encoder.setBuffer(runTotalBuffer, offset: 0, index: 0)
        encoder.setBuffer(entryState, offset: 0, index: 1)
        encoder.setBuffer(visibleState, offset: 0, index: 2)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 3)
        run(tileScanRunsKernel, threads: 1)
        sorter.encodePrepare(encoder, state: entryState)

        // 5. Write the entries, in depth order.
        encoder.setBuffer(projectedBuffer, offset: 0, index: 0)
        encoder.setBuffer(sortedSlots, offset: 0, index: 1)
        encoder.setBuffer(offsetBuffer, offset: 0, index: 2)
        encoder.setBuffer(groupTotalBuffer, offset: 0, index: 3)
        encoder.setBuffer(runTotalBuffer, offset: 0, index: 4)
        encoder.setBuffer(entryTileBuffers[0], offset: 0, index: 5)
        encoder.setBuffer(entrySlotBuffers[0], offset: 0, index: 6)
        encoder.setBuffer(visibleState, offset: 0, index: 7)
        encoder.setBytes(&uniforms, length: uniformBytes, index: 8)
        encoder.setBuffer(gridBuffer, offset: 0, index: 9)
        runGroups(tileEmitKernel, of: visibleState)

        // 6. Stable-sort the entries by tile; depth order survives within a tile.
        sorter.encodeSort(encoder, keys: entryTileBuffers, values: entrySlotBuffers,
                          state: entryState, scratch: entryScratch, passes: Renderer.tilePasses)

        // 7. Find each tile's range of entries.
        encoder.setBuffer(rangeBuffer, offset: 0, index: 0)
        encoder.setBuffer(gridBuffer, offset: 0, index: 1)
        run(tileClearKernel, threads: max(tiles, 1))

        encoder.setBuffer(sortedEntryTiles, offset: 0, index: 0)
        encoder.setBuffer(rangeBuffer, offset: 0, index: 1)
        encoder.setBuffer(entryState, offset: 0, index: 2)
        runGroups(tileRangesKernel, of: entryState)
    }

    /// Renders one frame offscreen and returns the texture and the GPU time taken.
    private func renderOffscreen(camera: Camera, width: Int, height: Int) -> (texture: MTLTexture, gpuSeconds: Double)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.colorFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.shaderWrite]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor),
              let commands = draw(camera: camera, target: texture) else { return nil }
        commands.commit()
        commands.waitUntilCompleted()
        return (texture, commands.gpuEndTime - commands.gpuStartTime)
    }

    /// GPU time for one offscreen frame, including the camera-dependent
    /// passes if the camera moved.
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

    /// Runs the camera-dependent passes on their own and checks the result on
    /// the CPU. Returns nil if it could not run, otherwise what failed (nil
    /// when everything is right).
    func verify(camera: Camera, width: Int, height: Int) -> (failure: String?, visible: Int, entries: Int)? {
        guard let splatBuffer, let projectedBuffer, let visibleState, let entryState, count > 0,
              let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else { return nil }
        let size = SIMD2(Float(width), Float(height))
        var uniforms = uniforms(camera: camera, size: size)
        do { try encodePrepare(encoder, uniforms: &uniforms) } catch { encoder.endEncoding(); return nil }
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        preparedFor = (uniforms.view, size)

        let splats = splatBuffer.contents().bindMemory(to: GPUSplat.self, capacity: count)
        let projected = projectedBuffer.contents().bindMemory(to: ProjectedSplat.self, capacity: count)
        let order = sortedSlots.contents().bindMemory(to: UInt32.self, capacity: count)
        let keys = keyBuffers[Renderer.depthPasses % 2].contents().bindMemory(to: UInt32.self, capacity: count)
        let visible = Int(visibleState.contents().load(as: CountState.self).count)
        let entryCounts = entryState.contents().load(as: CountState.self)
        let entries = Int(entryCounts.count)
        func fail(_ message: String) -> (failure: String?, visible: Int, entries: Int) { (message, visible, entries) }
        guard visible <= count else { return fail("more visible splats than splats") }
        let half = size * 0.5
        // A centre this far inside the viewport is on screen whatever the
        // splat's size, and CPU/GPU rounding cannot disagree about it.
        func wellInside(_ centre: SIMD2<Float>) -> Bool { simd_reduce_max(simd_abs(centre) / half) < 0.999 }
        func reach(_ p: ProjectedSplat) -> SIMD2<Float> {
            let det = p.conic.0 * p.conic.2 - p.conic.1 * p.conic.1
            return 2 * (SIMD2(p.conic.2, p.conic.0) / det).squareRoot()
        }

        // --- Culling and depth sort ---
        var expected = 0                    // splats that must be listed, counted independently
        for index in 0..<count {
            let v = uniforms.view * SIMD4(splats[index].position.xyz, 1)
            if -v.z > uniforms.near * 1.001, wellInside(uniforms.focal * SIMD2(v.x, v.y) / -v.z) { expected += 1 }
        }
        var rank = [UInt32](repeating: .max, count: count)     // footprint slot -> depth rank
        var inside = 0
        for i in 0..<visible {
            let slot = Int(order[i])
            guard slot < visible, rank[slot] == .max else { return fail("a footprint is listed twice or out of range") }
            rank[slot] = UInt32(i)
            let p = projected[slot]
            guard simd_reduce_max(simd_abs(p.centre) - reach(p) - half) <= 0.5 else { return fail("an off-screen footprint was kept") }
            guard i == 0 || keys[i] >= keys[i - 1] else { return fail("footprints are not in depth order") }
            if wellInside(p.centre) { inside += 1 }
        }
        // Allow a handful to differ where rounding puts a splat either side
        // of the near plane or the margin.
        guard abs(inside - expected) <= max(4, expected / 100_000) else {
            return fail("\(inside) on-screen footprints, expected \(expected)")
        }

        // --- Tile binning ---
        let grid = gridBuffer!.contents().load(as: TileGrid.self)
        let tile = Float(grid.size)
        let wide = Int(grid.wide), high = Int(grid.high)
        guard grid.size >= uniforms.minTileSize, wide * high <= rangeTiles else { return fail("the tile grid is invalid") }
        var wanted = 0                      // entries the footprints call for
        for slot in 0..<visible {
            let p = projected[slot], r = reach(p)
            let c = SIMD2(p.centre.x + half.x, half.y - p.centre.y)
            let lo = simd_clamp(c - r, .zero, size - 1), hi = simd_clamp(c + r, .zero, size - 1)
            let x0 = min(Int(lo.x / tile), wide - 1), x1 = min(Int(hi.x / tile), wide - 1)
            let y0 = min(Int(lo.y / tile), high - 1), y1 = min(Int(hi.y / tile), high - 1)
            wanted += (x1 - x0 + 1) * (y1 - y0 + 1)
        }
        // CPU and GPU can round a box edge into different tiles.
        guard abs(wanted - Int(entryCounts.wanted)) <= max(8, wanted / 1000) else {
            return fail("\(entryCounts.wanted) tile entries, expected about \(wanted)")
        }
        guard entries == min(Int(entryCounts.wanted), entryCapacity) else { return fail("the entry count ignores the capacity") }

        let entryTiles = sortedEntryTiles.contents().bindMemory(to: UInt32.self, capacity: max(entries, 1))
        let entrySlots = sortedEntrySlots.contents().bindMemory(to: UInt32.self, capacity: max(entries, 1))
        let ranges = rangeBuffer!.contents().bindMemory(to: SIMD2<UInt32>.self, capacity: wide * high)
        var covered = 0
        for t in 0..<(wide * high) {
            let range = ranges[t]
            guard range.x <= range.y, Int(range.y) <= entries else { return fail("a tile range is out of bounds") }
            covered += Int(range.y - range.x)
            var previous: UInt32?
            for i in Int(range.x)..<Int(range.y) {
                guard Int(entryTiles[i]) == t else { return fail("an entry is in the wrong tile's range") }
                let slot = Int(entrySlots[i])
                guard slot < visible else { return fail("an entry names a footprint that does not exist") }
                if let previous, rank[slot] <= previous { return fail("a tile's entries are not nearest first") }
                previous = rank[slot]
            }
        }
        guard covered == entries else { return fail("tile ranges cover \(covered) of \(entries) entries") }
        return (nil, visible, entries)
    }
}
