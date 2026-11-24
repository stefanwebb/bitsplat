#include <metal_stdlib>
using namespace metal;

// The renderer is a set of compute kernels; nothing goes through the
// hardware rasteriser. When the camera moves:
//
//   cullSplats      project every splat to a screen ellipse, keep the visible
//   sort*           depth-sort the visible splats, nearest first
//   tileMeasure     pick a tile size whose lists fit in memory
//   tileCount ...   work out which screen tiles each splat touches
//   tileEmit        write one (tile, splat) entry per touched tile
//   sort*           stable-sort the entries by tile, keeping depth order
//   tileRanges      find where each tile's entries start and end
//
// and every frame:
//
//   rasterTiles     per pixel, blend its tile's splats front to back and
//                   stop once the pixel is opaque

// Must match `GPUSplat` in SplatCloud.swift.
struct Splat {
    float4 position;   // xyz, w unused
    float4 covA;       // 3D covariance: xx, xy, xz
    float4 covB;       // 3D covariance: yy, yz, zz
    float4 color;      // rgb (display space), a = opacity
};

// Must match `Uniforms` in Renderer.swift.
struct Uniforms {
    float4x4 view;     // world -> view (camera looks down -z, y up)
    float2 viewport;   // target size in pixels
    float focal;       // focal length in pixels
    float near;
    float4 depthRow;   // depth above the far bound = dot(depthRow.xyz, position) + depthRow.w
    float4 background;
    float keyScale;    // maps the depth range onto 0 ... KEY_MAX
    uint count;        // splats in the model
    uint minTileSize;     // smallest tile edge in pixels the tile sort can address
    uint entryCapacity;   // most (tile, splat) entries the buffers can hold
};

// A visible splat's footprint on screen, computed once per camera move.
// Must match `ProjectedSplat` in Renderer.swift.
struct Projected {
    float2 centre;     // pixels relative to the viewport centre, y up
    packed_float3 conic;   // xx, xy, yy of the form giving r^2 = d^T Q d; the splat ends at r = 2
    float pad;
    half4 color;       // rgb (display space), a = opacity
};

#define SORT_GROUP 256u    // threads per group; equals SORT_RADIX so thread t owns digit t
#define SORT_RADIX 256u
#define SORT_SUPER 256u    // groups per first-level scan
#define SORT_WORDS (SORT_GROUP / 32u)
#define KEY_MAX 65535u     // depth keys are 16 bits: two sort passes

// MARK: Counts
//
// A count that lives on the GPU. One kernel accumulates it, then
// `countPrepare` derives everything later passes need from it, so the CPU
// never has to read it back.

// Must match `CountState` in GPUSort.swift.
struct CountState {
    uint count;            // elements to process
    uint groupCount;       // thread groups of SORT_GROUP covering them
    uint superCount;       // runs of SORT_SUPER groups
    uint wanted;           // for tile entries: the count before clamping to capacity
    uint groupDispatch[4]; // indirect dispatch arguments: one thread group per group
    uint superDispatch[4]; // indirect dispatch arguments: one thread group per run
};

kernel void countReset(uint id [[thread_position_in_grid]],
                       device CountState &state [[buffer(0)]]) {
    if (id == 0) state.count = 0;
}

kernel void countPrepare(uint id [[thread_position_in_grid]],
                         device CountState &state [[buffer(0)]]) {
    if (id != 0) return;
    uint groups = (state.count + SORT_GROUP - 1) / SORT_GROUP;
    uint supers = (groups + SORT_SUPER - 1) / SORT_SUPER;
    state.groupCount = groups;
    state.superCount = supers;
    state.groupDispatch[0] = groups; state.groupDispatch[1] = 1; state.groupDispatch[2] = 1;
    state.superDispatch[0] = supers; state.superDispatch[1] = 1; state.superDispatch[2] = 1;
}

// MARK: Projection and culling

