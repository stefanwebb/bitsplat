#include "ShaderCommon.h"

// Passes that work on the finished image, or that make the tables it is
// finished with. Shaders.metal holds the renderer itself.

// MARK: Blue noise
//
// A 64 x 64 tile of threshold ranks with no low frequencies in it, made by
// void-and-cluster's insertion phase: starting empty, each rank goes to the
// free cell in the largest void, the one with the least energy, where every
// cell already ranked radiates a Gaussian of energy around itself (wrapping
// at the edges, so that the tile repeats seamlessly). Thresholding the ranks
// at any level gives evenly spread points, which dithers without the
// cross-hatched look of an ordered pattern. One thread group does it all,
// once, when the renderer starts.

#define BLUE_CELLS (BLUE_SIDE * BLUE_SIDE)
#define BLUE_THREADS 1024u
#define BLUE_PER_THREAD (BLUE_CELLS / BLUE_THREADS)

kernel void blueNoiseRanks(uint local [[thread_index_in_threadgroup]],
                           uint lane [[thread_index_in_simdgroup]],
                           uint simd [[simdgroup_index_in_threadgroup]],
                           device ushort *ranks [[buffer(0)]]) {
    threadgroup float energy[BLUE_CELLS];
    threadgroup uchar taken[BLUE_CELLS];
    threadgroup float groupBest[32];
    threadgroup uint groupCell[32];
    threadgroup uint chosen;
    for (uint k = 0; k < BLUE_PER_THREAD; k++) {
        uint cell = local * BLUE_PER_THREAD + k;
        energy[cell] = hash01(cell * 2654435761u + 12345u) * 1e-3;   // breaks ties without a pattern
        taken[cell] = 0;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    const float spread = 1.0 / (2.0 * 1.9 * 1.9);
    for (uint rank = 0; rank < BLUE_CELLS; rank++) {
        float least = INFINITY;
        uint cell = 0xffffffffu;
        for (uint k = 0; k < BLUE_PER_THREAD; k++) {
            uint c = local * BLUE_PER_THREAD + k;
            if (!taken[c] && energy[c] < least) { least = energy[c]; cell = c; }
        }
        float simdLeast = simd_min(least);
        uint simdCell = simd_min(least == simdLeast ? cell : 0xffffffffu);
        if (lane == 0) { groupBest[simd] = simdLeast; groupCell[simd] = simdCell; }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (simd == 0) {
            float best = groupBest[lane];
            float overall = simd_min(best);
            uint which = simd_min(best == overall ? groupCell[lane] : 0xffffffffu);
            if (lane == 0) {
                chosen = which;
                taken[which] = 1;
                ranks[which] = ushort(rank);
            }
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        int2 at = int2(chosen % BLUE_SIDE, chosen / BLUE_SIDE);
        for (uint k = 0; k < BLUE_PER_THREAD; k++) {
            uint c = local * BLUE_PER_THREAD + k;
            int2 d = abs(int2(c % BLUE_SIDE, c / BLUE_SIDE) - at);
            d = min(d, int2(BLUE_SIDE) - d);
            energy[c] += exp(-float(d.x * d.x + d.y * d.y) * spread);
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
}
