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
};

struct VertexOut {
    float4 position [[position]];
    float4 color;
    float2 uv;         // quad-local coordinate, in units of sqrt(2)*sigma
};

static VertexOut culled() {
    VertexOut out;
    out.position = float4(0, 0, 2, 1);   // outside the clip volume
    out.color = float4(0);
    out.uv = float2(0);
    return out;
}

vertex VertexOut splatVertex(uint vertexID [[vertex_id]],
                             uint instanceID [[instance_id]],
                             const device Splat *splats [[buffer(0)]],
                             const device uint *order [[buffer(1)]],
                             constant Uniforms &u [[buffer(2)]]) {
    Splat s = splats[order[instanceID]];

    float3 v = (u.view * float4(s.position.xyz, 1)).xyz;
    float depth = -v.z;
    if (depth < u.near) return culled();

    // Screen position in pixels relative to the viewport centre (y up).
    float2 centre = u.focal * v.xy / depth;
    float2 halfSize = u.viewport * 0.5;
    if (any(abs(centre) > halfSize * 1.3)) return culled();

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

    // Triangle-strip quad covering +-2 * sqrt(2) sigma along each axis.
    float2 corner = float2(vertexID & 1, vertexID >> 1) * 4.0 - 2.0;
    float2 pixel = centre + corner.x * major + corner.y * minor;

    VertexOut out;
    out.position = float4(pixel / halfSize, 0.5, 1);
    out.color = s.color;
    out.uv = corner;
    return out;
}

fragment float4 splatFragment(VertexOut in [[stage_in]]) {
    float r2 = dot(in.uv, in.uv);
    if (r2 > 4.0) discard_fragment();
    float alpha = in.color.a * exp(-r2);
    return float4(in.color.rgb * alpha, alpha);      // premultiplied
}

// MARK: Depth sort
//
// A least-significant-digit radix sort on 24-bit depth keys, 8 bits per pass.
// Every splat gets its own GPU thread. Threads work in groups of SORT_GROUP
// consecutive splats and cooperate through threadgroup memory:
//
//   sortHistogram     per group, count how often each digit occurs
//   sortBlockOffsets  \  turn the counts into "occurrences in earlier groups",
//   sortSuperOffsets   } scanning in two levels so no thread walks far,
//   sortDigitOffsets  /  and find each digit's first output slot
//   sortScatter       move each splat to digit start + earlier groups + its
//                     rank among equal digits in its own group
//
// Ranking by original position keeps every pass stable, which the next pass
// relies on.

#define SORT_GROUP 256u    // threads per group; equals SORT_RADIX so thread t owns digit t
#define SORT_RADIX 256u
#define SORT_SUPER 256u    // groups per first-level scan
#define SORT_WORDS (SORT_GROUP / 32u)

// Must match `SortUniforms` in Renderer.swift.
struct SortUniforms {
    float4 depthRow;   // depth above the far bound = dot(depthRow.xyz, position) + depthRow.w
    uint count;
    uint shift;        // bit offset of the digit sorted by this pass
    uint groupCount;
    uint superCount;
    float keyScale;    // maps the depth range onto 0 ... 2^24 - 1
};

static inline uint sortDigit(uint key, uint shift) { return (key >> shift) & (SORT_RADIX - 1); }

// Writes one key per splat, ascending from far to near, and resets the index
// list to 0, 1, 2, ...
kernel void sortKeys(uint id [[thread_position_in_grid]],
                     const device Splat *splats [[buffer(0)]],
                     device uint *keys [[buffer(1)]],
                     device uint *indices [[buffer(2)]],
                     constant SortUniforms &u [[buffer(3)]]) {
    if (id >= u.count) return;
    float depth = dot(u.depthRow.xyz, splats[id].position.xyz) + u.depthRow.w;
    keys[id] = uint(clamp(depth * u.keyScale, 0.0f, 16777215.0f));
    indices[id] = id;
}