// Projects a splat to its screen ellipse. Returns false if it cannot
// contribute to the image.
static inline bool projectSplat(const Splat s, constant Uniforms &u, thread Projected &out) {
    float3 v = (u.view * float4(s.position.xyz, 1)).xyz;
    float depth = -v.z;
    if (depth < u.near) return false;
    float2 centre = u.focal * v.xy / depth;

    // Project the 3D covariance to a 2D screen-space covariance (EWA):
    // cov2D = J W Sigma W^T J^T, with J the Jacobian of the perspective
    // projection at the splat centre and W the view rotation.
    float3x3 sigma = float3x3(float3(s.covA.x, s.covA.y, s.covA.z),
                              float3(s.covA.y, s.covB.x, s.covB.y),
                              float3(s.covA.z, s.covB.y, s.covB.z));
    float3x3 W = float3x3(u.view[0].xyz, u.view[1].xyz, u.view[2].xyz);
    float f = u.focal / depth;
    float3 t0 = float3(f, 0, f * v.x / depth) * W;   // rows of J * W
    float3 t1 = float3(0, f, f * v.y / depth) * W;
    float a = dot(t0, sigma * t0) + 0.3;             // +0.3px low-pass filter
    float b = dot(t0, sigma * t1);
    float c = dot(t1, sigma * t1) + 0.3;

    // Eigen-decompose to get the ellipse axes; each is sqrt(2) sigma long,
    // so a pixel offset d has r^2 = (d.axis1 / major)^2 + (d.axis2 / minor)^2
    // and the Gaussian is exp(-r^2).
    float mid = 0.5 * (a + c);
    float radius = length(float2(0.5 * (a - c), b));
    float lambda1 = mid + radius;
    float lambda2 = max(mid - radius, 0.1);
    float2 e = float2(b, lambda1 - a);
    float2 axis1 = dot(e, e) > 1e-12 ? normalize(e)
                                     : (a >= c ? float2(1, 0) : float2(0, 1));
    float2 axis2 = float2(-axis1.y, axis1.x);
    float major = min(sqrt(2.0 * lambda1), 2048.0);
    float minor = min(sqrt(2.0 * lambda2), 2048.0);

    // The splat is drawn out to r = 2; drop it if the bounding box of that
    // ellipse misses the viewport.
    float2 m1 = major * axis1, m2 = minor * axis2;
    float2 reach = 2.0 * sqrt(m1 * m1 + m2 * m2);
    if (any(abs(centre) - reach > u.viewport * 0.5)) return false;

    float2 q1 = axis1 / major, q2 = axis2 / minor;
    out.centre = centre;
    out.conic = float3(q1.x * q1.x + q2.x * q2.x,
                       q1.x * q1.y + q2.x * q2.y,
                       q1.y * q1.y + q2.y * q2.y);
    out.color = half4(s.color);
    return true;
}

// Projects every splat and appends the ones that reach the screen to the
// list to be sorted: the footprint goes into the next free slot, and the sort
// receives the slot number with a depth key (ascending from near to far). The
// order of the list is arbitrary; the sort fixes it.
kernel void cullSplats(uint id [[thread_position_in_grid]],
                       const device Splat *splats [[buffer(0)]],
                       device uint *keys [[buffer(1)]],
                       device uint *slots [[buffer(2)]],
                       device atomic_uint *visible [[buffer(3)]],   // CountState.count
                       constant Uniforms &u [[buffer(4)]],
                       device Projected *projected [[buffer(5)]]) {
    if (id >= u.count) return;
    Splat s = splats[id];
    Projected p;
    if (!projectSplat(s, u, p)) return;

    uint slot = atomic_fetch_add_explicit(visible, 1, memory_order_relaxed);
    float depth = dot(u.depthRow.xyz, s.position.xyz) + u.depthRow.w;
    keys[slot] = KEY_MAX - uint(clamp(depth * u.keyScale, 0.0f, float(KEY_MAX)));
    slots[slot] = slot;
    projected[slot] = p;
}

// MARK: Tile binning
//
// The screen is divided into square tiles. Each visible splat is entered
// into the list of every tile its bounding box touches. Entries are written
// in depth order and then stable-sorted by tile, so each tile's entries end
// up contiguous and still nearest first.
//
// Small tiles make short lists, which is what the rasteriser wants, but big
// splats then need many entries each. So the tile size is chosen per camera
// move: the smallest of TILE_LEVELS doublings whose entries fit the buffers.

#define TILE_LEVELS 6u
#define TILE_UNIT_SHIFT 4u     // entry totals are kept in units of 16
#define TILE_MEASURE_CAP 4096u // per splat, when totalling; keeps the sums in range

