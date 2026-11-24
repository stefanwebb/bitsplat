import Metal

/// Must match `CountState` in Shaders.metal: an element count that lives on
/// the GPU, plus the dispatch arguments derived from it.
struct CountState {
    var count: UInt32 = 0
    var groupCount: UInt32 = 0
    var superCount: UInt32 = 0
    var wanted: UInt32 = 0
    var groupDispatch: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)
    var superDispatch: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)
    var chunkDispatch: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)
    var splitDispatch: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)

    static let groupDispatchOffset = 16
    static let superDispatchOffset = 32
    static let chunkDispatchOffset = 48
    static let splitDispatchOffset = 64
    static let chunkWidth = 32      // must match CHUNK_WIDTH
}

/// A stable GPU radix sort of (key, value) pairs whose count is only known on
/// the GPU; a value is two 32-bit words. See the kernels in Shaders.metal for
/// how it works. It sorts the visible splats' tile-list entries by depth.
final class RadixSorter {
    static let group = 256      // must match SORT_GROUP
    static let radix = 256      // must match SORT_RADIX
    static let superSize = 256  // must match SORT_SUPER

    /// Working memory for sorting up to `capacity` elements.
    struct Scratch {
        let table: MTLBuffer    // per group, a count per digit, then offsets
        let supers: MTLBuffer   // per run, a total per digit, then offsets
        let totals: MTLBuffer   // per digit: totals, then offsets
    }

    private let resetKernel: MTLComputePipelineState
    private let prepareKernel: MTLComputePipelineState
    private let histogramKernel: MTLComputePipelineState
    private let blockOffsetsKernel: MTLComputePipelineState
    private let superOffsetsKernel: MTLComputePipelineState
    private let digitOffsetsKernel: MTLComputePipelineState
    private let scatterKernel: MTLComputePipelineState

    init(device: MTLDevice, library: MTLLibrary) throws {
        func kernel(_ name: String) throws -> MTLComputePipelineState {
            guard let function = library.makeFunction(name: name) else {
                throw LoadError("Shader function \(name) is missing.")
            }
            return try device.makeComputePipelineState(function: function)
        }
        resetKernel = try kernel("countReset")
        prepareKernel = try kernel("countPrepare")
        histogramKernel = try kernel("sortHistogram")
        blockOffsetsKernel = try kernel("sortBlockOffsets")
        superOffsetsKernel = try kernel("sortSuperOffsets")
        digitOffsetsKernel = try kernel("sortDigitOffsets")
        scatterKernel = try kernel("sortScatter")
        guard min(histogramKernel.maxTotalThreadsPerThreadgroup,
                  scatterKernel.maxTotalThreadsPerThreadgroup,
                  blockOffsetsKernel.maxTotalThreadsPerThreadgroup) >= RadixSorter.group else {
            throw LoadError("This GPU cannot run thread groups of \(RadixSorter.group) for the depth sort.")
        }
    }

    func makeScratch(device: MTLDevice, capacity: Int) throws -> Scratch {
        let groups = max(1, (capacity + RadixSorter.group - 1) / RadixSorter.group)
        let supers = (groups + RadixSorter.superSize - 1) / RadixSorter.superSize
        let word = MemoryLayout<UInt32>.stride
        guard let table = device.makeBuffer(length: groups * RadixSorter.radix * word, options: .storageModeShared),
              let superTable = device.makeBuffer(length: supers * RadixSorter.radix * word, options: .storageModeShared),
              let totals = device.makeBuffer(length: RadixSorter.radix * word, options: .storageModeShared) else {
            throw LoadError("Could not allocate GPU memory for the depth sort.")
        }
        return Scratch(table: table, supers: superTable, totals: totals)
    }

    static func makeState(device: MTLDevice) throws -> MTLBuffer {
        guard let buffer = device.makeBuffer(length: MemoryLayout<CountState>.stride, options: .storageModeShared) else {
            throw LoadError("Could not allocate GPU memory for the depth sort.")
        }
        return buffer
    }

