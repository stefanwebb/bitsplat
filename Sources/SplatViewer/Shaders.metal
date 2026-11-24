#include <metal_stdlib>
using namespace metal;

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
    float2 viewport;   // drawable size in pixels
    float focal;       // focal length in pixels
    float near;
    float4 depthRow;   // depth above the far bound = dot(depthRow.xyz, position) + depthRow.w
    float keyScale;    // maps the depth range onto 0 ... 2^24 - 1
    uint count;        // splats in the model
};

struct VertexOut {
    float4 position [[position]];
    float4 color;
    float2 uv;         // quad-local coordinate, in units of sqrt(2)*sigma
};

// A visible splat's footprint on screen, computed once per camera move.
// Must match `ProjectedSplat` in Renderer.swift.
struct Projected {
    float2 centre;     // pixels relative to the viewport centre, y up
    float2 major;      // ellipse axes in pixels, each sqrt(2) sigma long
    float2 minor;
    half4 color;       // rgb (display space), a = opacity
};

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

    // Eigen-decompose to get the ellipse axes.
    float mid = 0.5 * (a + c);
    float radius = length(float2(0.5 * (a - c), b));
    float lambda1 = mid + radius;
    float lambda2 = max(mid - radius, 0.1);
    float2 e = float2(b, lambda1 - a);
    float2 axis1 = dot(e, e) > 1e-12 ? normalize(e)
                                     : (a >= c ? float2(1, 0) : float2(0, 1));
    float2 axis2 = float2(-axis1.y, axis1.x);
    float2 major = min(sqrt(2.0 * lambda1), 2048.0) * axis1;
    float2 minor = min(sqrt(2.0 * lambda2), 2048.0) * axis2;

    // The splat is drawn out to 2 units along each axis; drop it if the
    // bounding box of that ellipse misses the viewport.
    float2 reach = 2.0 * sqrt(major * major + minor * minor);
    if (any(abs(centre) - reach > u.viewport * 0.5)) return false;

    out.centre = centre;
    out.major = major;
    out.minor = minor;
    out.color = half4(s.color);
    return true;
}

// Places one corner of a visible splat's quad. Instances arrive far to near.
vertex VertexOut splatVertex(uint vertexID [[vertex_id]],
                             uint instanceID [[instance_id]],
                             const device Projected *projected [[buffer(0)]],
                             const device uint *order [[buffer(1)]],
                             constant Uniforms &u [[buffer(2)]]) {
    Projected p = projected[order[instanceID]];

    // Triangle-strip quad covering +-2 * sqrt(2) sigma along each axis.
    float2 corner = float2(vertexID & 1, vertexID >> 1) * 4.0 - 2.0;
    float2 pixel = p.centre + corner.x * p.major + corner.y * p.minor;

    VertexOut out;
    out.position = float4(pixel / (u.viewport * 0.5), 0.5, 1);
    out.color = float4(p.color);
    out.uv = corner;
    return out;
}

fragment float4 splatFragment(VertexOut in [[stage_in]]) {
    float r2 = dot(in.uv, in.uv);
    if (r2 > 4.0) discard_fragment();
    float alpha = in.color.a * exp(-r2);
    return float4(in.color.rgb * alpha, alpha);      // premultiplied
}

// MARK: Culling
//
// GPU-side counts. A count is accumulated atomically by one kernel, then
// `countPrepare` derives everything later passes need from it, so the CPU
// never has to read it back.

#define SORT_GROUP 256u    // threads per group; equals SORT_RADIX so thread t owns digit t
#define SORT_RADIX 256u
#define SORT_SUPER 256u    // groups per first-level scan
#define SORT_WORDS (SORT_GROUP / 32u)

// Must match `CountState` in GPUSort.swift.
struct CountState {
    uint count;            // elements to sort
    uint groupCount;       // thread groups covering them
    uint superCount;       // runs of SORT_SUPER groups
    uint pad0;
    uint groupDispatch[4]; // indirect dispatch arguments: one thread group per group
    uint superDispatch[4]; // indirect dispatch arguments: one thread group per run
    uint drawArguments[4]; // indirect draw: 4 vertices, `count` instances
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
    state.drawArguments[0] = 4; state.drawArguments[1] = state.count;
    state.drawArguments[2] = 0; state.drawArguments[3] = 0;
}

// Projects every splat and appends the ones that reach the screen to the
// list to be sorted: the footprint goes into the next free slot, and the sort
// receives the slot number with a depth key (ascending from far to near). The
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
    keys[slot] = uint(clamp(depth * u.keyScale, 0.0f, 16777215.0f));
    slots[slot] = slot;
    projected[slot] = p;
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

// table[digit * groupCount + group] = occurrences of the digit in the group.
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

    table[local * state.groupCount + group] = atomic_load_explicit(&counts[local], memory_order_relaxed);
}

// One thread per (run of SORT_SUPER groups, digit): replaces each count with
// the occurrences earlier in the run, and records the run's total.
kernel void sortBlockOffsets(uint2 id [[thread_position_in_grid]],
                             device uint *table [[buffer(0)]],
                             device uint *superTable [[buffer(1)]],
                             const device CountState &state [[buffer(2)]]) {
    uint run = id.x, digit = id.y;
    device uint *column = table + digit * state.groupCount;
    uint end = min((run + 1) * SORT_SUPER, state.groupCount);
    uint sum = 0;
    for (uint group = run * SORT_SUPER; group < end; group++) {
        uint n = column[group];
        column[group] = sum;
        sum += n;
    }
    superTable[digit * state.superCount + run] = sum;
}

// One thread per digit: replaces each run total with the occurrences in
// earlier runs, and records the digit's overall total.
kernel void sortSuperOffsets(uint digit [[thread_position_in_grid]],
                             device uint *superTable [[buffer(0)]],
                             device uint *totals [[buffer(1)]],
                             const device CountState &state [[buffer(2)]]) {
    if (digit >= SORT_RADIX) return;
    device uint *row = superTable + digit * state.superCount;
    uint sum = 0;
    for (uint run = 0; run < state.superCount; run++) {
        uint n = row[run];
        row[run] = sum;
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
              + superTable[digit * state.superCount + group / SORT_SUPER]
              + table[digit * state.groupCount + group]
              + rank;
    keysOut[slot] = key;
    valuesOut[slot] = valuesIn[i];
}
