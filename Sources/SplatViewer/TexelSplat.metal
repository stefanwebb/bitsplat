#include "ShaderCommon.h"

// The texel pipeline: Texel Splatting (Ebert, arXiv 2603.14587) over a scene
// of splats. The tile pipeline of Shaders.metal draws the scene from fixed
// points into the faces of cube maps (the probes), where its colours are
// settled once per texel; the passes here then put every texel on screen as
// a quad standing in the world where the texel's surface is.
//
//   captureFace     copy the finished part of a cube face out of the art grid into its probe
//   texelReset      empty the list of texels to draw
//   texelCull       list the texels of a face that hold a surface in view, each
//                   with which of its neighbours lie on the same surface
//   texelClamp      keep the count within the list
//   texelVertex     one quad per listed texel, on the cube round its probe's origin
//   texelFragment   its colour, dithered between two probes while they change places
//   backdropVertex, backdropFragment   the cube map itself behind the quads
//
// Three probes take part: one at the eye (or on a fine grid of its own, a
// step from it at most), drawn afresh whenever it moves, which sees what
// the picture needs but is as unsteady as an ordinary render; one at the
// corner of a much coarser grid in the world nearest the eye, which stays
// put while the eye moves within its cell, and whose texels are therefore
// the same from frame to frame; and the grid probe before it, while the
// picture cross-fades from the one to the other.

// A probe's six faces: the way each looks, and its up. Across a face u runs
// along `right` (forward x up) and v against `up`, as an image's rows do.
// Must match `TexelSplatter.faces` in TexelSplat.swift.
constant float3 faceForward[6] = { float3(1, 0, 0), float3(-1, 0, 0), float3(0, 1, 0), float3(0, -1, 0), float3(0, 0, 1), float3(0, 0, -1) };
constant float3 faceUp[6] = { float3(0, 1, 0), float3(0, 1, 0), float3(0, 0, 1), float3(0, 0, -1), float3(0, 1, 0), float3(0, 1, 0) };
constant float3 faceRight[6] = { float3(0, 0, 1), float3(0, 0, -1), float3(1, 0, 0), float3(1, 0, 0), float3(-1, 0, 0), float3(1, 0, 0) };

#define PROBE_EYE 0u
#define PROBE_GRID 1u
#define PROBE_PREVIOUS 2u
#define TEXEL_BITS 22u         // a texel's place in its face: faces are 2048 texels a side at most
#define TEXEL_SHOW_PROBES 1u   // tint every texel by the probe it came from
#define TEXEL_SMOOTH_SKY 2u    // where a probe shows nothing, the sky is drawn afresh for every screen pixel

// Must match `TexelFrame` in TexelSplat.swift.
struct TexelFrame {
    float4x4 viewProjection;    // the scene's space to clip space: depth is near / distance, so the far plane is at infinity
    float4x4 view;              // the scene's space to view space
    float4x4 viewToWorld;
    float4 origins[3];          // where each probe stands: the eye's, the grid's, the previous grid's
    float4 eye;                 // where the camera is
    float4 background;
    uint4 masks;                // per probe, a bit for each face that is drawn; w: which probe the backdrop is read from
    uint4 slots;                // per probe, which six layers of the textures are its faces'
    float2 viewport;            // the target, in pixels
    float2 shift;               // lens shift, in pixels, y up
    float2 slope;               // the tangent of half the field of view, across and up, with the lens shift added
    float focal;                // focal length in pixels
    float near;
    uint side;                  // texels along a face's edge
    uint capacity;              // texels the list has room for
    float fade;                 // how far the grid probe has taken over from the previous one, 0 to 1
    float expansion;            // texels a quad grows by on a side where its neighbour is on another surface
    float edgeStep;             // neighbours whose depths differ by less than this share are on one surface
    float eyeBias;              // the share of its distance an eye texel is pushed back by, so that grid texels win
    float ditherCell;           // screen pixels to a cell of the cross-fade's pattern
    uint flags;
};

// The direction of a point on a face, with a length of 1 along the face's axis.
static inline float3 texelDirection(uint face, float2 uv) {
    float2 at = 2.0 * uv - 1.0;
    return faceForward[face] + at.x * faceRight[face] - at.y * faceUp[face];
}