// table[digit * groupCount + group] = occurrences of the digit in the group.
kernel void sortHistogram(uint group [[threadgroup_position_in_grid]],
                          uint local [[thread_index_in_threadgroup]],
                          const device uint *keys [[buffer(0)]],
                          device uint *table [[buffer(1)]],
                          constant SortUniforms &u [[buffer(2)]]) {
    threadgroup atomic_uint counts[SORT_RADIX];
    atomic_store_explicit(&counts[local], 0, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint i = group * SORT_GROUP + local;
    if (i < u.count) {
        atomic_fetch_add_explicit(&counts[sortDigit(keys[i], u.shift)], 1, memory_order_relaxed);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    table[local * u.groupCount + group] = atomic_load_explicit(&counts[local], memory_order_relaxed);
}

// One thread per (run of SORT_SUPER groups, digit): replaces each count with
// the occurrences earlier in the run, and records the run's total.
kernel void sortBlockOffsets(uint2 id [[thread_position_in_grid]],
                             device uint *table [[buffer(0)]],
                             device uint *superTable [[buffer(1)]],
                             constant SortUniforms &u [[buffer(2)]]) {
    uint run = id.x, digit = id.y;
    if (run >= u.superCount || digit >= SORT_RADIX) return;
    device uint *column = table + digit * u.groupCount;
    uint end = min((run + 1) * SORT_SUPER, u.groupCount);
    uint sum = 0;
    for (uint group = run * SORT_SUPER; group < end; group++) {
        uint n = column[group];
        column[group] = sum;
        sum += n;
    }
    superTable[digit * u.superCount + run] = sum;
}

// One thread per digit: replaces each run total with the occurrences in
// earlier runs, and records the digit's overall total.
kernel void sortSuperOffsets(uint digit [[thread_position_in_grid]],
                             device uint *superTable [[buffer(0)]],
                             device uint *totals [[buffer(1)]],
                             constant SortUniforms &u [[buffer(2)]]) {
    if (digit >= SORT_RADIX) return;
    device uint *row = superTable + digit * u.superCount;
    uint sum = 0;
    for (uint run = 0; run < u.superCount; run++) {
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

// Moves each splat's key and index to its sorted position for this digit.
kernel void sortScatter(uint group [[threadgroup_position_in_grid]],
                        uint local [[thread_index_in_threadgroup]],
                        const device uint *keysIn [[buffer(0)]],
                        const device uint *indicesIn [[buffer(1)]],
                        device uint *keysOut [[buffer(2)]],
                        device uint *indicesOut [[buffer(3)]],
                        const device uint *table [[buffer(4)]],
                        const device uint *superTable [[buffer(5)]],
                        const device uint *totals [[buffer(6)]],
                        constant SortUniforms &u [[buffer(7)]]) {
    // One bit per (digit, thread): set when that thread's splat has that digit.
    threadgroup atomic_uint masks[SORT_RADIX * SORT_WORDS];
    for (uint w = 0; w < SORT_WORDS; w++) {
        atomic_store_explicit(&masks[local * SORT_WORDS + w], 0, memory_order_relaxed);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint i = group * SORT_GROUP + local;
    bool live = i < u.count;
    uint key = live ? keysIn[i] : 0;
    uint digit = sortDigit(key, u.shift);
    uint word = local >> 5, bit = 1u << (local & 31);
    if (live) atomic_fetch_or_explicit(&masks[digit * SORT_WORDS + word], bit, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (!live) return;

    // Rank = splats with the same digit that come earlier in this group.
    uint rank = popcount(atomic_load_explicit(&masks[digit * SORT_WORDS + word], memory_order_relaxed) & (bit - 1));
    for (uint w = 0; w < word; w++) {
        rank += popcount(atomic_load_explicit(&masks[digit * SORT_WORDS + w], memory_order_relaxed));
    }
    uint slot = totals[digit]
              + superTable[digit * u.superCount + group / SORT_SUPER]
              + table[digit * u.groupCount + group]
              + rank;
    keysOut[slot] = key;
    indicesOut[slot] = indicesIn[i];
}