// Must match `TileGrid` in Renderer.swift.
struct TileGrid {
    uint size;                 // chosen tile edge in pixels
    uint wide;
    uint high;
    uint pad;
    uint wanted[8];            // per level: entries needed, in units (see above)
};

// A footprint's bounding box in pixels, y down, clamped to the viewport: lo.xy, hi.xy.
static inline float4 footprintBox(const Projected p, float2 viewport) {
    float det = p.conic.x * p.conic.z - p.conic.y * p.conic.y;
    float2 reach = 2.0 * sqrt(float2(p.conic.z, p.conic.x) / det);
    float2 c = float2(p.centre.x + 0.5 * viewport.x, 0.5 * viewport.y - p.centre.y);
    float2 last = viewport - 1.0;
    return float4(clamp(c - reach, float2(0), last), clamp(c + reach, float2(0), last));
}

static inline uint2 tilesAcross(float2 viewport, uint size) {
    return (uint2(viewport) + size - 1) / size;
}

// The inclusive range of tiles a box touches: x0, y0, x1, y1.
static inline uint4 tileRect(float4 box, uint size, uint2 tiles) {
    return uint4(min(uint2(box.xy) / size, tiles - 1), min(uint2(box.zw) / size, tiles - 1));
}

static inline uint tileArea(uint4 rect) {
    return (rect.z - rect.x + 1) * (rect.w - rect.y + 1);
}

kernel void gridReset(uint id [[thread_position_in_grid]],
                      device TileGrid &grid [[buffer(0)]]) {
    if (id != 0) return;
    for (uint level = 0; level < TILE_LEVELS; level++) grid.wanted[level] = 0;
}