// The face a direction falls on and where on it, in units of the face.
static inline float3 faceOf(float3 d) {
    float3 a = abs(d);
    uint face = a.x >= a.y && a.x >= a.z ? (d.x > 0.0 ? 0u : 1u) : a.y >= a.z ? (d.y > 0.0 ? 2u : 3u) : (d.z > 0.0 ? 4u : 5u);
    float along = dot(d, faceForward[face]);
    return float3(0.5 + 0.5 * dot(d, faceRight[face]) / along, 0.5 - 0.5 * dot(d, faceUp[face]) / along, float(face));
}

// Must match the pair of vectors `TexelSplatter.encodeCapture` passes.
struct Capture {
    uint4 region;       // the part of the face that was drawn: its corner, and its size
    uint border;
    uint layer;
};

// Only the part of a face that a view can take in is drawn, on an art grid
// with a border of spare texels round it for the passes that look at a
// texel's neighbours; this copies that part into its place in the layer,
// with each texel's depth along the face's axis (the Chebyshev distance from
// the probe's origin) and which instance it shows. The colour's alpha says
// whether the scene covers any of the texel.
kernel void captureFace(uint2 pixel [[thread_position_in_grid]],
                        texture2d<float, access::read> art [[texture(0)]],
                        texture2d<float, access::read> depths [[texture(1)]],
                        texture2d<uint, access::read> ids [[texture(2)]],
                        texture2d_array<float, access::write> probeColors [[texture(3)]],
                        texture2d_array<float, access::write> probeDepths [[texture(4)]],
                        texture2d_array<uint, access::write> probeIDs [[texture(5)]],
                        texture2d<float, access::read> coverage [[texture(6)]],
                        constant Capture &capture [[buffer(0)]]) {
    if (pixel.x >= capture.region.z || pixel.y >= capture.region.w) return;
    uint2 from = pixel + capture.border, to = pixel + capture.region.xy;
    probeColors.write(float4(saturate(art.read(from).rgb), coverage.read(from).a > 0.0 ? 1 : 0), to, capture.layer);
    probeDepths.write(float4(depths.read(from).r), to, capture.layer);
    probeIDs.write(uint4(min(ids.read(from).g, 65535u)), to, capture.layer);
}

// Must match `MTLDrawPrimitivesIndirectArguments`.
struct DrawArguments {
    uint vertexCount;
    atomic_uint instanceCount;
    uint vertexStart;
    uint baseInstance;
};

kernel void texelReset(uint id [[thread_position_in_grid]],
                       device DrawArguments &draw [[buffer(0)]]) {
    draw.vertexCount = 6;
    atomic_store_explicit(&draw.instanceCount, 0, memory_order_relaxed);
    draw.vertexStart = 0;
    draw.baseInstance = 0;
}

kernel void texelClamp(uint id [[thread_position_in_grid]],
                       device DrawArguments &draw [[buffer(0)]],
                       constant TexelFrame &t [[buffer(1)]]) {
    atomic_store_explicit(&draw.instanceCount, min(atomic_load_explicit(&draw.instanceCount, memory_order_relaxed), t.capacity), memory_order_relaxed);
}