    /// Zeroes the count, ready for a kernel to accumulate into it.
    func encodeReset(_ encoder: MTLComputeCommandEncoder, state: MTLBuffer) {
        encoder.setBuffer(state, offset: 0, index: 0)
        runOnce(encoder, resetKernel)
    }

    /// Derives group counts and indirect arguments from the accumulated count.
    func encodePrepare(_ encoder: MTLComputeCommandEncoder, state: MTLBuffer) {
        encoder.setBuffer(state, offset: 0, index: 0)
        runOnce(encoder, prepareKernel)
    }

    /// Sorts the first `state.count` pairs by the low `passes * 8` bits of the
    /// key, ascending. The passes ping-pong between the two buffers of each
    /// pair, starting from index 0; returns the index holding the result.
    @discardableResult
    func encodeSort(_ encoder: MTLComputeCommandEncoder, keys: [MTLBuffer], values: [MTLBuffer],
                    state: MTLBuffer, scratch: Scratch, passes: Int) -> Int {
        let groupSize = MTLSize(width: RadixSorter.group, height: 1, depth: 1)
        for pass in 0..<passes {
            let source = pass % 2, target = 1 - source
            var shift = UInt32(pass * 8)
            let shiftBytes = MemoryLayout<UInt32>.stride

            encoder.setComputePipelineState(histogramKernel)
            encoder.setBuffer(keys[source], offset: 0, index: 0)
            encoder.setBuffer(scratch.table, offset: 0, index: 1)
            encoder.setBuffer(state, offset: 0, index: 2)
            encoder.setBytes(&shift, length: shiftBytes, index: 3)
            encoder.dispatchThreadgroups(indirectBuffer: state, indirectBufferOffset: CountState.groupDispatchOffset,
                                         threadsPerThreadgroup: groupSize)

            // One thread group per run; its 256 threads take one digit each.
            encoder.setComputePipelineState(blockOffsetsKernel)
            encoder.setBuffer(scratch.table, offset: 0, index: 0)
            encoder.setBuffer(scratch.supers, offset: 0, index: 1)
            encoder.setBuffer(state, offset: 0, index: 2)
            encoder.dispatchThreadgroups(indirectBuffer: state, indirectBufferOffset: CountState.superDispatchOffset,
                                         threadsPerThreadgroup: MTLSize(width: 1, height: RadixSorter.radix, depth: 1))

            encoder.setComputePipelineState(superOffsetsKernel)
            encoder.setBuffer(scratch.supers, offset: 0, index: 0)
            encoder.setBuffer(scratch.totals, offset: 0, index: 1)
            encoder.setBuffer(state, offset: 0, index: 2)
            encoder.dispatchThreads(MTLSize(width: RadixSorter.radix, height: 1, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: superOffsetsKernel.threadExecutionWidth, height: 1, depth: 1))

            encoder.setBuffer(scratch.totals, offset: 0, index: 0)
            runOnce(encoder, digitOffsetsKernel)

            encoder.setComputePipelineState(scatterKernel)
            encoder.setBuffer(keys[source], offset: 0, index: 0)
            encoder.setBuffer(values[source], offset: 0, index: 1)
            encoder.setBuffer(keys[target], offset: 0, index: 2)
            encoder.setBuffer(values[target], offset: 0, index: 3)
            encoder.setBuffer(scratch.table, offset: 0, index: 4)
            encoder.setBuffer(scratch.supers, offset: 0, index: 5)
            encoder.setBuffer(scratch.totals, offset: 0, index: 6)
            encoder.setBuffer(state, offset: 0, index: 7)
            encoder.setBytes(&shift, length: shiftBytes, index: 8)
            encoder.dispatchThreadgroups(indirectBuffer: state, indirectBufferOffset: CountState.groupDispatchOffset,
                                         threadsPerThreadgroup: groupSize)
        }
        return passes % 2
    }

    private func runOnce(_ encoder: MTLComputeCommandEncoder, _ kernel: MTLComputePipelineState) {
        encoder.setComputePipelineState(kernel)
        encoder.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
    }
}