// Per visible splat: totals the entries it would need at each tile size.
kernel void tileMeasure(uint group [[threadgroup_position_in_grid]],
                        uint local [[thread_index_in_threadgroup]],
                        const device Projected *projected [[buffer(0)]],
                        const device CountState &visible [[buffer(1)]],
                        device atomic_uint *wanted [[buffer(2)]],     // TileGrid.wanted
                        constant Uniforms &u [[buffer(3)]]) {
    threadgroup atomic_uint sums[TILE_LEVELS];
    if (local < TILE_LEVELS) atomic_store_explicit(&sums[local], 0, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint slot = group * SORT_GROUP + local;
    if (slot < visible.count) {
        float4 box = footprintBox(projected[slot], u.viewport);
        for (uint level = 0; level < TILE_LEVELS; level++) {
            uint size = u.minTileSize << level;
            uint tiles = min(tileArea(tileRect(box, size, tilesAcross(u.viewport, size))), TILE_MEASURE_CAP);
            atomic_fetch_add_explicit(&sums[level], tiles, memory_order_relaxed);
        }
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    // One add per group and level to the shared totals.
    if (local < TILE_LEVELS) {
        uint total = atomic_load_explicit(&sums[local], memory_order_relaxed);
        uint units = (total + (1u << TILE_UNIT_SHIFT) - 1) >> TILE_UNIT_SHIFT;
        if (units > 0) atomic_fetch_add_explicit(&wanted[local], units, memory_order_relaxed);
    }
}

// A single thread: picks the smallest tile size whose entries fit.
kernel void gridChoose(uint id [[thread_position_in_grid]],
                       device TileGrid &grid [[buffer(0)]],
                       constant Uniforms &u [[buffer(1)]]) {
    if (id != 0) return;
    uint level = 0;
    while (level < TILE_LEVELS - 1 && grid.wanted[level] > (u.entryCapacity >> TILE_UNIT_SHIFT)) level++;
    grid.size = u.minTileSize << level;
    uint2 tiles = tilesAcross(u.viewport, grid.size);
    grid.wide = tiles.x;
    grid.high = tiles.y;
}

static inline uint saturatingAdd(uint a, uint b) {
    uint sum = a + b;
    return sum < a ? 0xffffffffu : sum;
}

// Per depth-sorted splat: how many tiles it touches, as a running total
// within its thread group (offsets), plus each group's total.
kernel void tileCount(uint group [[threadgroup_position_in_grid]],
                      uint local [[thread_index_in_threadgroup]],
                      const device Projected *projected [[buffer(0)]],
                      const device uint *sortedSlots [[buffer(1)]],
                      device uint *offsets [[buffer(2)]],
                      device uint *groupTotals [[buffer(3)]],
                      const device CountState &visible [[buffer(4)]],
                      constant Uniforms &u [[buffer(5)]],
                      const device TileGrid &grid [[buffer(6)]]) {
    threadgroup uint sums[SORT_GROUP];
    threadgroup uint next[SORT_GROUP];
    uint i = group * SORT_GROUP + local;
    uint tiles = 0;
    if (i < visible.count) {
        tiles = tileArea(tileRect(footprintBox(projected[sortedSlots[i]], u.viewport),
                                  grid.size, uint2(grid.wide, grid.high)));
    }
    // Prefix sum across the group in log2(SORT_GROUP) doubling steps.
    sums[local] = tiles;
    threadgroup_barrier(mem_flags::mem_threadgroup);
    for (uint step = 1; step < SORT_GROUP; step <<= 1) {
        next[local] = sums[local] + (local >= step ? sums[local - step] : 0);
        threadgroup_barrier(mem_flags::mem_threadgroup);
        sums[local] = next[local];
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
    if (i < visible.count) offsets[i] = sums[local] - tiles;
    if (local == SORT_GROUP - 1) groupTotals[group] = sums[local];
}

// One thread per run of SORT_SUPER groups: replaces each group total with
// the total of earlier groups in the run, and records the run's total.
kernel void tileScanGroups(uint run [[threadgroup_position_in_grid]],
                           device uint *groupTotals [[buffer(0)]],
                           device uint *runTotals [[buffer(1)]],
                           const device CountState &visible [[buffer(2)]]) {
    uint end = min((run + 1) * SORT_SUPER, visible.groupCount);
    uint sum = 0;
    for (uint group = run * SORT_SUPER; group < end; group++) {
        uint n = groupTotals[group];
        groupTotals[group] = sum;
        sum = saturatingAdd(sum, n);
    }
    runTotals[run] = sum;
}

// A single thread: replaces each run total with the total of earlier runs,
// and sets the number of entries to be written.
kernel void tileScanRuns(uint id [[thread_position_in_grid]],
                         device uint *runTotals [[buffer(0)]],
                         device CountState &entries [[buffer(1)]],
                         const device CountState &visible [[buffer(2)]],
                         constant Uniforms &u [[buffer(3)]]) {
    if (id != 0) return;
    uint sum = 0;
    for (uint run = 0; run < visible.superCount; run++) {
        uint n = runTotals[run];
        runTotals[run] = sum;
        sum = saturatingAdd(sum, n);
    }
    entries.wanted = sum;
    // Entries are numbered nearest splat first, so anything beyond the
    // capacity belongs to the farthest splats.
    entries.count = min(sum, u.entryCapacity);
}

// Per depth-sorted splat: writes one (tile, footprint slot) entry per tile.
kernel void tileEmit(uint i [[thread_position_in_grid]],
                     const device Projected *projected [[buffer(0)]],
                     const device uint *sortedSlots [[buffer(1)]],
                     const device uint *offsets [[buffer(2)]],
                     const device uint *groupTotals [[buffer(3)]],
                     const device uint *runTotals [[buffer(4)]],
                     device uint *entryTiles [[buffer(5)]],
                     device uint *entrySlots [[buffer(6)]],
                     const device CountState &visible [[buffer(7)]],
                     constant Uniforms &u [[buffer(8)]],
                     const device TileGrid &grid [[buffer(9)]]) {
    if (i >= visible.count) return;
    uint group = i / SORT_GROUP;
    uint entry = saturatingAdd(saturatingAdd(runTotals[group / SORT_SUPER], groupTotals[group]), offsets[i]);
    if (entry >= u.entryCapacity) return;
    uint slot = sortedSlots[i];
    uint4 rect = tileRect(footprintBox(projected[slot], u.viewport), grid.size, uint2(grid.wide, grid.high));
    for (uint y = rect.y; y <= rect.w; y++) {
        for (uint x = rect.x; x <= rect.z; x++) {
            if (entry >= u.entryCapacity) return;
            entryTiles[entry] = y * grid.wide + x;
            entrySlots[entry] = slot;
            entry++;
        }
    }
}

// Per tile: empties its range. A range is two words, first entry and one past
// the last, kept as separate words because different threads write each.
kernel void tileClear(uint tile [[thread_position_in_grid]],
                      device uint *ranges [[buffer(0)]],
                      const device TileGrid &grid [[buffer(1)]]) {
    if (tile >= grid.wide * grid.high) return;
    ranges[2 * tile] = 0;
    ranges[2 * tile + 1] = 0;
}

// Per tile-sorted entry: records where each tile's entries start and end.
kernel void tileRanges(uint i [[thread_position_in_grid]],
                       const device uint *entryTiles [[buffer(0)]],
                       device uint *ranges [[buffer(1)]],
                       const device CountState &entries [[buffer(2)]]) {
    if (i >= entries.count) return;
    uint tile = entryTiles[i];
    if (i == 0 || entryTiles[i - 1] != tile) ranges[2 * tile] = i;
    if (i == entries.count - 1 || entryTiles[i + 1] != tile) ranges[2 * tile + 1] = i + 1;
}

// MARK: Rasterisation

// Per pixel: blends the splats in its tile front to back, and stops as soon
// as the pixel is opaque. That early exit is what the hardware rasteriser
// cannot do for blended geometry.
kernel void rasterTiles(uint2 pixel [[thread_position_in_grid]],
                        texture2d<float, access::write> target [[texture(0)]],
                        const device Projected *projected [[buffer(0)]],
                        const device uint *entrySlots [[buffer(1)]],
                        const device uint *ranges [[buffer(2)]],
                        constant Uniforms &u [[buffer(3)]],
                        const device TileGrid &grid [[buffer(4)]]) {
    if (pixel.x >= uint(u.viewport.x) || pixel.y >= uint(u.viewport.y)) return;
    uint2 range = uint2(0);
    if (u.count > 0) {             // otherwise nothing is loaded and the buffers are placeholders
        uint tile = (pixel.y / grid.size) * grid.wide + pixel.x / grid.size;
        range = uint2(ranges[2 * tile], ranges[2 * tile + 1]);
    }
    // The pixel's sample point, relative to the viewport centre, y up.
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * u.viewport.x,
                          0.5 * u.viewport.y - float(pixel.y) - 0.5);
    float3 color = float3(0);
    float remaining = 1;           // how much of what lies behind still shows through
    for (uint i = range.x; i < range.y; i++) {
        Projected p = projected[entrySlots[i]];
        float2 d = point - p.centre;
        float r2 = p.conic.x * d.x * d.x + 2.0 * p.conic.y * d.x * d.y + p.conic.z * d.y * d.y;
        if (r2 > 4.0) continue;
        float alpha = float(p.color.a) * exp(-r2);
        color += remaining * alpha * float3(p.color.rgb);
        remaining *= 1.0 - alpha;
        if (remaining < 1.0 / 255.0) break;
    }
    color += remaining * u.background.rgb;
    target.write(float4(color, 1), pixel);
}

// MARK: Radix sort
//
// A stable least-significant-digit radix sort of (key, value) pairs, 8 bits
// per pass. Every element gets its own GPU thread. Threads work in groups of
// SORT_GROUP consecutive elements and cooperate through threadgroup memory:
//
//   sortHistogram     per group, count how often each digit occurs
//   sortBlockOffsets  \  turn the counts into "occurrences in earlier groups",
//   sortSuperOffsets   } scanning in two levels so no thread walks far,
//   sortDigitOffsets  /  and find each digit's first output slot
//   sortScatter       move each element to digit start + earlier groups + its
//                     rank among equal digits in its own group
//
// Ranking by original position keeps every pass stable, which the next pass
// relies on.

static inline uint sortDigit(uint key, uint shift) { return (key >> shift) & (SORT_RADIX - 1); }

// table[group * SORT_RADIX + digit] = occurrences of the digit in the group.
// Keeping a group's counts together means the threads of a group read and
// write one small block of memory.
kernel void sortHistogram(uint group [[threadgroup_position_in_grid]],
                          uint local [[thread_index_in_threadgroup]],
                          const device uint *keys [[buffer(0)]],
                          device uint *table [[buffer(1)]],
                          const device CountState &state [[buffer(2)]],
                          constant uint &shift [[buffer(3)]]) {
    threadgroup atomic_uint counts[SORT_RADIX];
    atomic_store_explicit(&counts[local], 0, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint i = group * SORT_GROUP + local;
    if (i < state.count) {
        atomic_fetch_add_explicit(&counts[sortDigit(keys[i], shift)], 1, memory_order_relaxed);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    table[group * SORT_RADIX + local] = atomic_load_explicit(&counts[local], memory_order_relaxed);
}

// One thread per (run of SORT_SUPER groups, digit): replaces each count with
// the occurrences earlier in the run, and records the run's total.
kernel void sortBlockOffsets(uint2 id [[thread_position_in_grid]],
                             device uint *table [[buffer(0)]],
                             device uint *superTable [[buffer(1)]],
                             const device CountState &state [[buffer(2)]]) {
    uint run = id.x, digit = id.y;
    uint end = min((run + 1) * SORT_SUPER, state.groupCount);
    uint sum = 0;
    for (uint group = run * SORT_SUPER; group < end; group++) {
        uint n = table[group * SORT_RADIX + digit];
        table[group * SORT_RADIX + digit] = sum;
        sum += n;
    }
    superTable[run * SORT_RADIX + digit] = sum;
}

// One thread per digit: replaces each run total with the occurrences in
// earlier runs, and records the digit's overall total.
kernel void sortSuperOffsets(uint digit [[thread_position_in_grid]],
                             device uint *superTable [[buffer(0)]],
                             device uint *totals [[buffer(1)]],
                             const device CountState &state [[buffer(2)]]) {
    if (digit >= SORT_RADIX) return;
    uint sum = 0;
    for (uint run = 0; run < state.superCount; run++) {
        uint n = superTable[run * SORT_RADIX + digit];
        superTable[run * SORT_RADIX + digit] = sum;
        sum += n;
    }
    totals[digit] = sum;
}

// A single thread: turns the digit totals into each digit's first output slot.
kernel void sortDigitOffsets(uint id [[thread_position_in_grid]],
                             device uint *totals [[buffer(0)]]) {
    if (id != 0) return;
    uint sum = 0;
    for (uint d = 0; d < SORT_RADIX; d++) {
        uint n = totals[d];
        totals[d] = sum;
        sum += n;
    }
}

// Moves each key and value to its sorted position for this digit.
kernel void sortScatter(uint group [[threadgroup_position_in_grid]],
                        uint local [[thread_index_in_threadgroup]],
                        const device uint *keysIn [[buffer(0)]],
                        const device uint *valuesIn [[buffer(1)]],
                        device uint *keysOut [[buffer(2)]],
                        device uint *valuesOut [[buffer(3)]],
                        const device uint *table [[buffer(4)]],
                        const device uint *superTable [[buffer(5)]],
                        const device uint *totals [[buffer(6)]],
                        const device CountState &state [[buffer(7)]],
                        constant uint &shift [[buffer(8)]]) {
    // One bit per (digit, thread): set when that thread's element has that digit.
    threadgroup atomic_uint masks[SORT_RADIX * SORT_WORDS];
    for (uint w = 0; w < SORT_WORDS; w++) {
        atomic_store_explicit(&masks[local * SORT_WORDS + w], 0, memory_order_relaxed);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint i = group * SORT_GROUP + local;
    bool live = i < state.count;
    uint key = live ? keysIn[i] : 0;
    uint digit = sortDigit(key, shift);
    uint word = local >> 5, bit = 1u << (local & 31);
    if (live) atomic_fetch_or_explicit(&masks[digit * SORT_WORDS + word], bit, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (!live) return;

    // Rank = elements with the same digit that come earlier in this group.
    uint rank = popcount(atomic_load_explicit(&masks[digit * SORT_WORDS + word], memory_order_relaxed) & (bit - 1));
    for (uint w = 0; w < word; w++) {
        rank += popcount(atomic_load_explicit(&masks[digit * SORT_WORDS + w], memory_order_relaxed));
    }
    uint slot = totals[digit]
              + superTable[(group / SORT_SUPER) * SORT_RADIX + digit]
              + table[group * SORT_RADIX + digit]
              + rank;
    keysOut[slot] = key;
    valuesOut[slot] = valuesIn[i];
}