// One face of one probe: every texel that holds a surface the camera could
// see goes on the list, as its probe and face, its place in the face, and a
// bit for each of its four neighbours that lies on the same surface.
kernel void texelCull(uint2 pixel [[thread_position_in_grid]],
                      texture2d_array<float, access::read> depths [[texture(0)]],
                      texture2d_array<uint, access::read> ids [[texture(1)]],
                      device uint *visible [[buffer(0)]],
                      device DrawArguments &draw [[buffer(1)]],
                      constant TexelFrame &t [[buffer(2)]],
                      constant uint2 &which [[buffer(3)]],             // probe, face
                      const device uint4 *regions [[buffer(4)]]) {    // per layer, the part that holds texels: x0, y0, x1, y1
    uint probe = which.x, face = which.y, layer = t.slots[probe] * 6 + face;
    uint4 region = regions[layer];
    pixel += region.xy;
    if (pixel.x >= region.z || pixel.y >= region.w) return;
    float depth = depths.read(pixel, layer).r;
    if (!(depth < INFINITY)) return;
    float side = float(t.side);
    float3 world = t.origins[probe].xyz + texelDirection(face, (float2(pixel) + 0.5) / side) * depth;

    // In view? A quad reaches about a texel and a half from its centre at most.
    float3 v = (t.view * float4(world, 1)).xyz;
    float reach = depth * (3.0 + 2.0 * t.expansion) / side;
    float distance = -v.z;
    if (distance + reach < t.near) return;
    float2 slant = sqrt(1.0 + t.slope * t.slope);
    if (abs(v.x) - distance * t.slope.x > reach * slant.x || abs(v.y) - distance * t.slope.y > reach * slant.y) return;

    // A texel of the previous grid probe is drawn only where the eye's probe
    // shows the same object that way: what it shows of anything else is
    // hidden from the eye, or is no longer there.
    if (probe == PROBE_PREVIOUS && t.masks.w == PROBE_EYE) {
        float3 seen = faceOf(world - t.origins[PROBE_EYE].xyz);
        uint eyeFace = uint(seen.z);
        if (t.masks[PROBE_EYE] & (1u << eyeFace)) {
            uint2 at = uint2(clamp(seen.xy * side, 0.0, side - 1.0));
            uint eyeLayer = t.slots[PROBE_EYE] * 6 + eyeFace;
            uint4 held = regions[eyeLayer];
            if (all(at >= held.xy) && all(at < held.zw) && ids.read(at, eyeLayer).r != ids.read(pixel, layer).r) return;
        }
    }

    // Left, right, above, below. A neighbour over the face's edge, or the
    // edge of the part that was drawn, counts as on the same surface: the
    // next face's texels meet this one's there.
    uint joined = 15u;
    const int2 steps[4] = { int2(-1, 0), int2(1, 0), int2(0, -1), int2(0, 1) };
    for (uint i = 0; i < 4; i++) {
        int2 at = int2(pixel) + steps[i];
        if (at.x < int(region.x) || at.y < int(region.y) || at.x >= int(region.z) || at.y >= int(region.w)) continue;
        float other = depths.read(uint2(at), layer).r;
        if (!(other < INFINITY) || abs(depth - other) >= t.edgeStep * max(depth, other)) joined &= ~(1u << i);
    }
    uint slot = atomic_fetch_add_explicit(&draw.instanceCount, 1, memory_order_relaxed);
    if (slot < t.capacity) visible[slot] = (probe * 6 + face) << (TEXEL_BITS + 4) | joined << TEXEL_BITS | (pixel.y * t.side + pixel.x);
}

struct TexelQuad {
    float4 position [[position]];
    uint texel [[flat]];        // x, y in the low and high halves
    uint source [[flat]];       // the layer, and from bit 8 the probe
};

// A texel's quad lies on the cube round its probe's origin on which the
// texel's surface is: every corner is as far along the face's axis as the
// texel is deep. Where a neighbour is on another surface the quad grows on
// that side, to close the gaps that open when the camera stands away from
// the origin (the depth buffer settles what overlaps). Where the neighbour is
// on the same surface it grows only a little, by more the more glancing the
// view, and only to the right and downwards: one of every two neighbours
// reaching for the other closes the gap between them, and where they lie in
// one plane, as on a wall square to the face, the one that is reached into
// is drawn in front, so that each shows exactly its own texel.
vertex TexelQuad texelVertex(uint vertexID [[vertex_id]],
                             uint instance [[instance_id]],
                             const device uint *visible [[buffer(0)]],
                             constant TexelFrame &t [[buffer(1)]],
                             texture2d_array<float, access::read> depths [[texture(0)]]) {
    uint entry = visible[instance];
    uint index = entry & ((1u << TEXEL_BITS) - 1u), joined = (entry >> TEXEL_BITS) & 15u, code = entry >> (TEXEL_BITS + 4);
    uint probe = code / 6, face = code % 6, layer = t.slots[probe] * 6 + face;
    uint2 pixel = uint2(index % t.side, index / t.side);
    float depth = depths.read(pixel, layer).r;
    float side = float(t.side);
    float3 origin = t.origins[probe].xyz;
    float2 centre = (float2(pixel) + 0.5) / side;
    float3 at = origin + texelDirection(face, centre) * depth;

    float facing = max(abs(dot(normalize(at - t.eye.xyz), faceForward[face])), 0.14);
    float glancing = sqrt(1.0 - facing * facing) / facing;
    float apart = (0.5 + t.expansion) / side, own = 0.5 / side, reaching = (0.65 + 0.384 * glancing) / side;
    float left = joined & 1u ? own : apart, right = joined & 2u ? reaching : apart;
    float above = joined & 4u ? own : apart, below = joined & 8u ? reaching : apart;
    // Two triangles: 0 1 2, 0 2 3, round from the top left.
    const uint corners[6] = { 0, 1, 2, 0, 2, 3 };
    uint corner = corners[vertexID];
    float2 uv = float2(corner == 0 || corner == 3 ? centre.x - left : centre.x + right,
                       corner < 2 ? centre.y - above : centre.y + below);
    // A corner past the face's edge is drawn back onto the cube.
    float3 direction = texelDirection(face, uv);
    float3 world = origin + direction * (depth / max(max(abs(direction.x), abs(direction.y)), abs(direction.z)));

    TexelQuad out;
    out.position = t.viewProjection * float4(world, 1);
    // Quads that tie in depth, as all those of a wall square to its face do
    // where they overlap, are told apart the same way every frame, and by
    // far more than the depth buffer's precision: each is a step nearer than
    // its neighbour on the left and two than the one above (but for one
    // column in 64 and one row in 32, where the count starts again).
    uint nudge = (pixel.x + 2 * pixel.y) & 63u;
    out.position.z *= 1.0 + float(nudge) * 4e-6;
    if (probe == PROBE_EYE) out.position.z *= 1.0 - t.eyeBias;
    out.texel = pixel.x | pixel.y << 16;
    out.source = layer | probe << 8;
    return out;
}

static inline float bayer4(uint2 cell) {
    const float pattern[16] = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
    return (pattern[(cell.y & 3u) * 4 + (cell.x & 3u)] + 0.5) / 16.0;
}

// While the grid probe changes places the picture is a pattern of both: the
// new one where the pattern's threshold is under the fade, the old elsewhere.
fragment float4 texelFragment(TexelQuad in [[stage_in]],
                              constant TexelFrame &t [[buffer(1)]],
                              texture2d_array<float, access::read> colors [[texture(0)]]) {
    uint probe = in.source >> 8;
    if (probe != PROBE_EYE && t.fade < 1.0) {
        bool fresh = bayer4(uint2(in.position.xy / t.ditherCell)) < t.fade;
        if (fresh != (probe == PROBE_GRID)) discard_fragment();
    }
    float3 color = colors.read(uint2(in.texel & 0xFFFFu, in.texel >> 16), in.source & 0xFFu).rgb;
    if (t.flags & TEXEL_SHOW_PROBES) {
        const float3 tints[3] = { float3(1.0, 0.25, 0.2), float3(0.3, 1.0, 0.35), float3(0.3, 0.45, 1.0) };
        color = mix(color, tints[probe], 0.55);
    }
    return float4(color, 1);
}

struct Backdrop {
    float4 position [[position]];
};

vertex Backdrop backdropVertex(uint vertexID [[vertex_id]]) {
    const float2 corners[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    return Backdrop { float4(corners[vertexID], 0, 1) };      // at infinity
}

// Behind the quads: what the cube map of the eye's probe holds along each
// pixel's ray (the sky and the backdrop as its faces were finished, and under
// any gap between quads the surface that belongs there), or the grid probe's
// if there is no eye probe. With a smooth sky, where that texel shows none of
// the scene the sky is worked out for the pixel itself, as the tile pipeline
// draws it at the screen's resolution behind its art grid.
fragment float4 backdropFragment(Backdrop in [[stage_in]],
                                 constant TexelFrame &t [[buffer(1)]],
                                 constant Sky &sky [[buffer(2)]],
                                 constant uint4 *regions [[buffer(3)]],
                                 texture2d_array<float, access::read> colors [[texture(0)]]) {
    float2 point = float2(in.position.x - 0.5 * t.viewport.x, 0.5 * t.viewport.y - in.position.y) - t.shift;
    float3 ray = (t.viewToWorld * float4(point / t.focal, -1, 0)).xyz;
    float3 seen = faceOf(ray);
    uint probe = t.masks.w, face = uint(seen.z);
    float side = float(t.side);
    float4 color = float4(t.background.rgb, 0);
    uint2 at = uint2(clamp(seen.xy * side, 0.0, side - 1.0));
    uint layer = t.slots[probe] * 6 + face;
    if ((t.masks[probe] & (1u << face)) && all(at >= regions[layer].xy) && all(at < regions[layer].zw)) color = colors.read(at, layer);
    if ((t.flags & TEXEL_SMOOTH_SKY) && color.a == 0.0) color.rgb = skyColor(normalize(ray), sky);
    if (t.flags & TEXEL_SHOW_PROBES) color.rgb *= 0.45;
    return float4(color.rgb, 1);
}
