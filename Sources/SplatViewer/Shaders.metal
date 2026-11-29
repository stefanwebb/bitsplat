#include "ShaderCommon.h"

// The renderer is a set of compute kernels; nothing goes through the
// hardware rasteriser. A scene is a set of models, each a run of splats, and
// instances that place a model in the world. When the camera or an instance
// or a model is posed:
//
//   skinVertices    for models bound to a mesh: move the mesh's vertices with their bones
//   rebuildSplats   and rebuild each bound splat from its triangle
//   cullSplats      project every instance's splats to screen ellipses, keep the visible
//   gridChoose      pick a tile size whose lists fit in memory
//   splitSeed       give each visible splat an entry: the tiles it touches
//   sort*           depth-sort the entries, nearest first
//   split*          split the sorted entries into a list per screen tile
//
// and every frame:
//
//   rasterTiles     per pixel, blend its tile's splats front to back and
//                   stop once the pixel is opaque; optionally report the
//                   depth and normal of the surface the pixel shows

// A splat: an ellipsoid given by its centre, its axes (a rotation) and its
// extent along each (a standard deviation; zero for a flat splat's normal).
// 32 bytes. Must match `GPUSplat` in SplatCloud.swift.
struct Splat {
    packed_float3 position;
    uint color;              // rgba, 8 bits each, r lowest; rgb in display space, a = opacity
    packed_short4 rotation;  // quaternion x, y, z, w, each scaled by 32767
    packed_half4 scale;      // extent along each axis; w: the number of the splat's colour ramp
};

// The rotation matrix of a splat's quaternion: its columns are the axes.
static inline float3x3 unpackRotation(short4 packed) {
    float4 q = normalize(float4(packed));
    float3 twice = 2.0 * q.xyz;
    float xx = q.x * twice.x, yy = q.y * twice.y, zz = q.z * twice.z;
    float xy = q.x * twice.y, xz = q.x * twice.z, yz = q.y * twice.z;
    float wx = q.w * twice.x, wy = q.w * twice.y, wz = q.w * twice.z;
    return float3x3(float3(1.0 - yy - zz, xy + wz, xz - wy),
                    float3(xy - wz, 1.0 - xx - zz, yz + wx),
                    float3(xz + wy, yz - wx, 1.0 - xx - yy));
}

// The quaternion of a rotation matrix, packed as in Splat.
static inline short4 packRotation(float3x3 m) {
    float4 q;
    float trace = m[0][0] + m[1][1] + m[2][2];
    if (trace > 0.0) {
        float s = sqrt(trace + 1.0) * 2.0;
        q = float4((m[1][2] - m[2][1]) / s, (m[2][0] - m[0][2]) / s, (m[0][1] - m[1][0]) / s, 0.25 * s);
    } else if (m[0][0] > m[1][1] && m[0][0] > m[2][2]) {
        float s = sqrt(1.0 + m[0][0] - m[1][1] - m[2][2]) * 2.0;
        q = float4(0.25 * s, (m[1][0] + m[0][1]) / s, (m[2][0] + m[0][2]) / s, (m[1][2] - m[2][1]) / s);
    } else if (m[1][1] > m[2][2]) {
        float s = sqrt(1.0 + m[1][1] - m[0][0] - m[2][2]) * 2.0;
        q = float4((m[1][0] + m[0][1]) / s, 0.25 * s, (m[2][1] + m[1][2]) / s, (m[2][0] - m[0][2]) / s);
    } else {
        float s = sqrt(1.0 + m[2][2] - m[0][0] - m[1][1]) * 2.0;
        q = float4((m[2][0] + m[0][2]) / s, (m[2][1] + m[1][2]) / s, 0.25 * s, (m[0][1] - m[1][0]) / s);
    }
    return short4(round(normalize(q) * 32767.0));
}

// Must match `Uniforms` in Renderer.swift.
struct Uniforms {
    float2 viewport;      // target size in pixels
    float focal;          // focal length in pixels
    float near;
    float4 background;
    float4 light;         // xyz: direction towards the light in view space, w: ambient level
    float keyScale;       // maps the depth range onto 0 ... keyMax
    uint count;           // splats in the scene, over all instances
    uint minTileSize;     // smallest tile edge in pixels: at most 256 tiles across and down
    uint entryCapacity;   // most (tile, splat) entries the buffers can hold
    uint flags;           // FLAG_ bits: features that are switched on
    float filterVariance; // low-pass filter added to every footprint, in square pixels
    float maxCut;         // footprints are drawn out to r^2 = maxCut at most
    uint show;            // SHOW_: what the image shows
    float depthNear;      // the scene's depth range, for sort keys and the depth view
    float depthFar;
    uint instanceCount;
    uint keyMax;          // largest depth key: 2^16 - 1 or 2^24 - 1
    uint2 blocks;         // occlusion blocks across and down
    float2 previousViewport;  // the frame the occlusion buffer was filled from: its size,
    float previousFocal;      // its focal length,
    float reach;              // (how far any splat's surface can lie from its centre, in depth)
    float4x4 reproject;       // and the matrix from this frame's view space to its view space
    float2 shift;             // pixels by which every projected point is moved: see the art grid
    uint rampCount;           // colour ramps, and
    uint rampSteps;           // the shades in each, dark to light
    float2 previousShift;     // the shift in the frame the occlusion buffer was filled from
    uint topK;                // with TOP_K: how many surfaces each pixel blends
    float time;               // seconds, as the scene's animation counts them: for ripples
    float minSplatPixels;     // splats smaller than this on screen fade out
    uint shape;               // SHAPE_: with SQUARE_SPLATS, the outline every splat is drawn with
    uint motion;              // MOTION_: how every splat moves with time, or 0
    float motionSpeed;        // how fast, 1 is the natural pace
    float motionAmount;       // how far, as a share of its model's radius
    float detailStrength;     // with DETAIL_TILES: how much a tile's marks lighten or darken
    uint lampCount;           // lamps besides the sun
    float sun;                // the sun's strength: 1 by day, 0 at night
    float specular;           // physically based highlights: their strength, 0 for none,
    float roughness;          // how rough the surface is, 0 to 1,
    float metallic;           // how metallic, 0 to 1,
    float clearcoat;          // a glossy clear coat over it, 0 to 1,
    float anisotropy;         // and highlights stretched along each splat's longer axis, -1 to 1
    float rim;                // facing colour: how much of rimColor shows at grazing angles
    float stretch;            // the horizontal focal length over `focal`: below 1 when art pixels are wider than tall
    float ortho;              // orthographic projection: the depth every point is projected as if it lay at (the camera's distance), 0 for perspective
    float4 rimColor;
    float4x4 viewToLight;     // view space to the sun's shadow map: x, y in texels, z depth from the sun
    uint shadowSize;          // the shadow map's side in texels, 0 for no shadows
    float shadowBias;         // depth a surface may lie behind the map and still be lit
    float subsurface;         // light passing through thin parts from behind, 0 to 1
    float subsurfaceDepth;    // how deep it gets before fading to a third
    float4x4 viewToWorld;
    float4 probeOrigin;       // xyz: the corner of the bounce-light probe grid in world space; w: a cell's size
    uint probeSide;           // probes along each edge of the grid, 0 for no bounce light
    float bounce;             // how strongly bounce light adds to a surface
    float glassBelow;         // splats less opaque than this are glass, 0 for none
    float glassDepthScale;    // glass map: depth from the sun to 16-bit units
    float stableOrder;        // depth, in world units, within which a splat keeps last frame's sort depth; 0 for off
    uint lampShadows;         // how many of the lamps, counting from the first, have a shadow map
    uint lampShadowSize;      // a lamp's shadow map's side in texels
    float pad12;
    float4 sunColor;          // the colour of the sun's light: white by day, pale blue for a moon
};

#define PROBE_SIDE 4u         // must match Renderer.probeSide

// Second-order spherical harmonics: the nine basis functions at direction d.
static inline void shBasis(float3 d, thread float *y) {
    y[0] = 0.282095;
    y[1] = 0.488603 * d.y; y[2] = 0.488603 * d.z; y[3] = 0.488603 * d.x;
    y[4] = 1.092548 * d.x * d.y; y[5] = 1.092548 * d.y * d.z; y[6] = 0.315392 * (3.0 * d.z * d.z - 1.0);
    y[7] = 1.092548 * d.x * d.z; y[8] = 0.546274 * (d.x * d.x - d.y * d.y);
}

// Bounce light at a world-space point facing n: the probes' radiance,
// interpolated between the eight around the point, convolved with the
// cosine lobe (Ramamoorthi and Hanrahan's factors) and divided by pi, ready
// to multiply a surface's colour by.
static inline float3 bounceLight(float3 p, float3 n, constant Uniforms &u, const device float4 *probes) {
    float3 g = clamp((p - u.probeOrigin.xyz) / u.probeOrigin.w - 0.5, 0.0, float(u.probeSide - 1) - 1e-3);
    int3 base = int3(floor(g));
    float3 t = g - float3(base);
    float y[9];
    shBasis(n, y);
    const float band[9] = { 1.0, 0.666667, 0.666667, 0.666667, 0.25, 0.25, 0.25, 0.25, 0.25 };
    float3 sum = float3(0);
    for (uint corner = 0; corner < 8; corner++) {
        int3 o = int3(corner & 1, (corner >> 1) & 1, corner >> 2);
        int3 at = min(base + o, int3(u.probeSide - 1));
        float w = (o.x ? t.x : 1.0 - t.x) * (o.y ? t.y : 1.0 - t.y) * (o.z ? t.z : 1.0 - t.z);
        uint probe = (uint(at.z) * u.probeSide + uint(at.y)) * u.probeSide + uint(at.x);
        float3 e = float3(0);
        for (uint k = 0; k < 9; k++) e += band[k] * probes[probe * 9 + k].rgb * y[k];
        sum += w * e;
    }
    return max(sum, 0.0);
}

// How much of the sun reaches a view-space point, 0 to 1, from the shadow
// map, over a 3 x 3 neighbourhood of texels to soften the edge; and how far
// the sunlight has travelled through whatever lies in front of it.
static inline float sunVisibility(float3 v, constant Uniforms &u, const device uint *shadow, thread float &thickness) {
    float3 at = (u.viewToLight * float4(v, 1)).xyz;
    int2 texel = int2(floor(at.xy));
    float lit = 0.0, nearest = INFINITY;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            int2 t = clamp(texel + int2(x, y), int2(0), int2(u.shadowSize) - 1);
            float occluder = as_type<float>(shadow[uint(t.y) * u.shadowSize + uint(t.x)]);
            nearest = min(nearest, occluder);
            lit += at.z <= occluder + u.shadowBias ? 1.0 : 0.0;
        }
    }
    thickness = max(at.z - nearest, 0.0);
    return lit / 9.0;
}

// GGX microfacet highlights (Trowbridge-Reitz distribution, Smith-Schlick
// shadowing, Schlick Fresnel), for light of radiance `light` arriving from
// direction l, seen from v, on a surface facing n with tangent t (for
// anisotropy). Returns the reflected rgb.
static inline float3 microfacet(float3 n, float3 v, float3 l, float3 t, float3 f0, float roughness, float anisotropy, float3 light) {
    float ndl = dot(n, l), ndv = max(dot(n, v), 1e-3);
    if (ndl <= 0.0) return float3(0);
    float3 h = normalize(l + v);
    float ndh = max(dot(n, h), 0.0);
    float alpha = max(roughness * roughness, 2e-3);
    float ax = alpha * (1.0 + anisotropy), ay = alpha * (1.0 - anisotropy);
    float3 b = cross(n, t);
    float th = dot(t, h), bh = dot(b, h);
    float denominator = th * th / (ax * ax) + bh * bh / (ay * ay) + ndh * ndh;
    float d = 1.0 / (M_PI_F * ax * ay * denominator * denominator);
    float k = alpha * 0.5;
    float g = (ndl / (ndl * (1.0 - k) + k)) * (ndv / (ndv * (1.0 - k) + k));
    float3 f = f0 + (1.0 - f0) * pow(1.0 - saturate(dot(h, v)), 5.0);
    return f * d * g / (4.0 * ndv) * light;
}

// A lamp, in view space. Must match `GPULamp` in Lighting.swift.
struct Lamp {
    float4 position;     // w: LAMP_ kind
    float4 color;        // w: range, where its light has faded out
    float4 axis;         // the way a spot or area lamp faces; w: cosine of a spot's half-angle
    float4 across;       // an area's half-width, or a spot's side; w: COOKIE_
    float4 up;           // an area's half-height, or a spot's up; w: tangent of a spot's half-angle
};

#define LAMP_POINT 1u
#define LAMP_SPOT 2u
#define LAMP_AREA 3u

#define COOKIE_BARS 1u
#define COOKIE_LEAVES 2u
#define COOKIE_DOTS 3u
#define COOKIE_WINDOW 4u

// How much of a spot lamp's light a cookie lets through, at a point on the
// plane one unit in front of the lamp (the spot's edge is at radius 1).
static inline float cookieShade(float2 q, uint cookie) {
    switch (cookie) {
    case COOKIE_BARS: return step(0.3, fract(q.x * 3.0 + 0.5));
    case COOKIE_LEAVES: return smoothstep(0.42, 0.58, fbm(q * 3.0 + 7.0, 3));
    case COOKIE_DOTS: return step(length(fract(q * 3.0) - 0.5), 0.3);
    case COOKIE_WINDOW: {
        float2 pane = abs(fract(q * 1.5 + 0.5) - 0.5);
        return step(0.06, min(pane.x, pane.y)) * step(max(abs(q.x), abs(q.y)), 0.75);
    }
    default: return 1.0;
    }
}

// The light a lamp throws on a surface at view-space point v facing n, as
// an rgb amount (1 is a lamp at full strength straight on).
static inline float3 lampLight(const device Lamp &lamp, float3 v, float3 n, thread float3 &towards) {
    uint kind = uint(lamp.position.w);
    float3 from = lamp.position.xyz;
    if (kind == LAMP_AREA) {
        // An area lamp lights from the nearest point of its rectangle, which
        // softens its fall-off and widens its highlight like a real one's;
        // it only shines from its front.
        float3 off = v - from;
        float2 within = clamp(float2(dot(off, lamp.across.xyz) / max(dot(lamp.across.xyz, lamp.across.xyz), 1e-12),
                                     dot(off, lamp.up.xyz) / max(dot(lamp.up.xyz, lamp.up.xyz), 1e-12)), -1.0, 1.0);
        from += within.x * lamp.across.xyz + within.y * lamp.up.xyz;
        if (dot(v - from, lamp.axis.xyz) < 0.0) return float3(0);
    }
    float3 toLamp = from - v;
    float distance = length(toLamp);
    float3 l = toLamp / max(distance, 1e-6);
    towards = l;
    float fade = saturate(1.0 - (distance * distance) / (lamp.color.w * lamp.color.w));
    float amount = fade * fade * max(dot(n, l), 0.0);
    if (kind == LAMP_SPOT) {
        float along = dot(-l, lamp.axis.xyz);
        amount *= smoothstep(lamp.axis.w, mix(lamp.axis.w, 1.0, 0.25), along);
        if (uint(lamp.across.w) != 0 && along > 0.0) {
            float2 q = float2(dot(-l, normalize(lamp.across.xyz)), dot(-l, normalize(lamp.up.xyz))) / (along * lamp.up.w);
            amount *= cookieShade(q, uint(lamp.across.w));
        }
    }
    return lamp.color.rgb * amount;
}

// MARK: Lamp shadows
//
// A lamp shines every way, so its shadow map covers the whole sphere of
// directions round it, unfolded onto a square (an octahedral map): each texel
// keeps how far off the nearest splat in its direction is. The map is then
// blurred into the mean distance and the mean squared distance over a few
// texels, and a splat reads its shadow from those two moments with one
// look-up: by Chebyshev's inequality, at most variance / (variance + d^2) of
// the texels it averaged over can be as far as the splat when it lies d
// beyond their mean (a variance shadow map), which gives a soft edge without
// several look-ups per lamp.

// A direction's place on the unfolded octahedron, 0 to 1 each way. Straight
// down is the middle of the square and straight up its corners, where the
// folds meet: lamps light floors and walls more than ceilings.
static inline float2 octahedral(float3 d) {
    float3 n = float3(d.x, d.z, -d.y);
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    float2 folded = (1.0 - abs(n.yx)) * float2(n.x >= 0.0 ? 1.0 : -1.0, n.y >= 0.0 ? 1.0 : -1.0);
    return (n.z >= 0.0 ? n.xy : folded) * 0.5 + 0.5;
}

// And back: the direction a place on the square stands for.
static inline float3 octahedralDirection(float2 at) {
    float2 o = at * 2.0 - 1.0;
    float3 n = float3(o, 1.0 - abs(o.x) - abs(o.y));
    float fold = max(-n.z, 0.0);
    n.x += n.x >= 0.0 ? -fold : fold;
    n.y += n.y >= 0.0 ? -fold : fold;
    n = normalize(n);
    return float3(n.x, -n.z, n.y);
}

// How much of lamp `index`'s light reaches a point `off` from it (in world
// space), 0 to 1.
static inline float lampVisibility(uint index, float3 off, uint size, const device float2 *moments) {
    float distance = length(off);
    if (distance < 1e-5) return 1.0;
    uint2 texel = min(uint2(octahedral(off / distance) * float(size)), uint2(size - 1));
    float2 m = moments[(index * size + texel.y) * size + texel.x];
    // A surface is as far as its own stamp, give or take the texel's width
    // across it: that much nearer does not count as shadow.
    float beyond = distance * 0.98 - m.x;
    if (beyond <= 0.0) return 1.0;
    float variance = max(m.y - m.x * m.x, 2e-4 * distance * distance);
    float lit = variance / (variance + beyond * beyond);
    // The bound is loose where two occluders overlap, which lets light
    // leak through; cutting off its low end takes most of that away.
    return saturate((lit - 0.25) / 0.75);
}

// Detail tiles: 4 x 4 marks laid on a splat along its own axes, so that a
// surface made of splats a few pixels across gets texture of its own: brick
// courses, dots, stripes, checks, speckle, grain, scales, hatching. Each
// mark lightens (+1) or darkens (-1) the splat's colour, or leaves it (0).
#define DETAIL_TILE_COUNT 8u
constant char detailTiles[DETAIL_TILE_COUNT][16] = {
    { -1, -1, -1, -1,   0, -1,  0,  0,  -1, -1, -1, -1,   0,  0,  0, -1 },   // bricks
    {  0,  0,  0,  0,   0,  1,  0,  0,   0,  0,  0,  0,   0,  0,  0,  1 },   // dots
    {  1,  0, -1,  0,   1,  0, -1,  0,   1,  0, -1,  0,   1,  0, -1,  0 },   // stripes
    {  1,  0,  1,  0,   0, -1,  0, -1,   1,  0,  1,  0,   0, -1,  0, -1 },   // checks
    {  0, -1,  0,  0,   0,  0,  0,  1,   1,  0,  0,  0,   0,  0, -1,  0 },   // speckle
    { -1,  0,  0,  0,  -1,  0,  1,  0,   0,  0,  1,  0,   0,  0,  0,  0 },   // grain
    {  0, -1, -1,  0,  -1,  1,  1, -1,   0, -1, -1,  0,  -1,  1,  1, -1 },   // scales
    { -1,  0,  0,  0,   0, -1,  0,  0,   0,  0, -1,  0,   0,  0,  0, -1 },   // hatching
};

#define MOTION_TWINKLE 1u
#define MOTION_SHIMMER 2u
#define MOTION_GLOW 3u
#define MOTION_BOB 4u
#define MOTION_FALL 5u
#define MOTION_RISE 6u
#define MOTION_ORBIT 7u
#define MOTION_SWELL 8u
#define MOTION_WRITHE 9u
#define MOTION_WIND 10u
#define MOTION_FLUTTER 11u
#define MOTION_FLAP 12u


#define SHAPE_SQUARE 1u
#define SHAPE_DIAMOND 2u
#define SHAPE_HEXAGON 3u
#define SHAPE_TRIANGLE 4u
#define SHAPE_STAR 5u
#define SHAPE_CROSS 6u

// A shape's r^2 at a point (x along the splat's longer axis, y along the
// other, both scaled so that the ellipse would be the unit circle): the
// square of its gauge, the factor the shape must be scaled by to pass
// through the point. 1 is on the outline. Every shape reaches at most
// sqrt(2) from the centre, which the footprint's cut-off allows for.
static inline float shapeR2(float2 p, uint shape) {
    float2 a = abs(p);
    float g;
    switch (shape) {
    case SHAPE_SQUARE: g = max(a.x, a.y); break;
    case SHAPE_DIAMOND: g = a.x + a.y; break;
    case SHAPE_HEXAGON: g = max(a.y, dot(a, float2(0.8660254, 0.5))) / 0.8660254; break;   // corners along x
    case SHAPE_TRIANGLE: {
        // Pointing along the longer axis, corners at radius 1.
        float3 n = float3(dot(p, float2(1, 0)), dot(p, float2(-0.5, 0.8660254)), dot(p, float2(-0.5, -0.8660254)));
        g = max(n.x, max(n.y, n.z)) / 0.5;
        break;
    }
    case SHAPE_STAR: {
        // Five points: the radius swings between 0.45 and 1 around the centre.
        float angle = atan2(p.y, p.x);
        float swing = pow(0.5 + 0.5 * cos(5.0 * angle), 2.0);
        g = length(p) / mix(0.45, 1.0, swing);
        break;
    }
    case SHAPE_CROSS: g = min(max(a.x, a.y / 0.34), max(a.x / 0.34, a.y)); break;
    default: g = length(p); break;
    }
    return g * g;
}

// One placement of a model. Must match `GPUInstance` in Scene.swift.
struct Instance {
    float4x4 modelView;   // model -> view (the camera looks down -z, y up)
    float4 normal0;       // columns of the matrix taking model-space normals to view space
    float4 normal1;
    float4 normal2;
    float4 eye;           // the camera's position in model space
    uint first;           // number of the instance's first splat among all instances' splats
    uint splat;           // index of the model's first splat in the splat buffer
    uint count;
    uint flags;           // INSTANCE_ bits
    uint index;           // its place among the scene's instances, culled or not: the same from frame to frame
    uint pad0, pad1, pad2;
    float4 bounds;        // its model's bounding sphere in model space: centre and radius
};

#define INSTANCE_CULL_BACK 1u  // its splats' normals point outwards, and those facing away are to be dropped
#define INSTANCE_MOVED 2u      // it has moved since the occlusion buffer was filled
#define INSTANCE_SURFACE 4u    // its splats tile a surface, which is to stay opaque however small they get
#define BACK_FACING 0.2        // a splat is dropped when its normal is at least this much along the view ray

// Must match `RenderOptions.flags` in RenderOptions.swift.
#define FLAG_COMPENSATE 1u     // scale opacity so the low-pass filter conserves a splat's light
#define FLAG_TILE_TEST 2u      // list a splat only in tiles its ellipse reaches, not its whole bounding box
#define FLAG_OPACITY_CUT 4u    // end a faint splat's footprint where it stops being visible
#define FLAG_LIT 8u            // shade each splat by its normal
#define FLAG_GBUFFER 16u       // write depth and normal textures as well as the image
#define FLAG_OCCLUSION 32u     // drop splats that the previous frame shows to be hidden
#define FLAG_HARD 64u          // splats are flat discs with a crisp rim, not soft blobs
#define FLAG_OWNER 128u        // one splat owns each pixel; there is no blending
#define FLAG_SQUARE 256u       // splats are rectangles along their own axes, not ellipses
#define FLAG_RAMPS 512u        // a splat's colour is a shade of its ramp, not its own
#define FLAG_SHEEN 1024u       // surfaces with a sheen mirror the backdrop and glint
#define FLAG_IDS 2048u         // write which splat each pixel shows
#define FLAG_SNAP_SPLATS 4096u // put every splat's centre on a pixel centre
#define FLAG_RADIAL_SORT 8192u // sort by distance from the camera, not depth along its axis
#define FLAG_RAY_SPACE 16384u  // evaluate each splat as a 3D Gaussian along the pixel's ray
#define FLAG_SH 32768u         // add each splat's higher spherical-harmonic bands to its colour
#define FLAG_SKY 65536u        // the procedural sky is what surfaces mirror, and its clouds shade them
#define FLAG_COVERAGE 131072u  // write how much of each pixel is covered in the image's alpha
#define FLAG_KERNEL_LINEAR 262144u      // soft splats fall off as max(0, 1 - r^2 / 2) instead of exp(-r^2)
#define FLAG_KERNEL_QUADRATIC 524288u   // or as max(0, 1 - r^2 / 3)^2

// A splat's spherical-harmonic coefficients of degrees 1 to 3, rgb each.
// Must match SplatCloud.shStride (48 halves).
struct Harmonics {
    packed_half3 c[15];
    half pad[3];
};

// The colour the higher bands add, seen along direction d (unit, from the
// camera towards the splat, in the model's space). The constants and the
// order of the basis are those of 3D Gaussian Splatting.
static inline float3 harmonicColor(const device Harmonics &h, float3 d) {
    float x = d.x, y = d.y, z = d.z, xx = x * x, yy = y * y, zz = z * z;
    float3 c[15];
    for (uint i = 0; i < 15; i++) c[i] = float3(half3(h.c[i]));
    float3 sum = 0.4886025119 * (-y * c[0] + z * c[1] - x * c[2]);
    sum += 1.0925484306 * x * y * c[3] - 1.0925484306 * y * z * c[4] + 0.3153915653 * (2.0 * zz - xx - yy) * c[5]
         - 1.0925484306 * x * z * c[6] + 0.5462742153 * (xx - yy) * c[7];
    sum += -0.5900435899 * y * (3.0 * xx - yy) * c[8] + 2.8906114426 * x * y * z * c[9]
         - 0.4570457995 * y * (4.0 * zz - xx - yy) * c[10] + 0.3731763326 * z * (2.0 * zz - 3.0 * xx - 3.0 * yy) * c[11]
         - 0.4570457995 * x * (4.0 * zz - xx - yy) * c[12] + 1.4453057213 * z * (xx - yy) * c[13]
         - 0.5900435899 * x * (xx - 3.0 * yy) * c[14];
    return sum;
}

// A visible splat as a 3D Gaussian in view space, for evaluating it along
// each pixel's own ray: its centre and the six entries of the inverse of
// its covariance. Must match the 48-byte records Renderer.swift allocates.
struct RayGaussian {
    float4 centre;      // xyz; w: the inverse covariance's xx
    float4 inverse;     // xy, xz, yy, yz
    float4 last;        // x: zz
};

#define OCCLUSION_BLOCK 16u    // pixels along a block's edge; must match Renderer.occlusionBlock

#define SHOW_COLOR 0u
#define SHOW_DEPTH 1u
#define SHOW_NORMALS 2u
#define SHOW_SORT_ERROR 3u
#define SHOW_WALK 4u         // the depth texture receives how many list entries the pixel walked

// The rasteriser is compiled once per combination of these, so that a
// feature that is off costs nothing.
constant bool USE_WINDOW [[function_constant(0)]];    // each pixel holds back four splats to put them in exact depth order
constant bool TRACK_DEPTH [[function_constant(1)]];   // work out each blended splat's depth at the pixel
constant bool WRITE_OCCLUSION [[function_constant(2)]];   // record how deep each block of pixels is opaque
constant bool GLASS [[function_constant(11)]];            // glass splats are gathered apart, to refract what lies behind
constant bool HARD_EDGES [[function_constant(3)]];    // draw splats as flat discs with a crisp rim
constant bool OWNER_TAKES_ALL [[function_constant(4)]];   // the nearest splat that is at least half there owns the pixel
constant bool SQUARE_SPLATS [[function_constant(5)]];     // splats are rectangles along their own axes, not ellipses
constant bool TOP_K [[function_constant(7)]];             // each pixel blends only its few nearest surfaces, in exact order
constant bool DEPTH_TEST [[function_constant(6)]];        // a pixel's owner is the splat whose surface is nearest along the pixel's own ray
constant bool DETAIL_TILES [[function_constant(10)]];     // lay a 4 x 4 tile of marks on each splat
constant bool RAY_SPACE [[function_constant(9)]];         // evaluate each splat as a 3D Gaussian along the pixel's ray
constant bool COVERAGE_EDGES [[function_constant(8)]];    // with hard edges: a splat's alpha follows how much of its Gaussian covers the pixel, in a short ramp

// A hard-edged splat is fully there out to r^2 = HARD_EDGE, where a Gaussian
// would have faded to a sixth, and gone within a narrow band either side.
#define TOP_K_ALPHA 0.1       // a surface counts towards a pixel's k from this alpha up
#define HARD_EDGE 1.8
#define HARD_BAND 0.25

// The piece of surface a visible splat stands for: a plane through its
// centre. Along a pixel's ray, 1 / depth is linear in the pixel position, so
// three numbers give the exact depth anywhere on the footprint.
// Must match `SplatSurface` in Renderer.swift.
struct Surface {
    packed_float3 plane;   // 1 / depth = plane.x * x + plane.y * y + plane.z, at a point (x, y) as in Projected.centre
    uint normal;           // view-space normal facing the camera, 10 bits per axis
    uint splat;            // the splat's index in the splat buffer, and
    uint instance;         // the index of its instance: which bit of the scene it is, frame after frame
    uint detail;           // with detail tiles: which tile is laid on it
};

// A visible splat's footprint on screen, computed once per camera move.
// Must match `ProjectedSplat` in Renderer.swift.
struct Projected {
    float2 centre;     // pixels relative to the viewport centre, y up
    packed_float3 conic;   // xx, xy, yy of the form giving r^2 = d^T Q d
    float cut;             // the footprint ends where r^2 exceeds this
    half4 color;       // rgb (display space), a = opacity
};

// A soft splat's alpha at r^2, as a share of its opacity. The Gaussian
// exp(-r^2) never reaches zero, so its footprint is cut where it is still
// visible and every pixel costs an exponential. The polynomial kernels reach
// exactly zero at r^2 = 2 (linear) or 3 (quadratic), which is where they are
// cut: no step at the rim, no exponential, and a footprint about half or
// three quarters of the Gaussian's at the default cut-off of 4. Each holds
// as much as the Gaussian in total (the integral of (1 - r^2/c)^b over the
// plane is pi c / (b + 1), and of exp(-r^2) pi), so a surface keeps its
// weight; they peak at 1, so an opaque splat still closes a pixel.
static inline float kernelFalloff(float r2, uint flags) {
    if (flags & FLAG_KERNEL_LINEAR) return max(1.0 - 0.5 * r2, 0.0);
    if (flags & FLAG_KERNEL_QUADRATIC) { float t = max(1.0 - r2 / 3.0, 0.0); return t * t; }
    return exp(-r2);
}

// Where a soft splat of this opacity stops being visible (alpha 1/255), and
// where its kernel ends at the latest.
static inline float kernelCut(float opacity, uint flags, bool opacityAware) {
    float a = max(255.0 * opacity, 1e-6);
    if (flags & FLAG_KERNEL_LINEAR) return opacityAware ? 2.0 * (1.0 - 1.0 / a) : 2.0;
    if (flags & FLAG_KERNEL_QUADRATIC) return opacityAware ? 3.0 * (1.0 - rsqrt(a)) : 3.0;
    return opacityAware ? log(a) : INFINITY;
}

#define SORT_GROUP 256u    // threads per group; equals SORT_RADIX so thread t owns digit t
#define SORT_RADIX 256u
#define SORT_SUPER 256u    // groups per first-level scan
#define SORT_WORDS (SORT_GROUP / 32u)
#define CHUNK_WIDTH 32u    // threads per thread group when each thread takes a whole group
#define SPLIT_FAN 16u      // children a region is split into: 4 x 4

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
    uint wanted;           // the count before clamping to capacity
    uint groupDispatch[4]; // indirect dispatch arguments: one thread group per group
    uint superDispatch[4]; // indirect dispatch arguments: one thread group per run
    uint chunkDispatch[4]; // indirect dispatch arguments: one thread per group, CHUNK_WIDTH to a thread group
    uint splitDispatch[4]; // the same, in SPLIT_FAN rows
};

static inline void prepareCounts(device CountState &state) {
    uint groups = (state.count + SORT_GROUP - 1) / SORT_GROUP;
    uint supers = (groups + SORT_SUPER - 1) / SORT_SUPER;
    state.groupCount = groups;
    state.superCount = supers;
    state.groupDispatch[0] = groups; state.groupDispatch[1] = 1; state.groupDispatch[2] = 1;
    state.superDispatch[0] = supers; state.superDispatch[1] = 1; state.superDispatch[2] = 1;
    state.chunkDispatch[0] = (groups + CHUNK_WIDTH - 1) / CHUNK_WIDTH;
    state.chunkDispatch[1] = 1; state.chunkDispatch[2] = 1;
    state.splitDispatch[0] = state.chunkDispatch[0];
    state.splitDispatch[1] = SPLIT_FAN; state.splitDispatch[2] = 1;
}

kernel void countReset(uint id [[thread_position_in_grid]],
                       device CountState &state [[buffer(0)]]) {
    if (id == 0) state.count = 0;
}

kernel void countPrepare(uint id [[thread_position_in_grid]],
                         device CountState &state [[buffer(0)]]) {
    if (id == 0) prepareCounts(state);
}

// MARK: Mesh-bound splats
//
// A model can be made of splats bound to a skinned triangle mesh instead of
// fixed splats (after GaMeS). Posing it takes two passes: move the vertices,
// then rebuild every splat from its triangle. The rebuilt splats land in the
// ordinary splat buffer, so the rest of the renderer does not know the
// difference.

// Must match `SkinVertex` in MeshSplats.swift.
struct SkinVertex {
    float4 position;
    float4 normal;       // of the surface at the vertex, averaged over the triangles that meet there
    uint4 bones;
    float4 weights;
};

// Must match `BoundSplat` in MeshSplats.swift.
struct BoundSplat {
    uint face;
    float u, v;            // position in the triangle: v1 + u (v2 - v1) + v (v3 - v1)
    float cuu, cuv, cvv;   // covariance in (u, v) coordinates
    uint color;            // rgba, 8 bits each, r lowest
    uint ramp;             // low 24 bits: the number of its colour ramp; then 4 bits of sheen and 4 of glow
};

// Per vertex: the weighted sum of where each of its bones would carry it.
kernel void skinVertices(uint id [[thread_position_in_grid]],
                         const device SkinVertex *vertices [[buffer(0)]],
                         const device float4x4 *bones [[buffer(1)]],
                         device float4 *skinned [[buffer(2)]],
                         constant uint &count [[buffer(3)]],
                         device float4 *skinnedNormals [[buffer(4)]]) {
    if (id >= count) return;
    SkinVertex source = vertices[id];
    float4 p = float4(0), n = float4(0);
    for (uint i = 0; i < 4; i++) {
        if (source.weights[i] > 0.0) {
            p += source.weights[i] * (bones[source.bones[i]] * source.position);
            n += source.weights[i] * (bones[source.bones[i]] * float4(source.normal.xyz, 0));
        }
    }
    skinned[id] = p;
    skinnedNormals[id] = float4(normalize(n.xyz), 0);
}

// Per bound splat: its centre, covariance and normal from its triangle as it
// is now. With the triangle's edges as the columns of J, the covariance is
// J C J^T, which is exact however the triangle has been moved or stretched.
kernel void rebuildSplats(uint id [[thread_position_in_grid]],
                          const device BoundSplat *bound [[buffer(0)]],
                          const device uint4 *triangles [[buffer(1)]],
                          const device float4 *skinned [[buffer(2)]],
                          device Splat *splats [[buffer(3)]],
                          constant uint &count [[buffer(4)]],
                          const device float4 *skinnedNormals [[buffer(5)]],
                          constant uint &smooth [[buffer(6)]]) {
    if (id >= count) return;
    BoundSplat b = bound[id];
    uint4 triangle = triangles[b.face];
    float3 origin = skinned[triangle.x].xyz;
    float3 e1 = skinned[triangle.y].xyz - origin, e2 = skinned[triangle.z].xyz - origin;
    float3 normal = normalize(cross(e1, e2));
    // In an orthonormal frame of the triangle's plane, with t1 along the
    // first edge, the edges are the columns of M = [[e1.x, e2.x], [0, e2.y]]
    // and the covariance is the 2 x 2 matrix M C M^T.
    float3 t1 = normalize(e1), t2 = cross(normal, t1);
    float2 m1 = float2(length(e1), 0), m2 = float2(dot(e2, t1), dot(e2, t2));
    float2 ca = b.cuu * m1 + b.cuv * m2, cb = b.cuv * m1 + b.cvv * m2;
    float p = ca.x * m1.x + cb.x * m2.x, q = ca.x * m1.y + cb.x * m2.y, r = ca.y * m1.y + cb.y * m2.y;
    // A splat is stored as axes and extents, so take that matrix apart.
    float mid = 0.5 * (p + r), spread = length(float2(0.5 * (p - r), q));
    float2 lambda = float2(mid + spread, max(mid - spread, 0.0));
    float2 e = float2(q, lambda.x - p);
    float2 axis = dot(e, e) > 1e-30 ? normalize(e) : (p >= r ? float2(1, 0) : float2(0, 1));
    float3 a1 = axis.x * t1 + axis.y * t2, a2 = cross(normal, a1);
    // A triangle is flat, so lit by its own normal every splat on it gets
    // the same shade and the mesh shows as facets: bands of shading can only
    // change along triangle edges, which makes their borders zigzag. With
    // smooth normals each splat instead faces the way the surface does at
    // its own spot, blended from the triangle's three corners, and is tilted
    // to match.
    if (smooth != 0) {
        float3 blended = (1.0 - b.u - b.v) * skinnedNormals[triangle.x].xyz
                       + b.u * skinnedNormals[triangle.y].xyz + b.v * skinnedNormals[triangle.z].xyz;
        float size = length(blended);
        if (size > 1e-6 && dot(blended, normal) > 0.2 * size) {
            normal = blended / size;
            a1 = normalize(a1 - normal * dot(a1, normal));
            a2 = cross(normal, a1);
        }
    }
    Splat s;
    s.position = origin + b.u * e1 + b.v * e2;
    s.color = b.color;
    s.rotation = packRotation(float3x3(a1, a2, normal));     // the third axis, of no extent, is the normal
    // The glow and sheen ride in the fraction of the ramp number.
    s.scale = half4(float4(min(sqrt(lambda), 65000.0), 0, float(b.ramp & 0xFFFFFFu) + float(b.ramp >> 24) * (0.9 / 255.0)));
    splats[id] = s;
}

// Procedural motion: moves a splat (its centre, and for turning motions its
// axes) or changes how much it shows, by the scene's clock. Each splat has
// its own phase, from its index, so a field of them does not move in step;
// motions that should hold a form together (bob, swell, wind, flap) take
// their phase from where the splat is instead.
static inline void applyMotion(thread float3 &p, thread float3x3 &R, thread float &fade, thread float &glow,
                               uint index, const device Instance &instance, constant Uniforms &u) {
    const float tau = 2.0 * M_PI_F;
    float phase = hash01(index * 2654435761u + 7u);
    float t = u.time * u.motionSpeed;
    float3 c = instance.bounds.xyz;
    float r = max(instance.bounds.w, 1e-6);
    float a = u.motionAmount * r;
    float height = saturate((p.y - (c.y - r)) / (2.0 * r));      // 0 at the model's foot, 1 at its top
    switch (u.motion) {
    case MOTION_TWINKLE: fade = 0.55 + 0.45 * sin(tau * (1.3 * t + phase)); break;
    case MOTION_SHIMMER: glow = 1.0 + 0.3 * sin(tau * (2.5 * t + phase)); break;
    case MOTION_GLOW: glow = 1.0 + 0.35 * (0.5 + 0.5 * sin(tau * 0.5 * t)); break;
    case MOTION_BOB: p.y += a * sin(tau * 0.6 * t + (p.x - c.x) / r * 0.6); break;
    case MOTION_FALL:
    case MOTION_RISE: {
        // Round and round through the model's height, each at its own
        // speed, drifting a little from side to side: snow, sparks, bubbles.
        float speed = 0.12 * (0.6 + 0.8 * phase) * (u.motion == MOTION_FALL ? -1.0 : 1.0);
        float along = fract((p.y - (c.y - r)) / (2.0 * r) + speed * t + phase);
        p.y = c.y - r + along * 2.0 * r;
        p.x += 0.5 * a * sin(tau * (0.4 * t + phase));
        break;
    }
    case MOTION_ORBIT: {
        // Round the model's upright axis, the outer ones no faster than the inner.
        float angle = 0.4 * t * (0.7 + 0.6 * phase) * tau * 0.25;
        float2 d = p.xz - c.xz;
        float cs = cos(angle), sn = sin(angle);
        p.xz = c.xz + float2(cs * d.x + sn * d.y, -sn * d.x + cs * d.y);
        float3x3 turn = float3x3(float3(cs, 0, -sn), float3(0, 1, 0), float3(sn, 0, cs));
        R = turn * R;
        break;
    }
    case MOTION_SWELL: {
        float3 out = p - c;
        float reach = length(out);
        p += (reach > 1e-6 ? out / reach : float3(0)) * a * sin(tau * 0.5 * t - reach / r * 3.0);
        break;
    }
    case MOTION_WRITHE:
        p.x += a * sin(tau * 0.7 * t + (p.y - c.y) / r * 4.0);
        p.z += a * cos(tau * 0.5 * t + (p.y - c.y) / r * 3.0);
        break;
    case MOTION_WIND: {
        // Bending more the higher up, in gusts that cross the model, with a
        // little quiver of each splat's own on top.
        float gust = 0.6 + 0.4 * sin(tau * 0.25 * t + (p.x - c.x) / r * 1.5);
        float bend = a * height * height * gust;
        p.x += bend * (1.0 + 0.15 * sin(tau * (1.7 * t + phase)));
        p.y -= 0.3 * bend * height;
        break;
    }
    case MOTION_FLUTTER: {
        float3 direction = normalize(float3(hash01(index * 3u + 1u), hash01(index * 3u + 2u), hash01(index * 3u + 3u)) - 0.5 + 1e-4);
        p += direction * 0.4 * a * sin(tau * (5.0 * t + phase));
        break;
    }
    case MOTION_FLAP: p.y += a * abs(p.x - c.x) / r * 4.0 * sin(tau * 1.2 * t); break;
    default: break;
    }
}

// MARK: Projection and culling

// The depth a surface's plane has at a point of the screen. In perspective
// the plane holds inverse depth, which is what is linear across the screen
// there; in an orthographic view, depth itself.
static inline float planeDepth(float3 plane, float3 at, constant Uniforms &u) {
    float value = dot(plane, at);
    return u.ortho > 0.0 ? max(value, 1e-6) : 1.0 / max(value, 1e-12);
}

// Projects a splat to its screen ellipse and that ellipse's bounding box in
// pixels (y down, clamped to the viewport: x0, y0, x1, y1). Returns false if
// the splat cannot contribute to the image.
static inline bool projectSplat(const Splat s, const device Instance &instance, constant Uniforms &u,
                                const device uint *occlusion, const device float4 *ramps,
                                thread Projected &out, thread ushort4 &box, thread Surface &surface,
                                thread float &viewDepth, thread RayGaussian &ray,
                                const device Harmonics *harmonics, uint splatIndex, const device Lamp *lamps,
                                const device uint *shadow, const device float4 *probes, constant Sky &sky,
                                const device uint *glassMap, const device float2 *lampMoments) {
    float3 position = float3(s.position);
    float3x3 R = unpackRotation(s.rotation);
    float motionFade = 1.0, motionGlow = 1.0;
    if (u.motion != 0) applyMotion(position, R, motionFade, motionGlow, splatIndex, instance, u);
    float3 v = (instance.modelView * float4(position, 1)).xyz;
    float depth = -v.z;
    if (depth < u.near) return false;
    // The splat's axes (the columns of R) and its extent along each. Its
    // normal is the axis of least extent.
    float3 extent = float3(half4(s.scale).xyz);
    float3 thinnest = extent.x <= extent.y ? (extent.x <= extent.z ? R[0] : R[2])
                                           : (extent.y <= extent.z ? R[1] : R[2]);
    float3x3 N = float3x3(instance.normal0.xyz, instance.normal1.xyz, instance.normal2.xyz);
    float3 normal = normalize(N * thinnest);
    // On a closed surface whose normals point outwards, a splat facing away
    // from the camera is hidden behind the near side. Splats only just
    // facing away are kept: they are what the silhouette is made of.
    // Orthographic: every ray runs straight down the view axis, and a point
    // lands where it would in perspective if it lay at the camera's distance.
    bool ortho = u.ortho > 0.0;
    float w = ortho ? u.ortho : depth;
    float3 toward = ortho ? float3(0, 0, -1) : v;      // along the ray to the splat
    if ((instance.flags & INSTANCE_CULL_BACK) && dot(normal, toward) > BACK_FACING * length(toward)) return false;
    // (The shift slides the whole image by part of a pixel, to keep a fixed
    // point of the scene on the art grid; everything below works from the
    // shifted position.)
    float2 focal = float2(u.focal * u.stretch, u.focal);
    float2 centre = focal * v.xy / w + u.shift;
    if (u.flags & FLAG_SNAP_SPLATS) {
        // On the pixel centre it falls in: small splats then cover whole
        // pixels in fixed patterns, and do not crawl by fractions of one.
        float2 at = float2(centre.x + 0.5 * u.viewport.x, 0.5 * u.viewport.y - centre.y);
        at = floor(at) + 0.5;
        centre = float2(at.x - 0.5 * u.viewport.x, 0.5 * u.viewport.y - at.y);
    }

    // Project the 3D covariance to a 2D screen-space covariance (EWA):
    // cov2D = J W Sigma W^T J^T, with J the Jacobian of the perspective
    // projection at the splat centre and W the linear part of model -> view
    // (the instance's rotation and scale, then the camera's rotation).
    // Sigma = R S^2 R^T, so t^T Sigma t' is the dot product of S R^T t and
    // S R^T t', and Sigma itself is never formed.
    float3x3 W = float3x3(instance.modelView[0].xyz, instance.modelView[1].xyz, instance.modelView[2].xyz);
    // The sort key: depth along the view axis, or with a radial sort the
    // distance from the camera, which does not change as the camera turns
    // in place, so splats do not swap order then.
    viewDepth = (u.flags & FLAG_RADIAL_SORT) ? length(v) : depth;
    float f = u.focal / w;
    float3 t0 = u.stretch * float3(f, 0, ortho ? 0.0 : f * v.x / depth) * W;   // rows of J * W
    float3 t1 = float3(0, f, ortho ? 0.0 : f * v.y / depth) * W;
    float3 s0 = extent * (t0 * R), s1 = extent * (t1 * R);
    float a = dot(s0, s0);
    float b = dot(s0, s1);
    float c = dot(s1, s1);

    // Low-pass filter: widen the footprint by a small screen-space Gaussian,
    // so that splats narrower than a pixel are still sampled. Widening alone
    // adds light, which makes distant models brighter and fatter; scaling
    // the opacity by the ratio of the areas keeps the total the same.
    float sharp = max(a * c - b * b, 0.0);
    // Its size on screen before filtering: the longer axis, in pixels.
    float sharpMajor = sqrt(2.0 * (0.5 * (a + c) + length(float2(0.5 * (a - c), b))));
    a += u.filterVariance;
    c += u.filterVariance;
    float4 authored = unpack_unorm4x8_to_float(s.color);
    float opacity = authored.a * motionFade;
    // Glass: a splat less opaque than the threshold is marked by a negative
    // opacity; the rasteriser gathers its tint and thickness apart.
    bool glass = authored.a < u.glassBelow;
    // Detail that shrinks below a few pixels fades out, and is dropped once
    // it is half that, rather than sparkling as it comes and goes.
    if (u.minSplatPixels > 0.0) {
        opacity *= saturate(2.0 * sharpMajor / u.minSplatPixels - 1.0);
        if (opacity <= 0.0) return false;
    }
    // A hard-edged or pixel-owning disc is meant to cover what it covers, so it keeps its opacity.
    // So do the splats of a mesh's surface: they overlap just enough to be
    // opaque together, and dimmed where they are thinner than a pixel (a long
    // thin triangle, a face seen edge-on) the surface would turn translucent.
    if ((u.flags & FLAG_COMPENSATE) && !(u.flags & (FLAG_HARD | FLAG_OWNER)) && !(instance.flags & INSTANCE_SURFACE)) opacity *= clamp(sqrt(sharp / (a * c - b * b)), 0.005, 1.0);

    // Eigen-decompose to get the ellipse axes; each is sqrt(2) sigma long,
    // so a pixel offset d has r^2 = (d.axis1 / major)^2 + (d.axis2 / minor)^2
    // and the Gaussian is exp(-r^2).
    float mid = 0.5 * (a + c);
    float radius = length(float2(0.5 * (a - c), b));
    float lambda1 = mid + radius;
    float lambda2 = max(mid - radius, 0.01);
    float2 e = float2(b, lambda1 - a);
    float2 axis1 = dot(e, e) > 1e-12 ? normalize(e)
                                     : (a >= c ? float2(1, 0) : float2(0, 1));
    float2 axis2 = float2(-axis1.y, axis1.x);
    float major = min(sqrt(2.0 * lambda1), 2048.0);
    float minor = min(sqrt(2.0 * lambda2), 2048.0);

    // The footprint is drawn out to r^2 = cut. A faint splat falls below
    // 1/255, the least an 8-bit image can show, sooner than that: where
    // opacity * exp(-r^2) = 1/255. Drop the splat if it is invisible
    // everywhere, or if the bounding box of its ellipse misses the viewport.
    float cut = u.maxCut;
    if (u.flags & (FLAG_HARD | FLAG_OWNER)) cut = min(cut, HARD_EDGE + HARD_BAND);
    else cut = min(cut, kernelCut(opacity, u.flags, u.flags & FLAG_OPACITY_CUT));
    if (cut <= 0.0) return false;
    // A rectangle is as wide as the ellipse along each axis, so its corners
    // lie on the ellipse of twice the r^2. The footprint kept here stays an
    // ellipse, the larger one, and the rasteriser draws the rectangle inside it.
    if (u.flags & FLAG_SQUARE) cut *= 2.0;
    float2 m1 = major * axis1, m2 = minor * axis2;
    float2 reach = sqrt(cut * (m1 * m1 + m2 * m2));
    if (any(abs(centre) - reach > u.viewport * 0.5)) return false;

    // Occlusion: was this splat hidden in the previous frame? The rasteriser
    // left, for every block of pixels, the depth by which all of them had
    // become opaque (see rasterTiles). The splat is dropped if, placed where
    // it was in that frame, every block it touches and a margin of blocks
    // around them was opaque nearer than the splat. The margin is for what
    // the camera's movement uncovers: one block, plus one and a half times
    // as far as the splat itself has moved on screen, since whatever hides
    // it is nearer and has moved further. A fast move makes the margin too
    // wide to test at all, which leaves the splat in. An instance that has
    // itself moved is not tested either.
    if ((u.flags & FLAG_OCCLUSION) && !(instance.flags & INSTANCE_MOVED)) {
        float3 before = (u.reproject * float4(v, 1)).xyz;
        float beforeDepth = -before.z;
        if (beforeDepth > u.near) {
            float2 at = float2(u.previousFocal * u.stretch, u.previousFocal) * before.xy / (ortho ? u.ortho : beforeDepth) + u.previousShift;
            at = float2(at.x + 0.5 * u.previousViewport.x, 0.5 * u.previousViewport.y - at.y);
            float2 size = reach * (ortho ? 1.0 : depth / beforeDepth) * (u.previousFocal / u.focal) + 1.0;
            float2 now = float2(centre.x + 0.5 * u.viewport.x, 0.5 * u.viewport.y - centre.y);
            int margin = 1 + int(ceil(1.5 * distance(at, now) / float(OCCLUSION_BLOCK)));
            int2 lo = int2(floor((at - size) / float(OCCLUSION_BLOCK))) - margin;
            int2 hi = int2(floor((at + size) / float(OCCLUSION_BLOCK))) + margin;
            int2 span = hi - lo + 1;
            if (all(lo >= 0) && all(hi < int2(u.blocks)) && span.x * span.y <= 64) {
                // The nearest any part of the splat can be, with a little to spare.
                float nearest = (beforeDepth - max(reach.x / u.stretch, reach.y) * w / u.focal) * 0.98;
                bool hidden = true;
                for (int y = lo.y; y <= hi.y; y++) {
                    for (int x = lo.x; x <= hi.x; x++) {
                        hidden = hidden && as_type<float>(occlusion[uint(y) * u.blocks.x + uint(x)]) < nearest;
                    }
                }
                if (hidden) return false;
            }
        }
    }

    float2 q1 = axis1 / major, q2 = axis2 / minor;
    out.centre = centre;
    out.conic = float3(q1.x * q1.x + q2.x * q2.x,
                       q1.x * q1.y + q2.x * q2.y,
                       q1.y * q1.y + q2.y * q2.y);
    // The surface. Its normal for shading is the splat's own, turned to face
    // the camera.
    bool turned = dot(normal, toward) > 0.0;
    if (turned) normal = -normal;
    surface.normal = packNormal(normal);
    float3 rgb = authored.rgb;
    // The lamps' light at the splat. With ramps it steps the shade up the
    // ramp instead, never tinting it, as lamps light a palette picture.
    float3 lamped = float3(0);
    // The sun, as much of it as reaches the splat past what stands between.
    float sunLight = u.sun, thickness = 0.0;
    // (Looked up a little way out along the normal, so that a surface does
    // not shadow itself where it slopes away from the sun.)
    float3 worldPoint = (u.viewToWorld * float4(v, 1)).xyz;
    if (u.flags & FLAG_SKY) sunLight *= cloudLight(worldPoint, sky);
    if (u.shadowSize > 0) sunLight *= sunVisibility(v + normal * min(u.shadowBias, 1e30) * (1.0 + 2.0 * (1.0 - abs(dot(normal, u.light.xyz)))), u, shadow, thickness);
    // Sunlight that has come through glass arrives in the glass's colour:
    // the glass map says whether any lies between the sun and the splat.
    float3 sunStain = u.sunColor.rgb;
    if (u.shadowSize > 0 && u.glassBelow > 0.0) {
        float3 at = (u.viewToLight * float4(v, 1)).xyz;
        int2 texel = int2(floor(at.xy));
        if (all(texel >= 0) && all(texel < int2(u.shadowSize))) {
            uint key = glassMap[uint(texel.y) * u.shadowSize + uint(texel.x)];
            if (key != 0xffffffffu && at.z * u.glassDepthScale > float(key >> 16) + 4.0) {
                sunStain *= float3((key >> 11) & 31u, (key >> 5) & 63u, key & 31u) / float3(31, 63, 31);
            }
        }
    }
    // Highlights: the sun's and each lamp's, by the microfacet model, and
    // what the surface mirrors of the backdrop by Fresnel's law.
    float3 shine = float3(0);
    float3 toEyeView = -normalize(toward);
    float3 longest = extent.x >= extent.y ? (extent.x >= extent.z ? R[0] : R[2]) : (extent.y >= extent.z ? R[1] : R[2]);
    float3 tangent = normalize(W * longest);
    tangent = normalize(tangent - normal * dot(tangent, normal) + 1e-6);
    float3 f0 = mix(float3(0.04), authored.rgb, u.metallic);
    if (u.specular > 0.0) {
        shine += microfacet(normal, toEyeView, u.light.xyz, tangent, f0, u.roughness, u.anisotropy, float3(sunLight * 2.5));
        if (u.clearcoat > 0.0) shine += u.clearcoat * microfacet(normal, toEyeView, u.light.xyz, tangent, float3(0.04), 0.08, 0.0, float3(sunLight * 2.5));
        float3 environment = u.background.rgb;
        if (u.flags & FLAG_SKY) environment = skyColor(normalize((u.viewToWorld * float4(reflect(-toEyeView, normal), 0)).xyz), sky);
        float3 mirrored = environment * (f0 + (1.0 - f0) * pow(1.0 - saturate(dot(normal, toEyeView)), 5.0));
        shine += mirrored * (1.0 - u.roughness) * (1.0 - u.roughness);
    }
    for (uint i = 0; i < u.lampCount; i++) {
        float3 towards;
        float3 light = lampLight(lamps[i], v, normal, towards);
        // What stands between the lamp and the splat, from the lamp's map;
        // looked up a little way out along the normal, as for the sun.
        if (i < u.lampShadows && any(light > 0.0)) {
            float3 off = v + normal * (0.02 * length(v - lamps[i].position.xyz)) - lamps[i].position.xyz;
            light *= lampVisibility(i, (u.viewToWorld * float4(off, 0)).xyz, u.lampShadowSize, lampMoments);
        }
        lamped += light;
        float ndl = max(dot(normal, towards), 1e-3);
        if (u.specular > 0.0) shine += microfacet(normal, toEyeView, towards, tangent, f0, u.roughness, u.anisotropy, light / ndl * 2.5);
    }
    shine *= u.specular;
    // Bounce light: what the scene's own surfaces send back, from the probes.
    if (u.probeSide > 0) {
        float3 worldNormal = normalize((u.viewToWorld * float4(normal, 0)).xyz);
        lamped += u.bounce * bounceLight((u.viewToWorld * float4(v, 1)).xyz, worldNormal, u, probes);
    }
    if (u.flags & FLAG_SH) rgb = saturate(rgb + harmonicColor(harmonics[splatIndex], normalize(ortho ? float3(0, 0, -1) * N : position - instance.eye.xyz)));
    if (u.flags & FLAG_RAMPS) {
        // The colour is one of the shades of the splat's ramp. Lit, the
        // light picks the shade: the more a surface faces it, the further
        // up the ramp, in as many flat bands as the ramp has shades. Unlit,
        // it is the shade nearest to the splat's own colour.
        const device float4 *ramp = ramps + min(uint(float(half4(s.scale).w)), u.rampCount - 1) * u.rampSteps;
        uint shade = 0;
        if (u.flags & FLAG_LIT) {
            // Squared, so that the bands are spread evenly over a rounded
            // form instead of crowding its shadow side.
            float facing = (0.5 + 0.5 * dot(normal, u.light.xyz)) * sunLight;
            shade = min(uint(facing * facing * float(u.rampSteps) + 0.0), u.rampSteps - 1);
        } else {
            float nearest = INFINITY;
            for (uint i = 0; i < u.rampSteps; i++) {
                float3 off = ramp[i].rgb - rgb;
                if (dot(off, off) < nearest) {
                    nearest = dot(off, off);
                    shade = i;
                }
            }
        }
        // Highlights step up the ramp too, so they stay colours the ramp has.
        shade = min(shade + uint((luminance(lamped) + luminance(shine)) * float(u.rampSteps) + 0.25), u.rampSteps - 1);
        rgb = ramp[shade].rgb;
    } else {
        uint extras = uint(fract(float(half4(s.scale).w)) / 0.9 * 255.0 + 0.5);
        if (u.flags & FLAG_LIT) {
            // A splat that glows shows that share of its colour whatever the light does.
            float glow = float(extras >> 4) / 15.0;
            // Subsurface scattering: sunlight that has come through a thin
            // part from behind (the map says how much lies in front of the
            // splat) lights it, wrapped around its shadow side, as it lights
            // leaves, ears and wax.
            float through = u.subsurface * u.sun * exp(-thickness / max(u.subsurfaceDepth, 1e-6) * 1.1) * saturate(0.5 - 0.5 * dot(normal, u.light.xyz));
            rgb *= mix(u.light.w + (1.0 - u.light.w) * (1.4 * sunLight * max(dot(normal, u.light.xyz), 0.0) * sunStain + through), float3(1.0), glow);
        }
        rgb = min(rgb * (1.0 - u.metallic * (u.specular > 0.0 ? 1.0 : 0.0)) + authored.rgb * lamped + shine, 1.0);
        if ((u.flags & FLAG_SHEEN) && (extras & 15u)) {
            // A surface with a sheen, like water. Where it leans towards
            // the light it is paler and greener, as waves are with the sun
            // in them, and where it leans away, darker (level water, under
            // a light as high as this one, is in between and keeps its own
            // colour). The more glancing the view, the more of what it
            // shows is the sky mirrored in it (Schlick's approximation of
            // Fresnel reflection); and where it throws the light straight
            // at the camera, it glints.
            float sheen = float(extras & 15u) / 15.0;
            float3 toEye = -normalize(toward);
            // Ripples, too fine for the mesh to carry: a few trains of
            // small waves crossing in the model's horizontal plane, each
            // bent a little so their crests are not ruled lines. Only the
            // normal feels them. They flatten with distance, where a splat
            // is wider than they are.
            const float4 trains[5] = { float4(0.20, 0.98, 9.0, 0.10), float4(-0.50, 0.87, 14.0, 0.10), float4(0.71, 0.71, 21.0, 0.09),
                                       float4(-0.90, 0.44, 6.0, 0.09), float4(0.95, -0.31, 31.0, 0.06) };   // direction, radians per unit, slope
            float2 slope = float2(0);
            for (uint i = 0; i < 5; i++) {
                float2 heading = trains[i].xy, at = position.xz;
                float bend = 1.3 * sin(0.31 * trains[i].z * dot(at, float2(-heading.y, heading.x)) + float(i) * 2.1 + 0.4 * u.time);
                slope += trains[i].w * heading * cos(trains[i].z * dot(at, heading) + 1.2 * sqrt(trains[i].z) * u.time + bend);
            }
            slope *= sheen / (1.0 + 0.03 * depth);
            float3 push = N * float3(slope.x, 0, slope.y) * (turned ? 1.0 : -1.0);
            normal = normalize(normal + push - normal * dot(push, normal));
            float lean = clamp((dot(normal, u.light.xyz) - 0.8) / 0.14, -1.0, 1.0);
            rgb = max(rgb + sheen * lean * (lean > 0.0 ? float3(0.07, 0.25, 0.22) : float3(0.05, 0.11, 0.05)), 0.0);
            float mirror = 0.02 + 0.98 * pow(1.0 - saturate(dot(normal, toEye)), 5.0);
            float3 mirroredSky = u.background.rgb;
            if (u.flags & FLAG_SKY) mirroredSky = skyColor(normalize((u.viewToWorld * float4(reflect(-toEye, normal), 0)).xyz), sky);
            rgb = mix(rgb, mirroredSky, sheen * mirror);
            float glint = pow(saturate(dot(normal, normalize(u.light.xyz + toEye))), 160.0);
            rgb = min(rgb + sheen * glint * float3(1.0, 0.96, 0.84), 1.0);
        }
    }

    // Its plane for depth holds the points where rays near the centre's meet
    // the Gaussian at its densest: the plane through the centre with normal
    // Sigma^-1 d, d being the ray to the centre. For a flat splat that is the
    // splat's own plane; for a round one it faces the camera. A little is
    // added to Sigma so that perfectly flat splats can be inverted: in the
    // splat's own axes that is just a little added to each squared extent.
    // (In model space; a view-space direction goes back through the transpose of the normal matrix.)
    float3 d = ortho ? float3(0, 0, -1) * N : position - instance.eye.xyz;
    float pad = 1e-4 * dot(extent, extent) + 1e-20;
    float3 across = N * (R * ((d * R) / (extent * extent + pad)));
    float through = dot(across, toward);            // positive: d^T Sigma^-1 d
    float3 plane = float3(0, 0, ortho ? depth : 1.0 / depth);
    if (ortho && through > 0.0) {
        // Along parallel rays it is depth itself that is linear across the screen.
        float2 slope = -across.xy * u.ortho / (focal * through);
        float steep = dot(abs(slope), reach) / depth;
        if (steep > 0.5) slope *= 0.5 / steep;
        plane = float3(slope, depth - dot(slope, centre));
    } else if (through > 0.0) {
        float2 slope = across.xy / (focal * through);
        // Seen nearly edge-on, the plane's depth runs away across the
        // footprint; keep it within half the centre's depth either way.
        float steep = dot(abs(slope), reach) * depth;
        if (steep > 0.5) slope *= 0.5 / steep;
        plane = float3(slope, 1.0 / depth - dot(slope, centre));
    }
    surface.plane = plane;

    if (u.flags & FLAG_RAY_SPACE) {
        // The inverse covariance in view space: with M = N R (N the normal
        // matrix, the inverse transpose of model -> view), Sigma^-1 in view
        // space is M S^-2 M^T. A flat splat has no extent along its normal,
        // which would make it infinite there; it is given the same sliver
        // as above, plus a small 3D low-pass filter of the size of the
        // screen-space one at the splat's depth, so that splats thinner than
        // a pixel are still sampled.
        float world = sqrt(u.filterVariance) * depth / u.focal;
        float3x3 M = N * R;
        float3 w = 1.0 / (extent * extent + pad + world * world);
        float3x3 P = float3x3(M[0] * w.x, M[1] * w.y, M[2] * w.z) * transpose(M);
        ray.centre = float4(v, P[0][0]);
        ray.inverse = float4(P[0][1], P[0][2], P[1][1], P[1][2]);
        ray.last = float4(P[2][2], 0, 0, 0);
    }

    // Facing colour: towards the rim, where the surface turns away from the
    // camera, it takes on another colour, as velvet or a backlit edge does.
    if (u.rim > 0.0) rgb = mix(rgb, u.rimColor.rgb, u.rim * pow(1.0 - saturate(dot(normal, -normalize(toward))), 3.0));
    out.cut = cut;
    out.color = half4(float4(min(rgb * motionGlow, 1.0), glass ? -max(opacity, 1e-3) : opacity));
    float2 pixel = float2(centre.x + 0.5 * u.viewport.x, 0.5 * u.viewport.y - centre.y);
    float2 last = u.viewport - 1.0;
    float2 lo = clamp(pixel - reach, float2(0), last), hi = clamp(pixel + reach, float2(0), last);
    box = ushort4(uint4(uint2(lo), uint2(hi)));
    return true;
}

// MARK: The sun's shadow map
//
// A depth map seen from the sun, orthographic and covering the scene's
// bounding sphere, made by stamping every splat into it: each texel keeps the
// depth of the nearest splat that covers it (an atomic minimum on the float's
// bits, whose order matches for positive floats). Only splats that are
// mostly opaque cast shadows.

kernel void shadowClear(uint id [[thread_position_in_grid]],
                        device uint *shadow [[buffer(0)]],
                        constant uint &count [[buffer(1)]],
                        constant uint &fill [[buffer(2)]]) {
    if (id < count) shadow[id] = fill;
}

// Copies one map over another: the map of casters that stand still, before
// the moving ones are stamped over it.
kernel void shadowCopy(uint id [[thread_position_in_grid]],
                       const device uint *from [[buffer(0)]],
                       device uint *to [[buffer(1)]],
                       constant uint &count [[buffer(2)]]) {
    if (id < count) to[id] = from[id];
}

kernel void shadowSplats(uint id [[thread_position_in_grid]],
                         const device Splat *splats [[buffer(0)]],
                         device atomic_uint *shadow [[buffer(1)]],
                         constant Uniforms &u [[buffer(2)]],
                         const device Instance *instances [[buffer(3)]],
                         constant uint &instanceCount [[buffer(4)]],
                         constant uint &total [[buffer(5)]],
                         device atomic_uint *glassMap [[buffer(6)]]) {
    if (id >= total) return;
    uint low = 0, high = instanceCount;
    while (high - low > 1) {
        uint middle = (low + high) / 2;
        if (instances[middle].first <= id) low = middle; else high = middle;
    }
    const device Instance &instance = instances[low];
    uint splatIndex = instance.splat + (id - instance.first);
    Splat s = splats[splatIndex];
    float4 authored = unpack_unorm4x8_to_float(s.color);
    if (authored.a < u.glassBelow) {
        // Glass casts no shadow, but colours the light through it: the glass
        // map keeps, per texel, the nearest glass's depth in its top 16 bits
        // and its colour (5, 6 and 5 bits) below, so one atomic minimum keeps both.
        float3 at = (instance.modelView * float4(float3(s.position), 1)).xyz;
        int2 t = int2(floor(at.xy));
        if (all(t >= 0) && all(t < int2(u.shadowSize))) {
            uint3 c = uint3(round(saturate(authored.rgb) * float3(31, 63, 31)));
            uint key = min(uint(max(at.z, 0.0) * u.glassDepthScale), 65535u) << 16 | c.r << 11 | c.g << 5 | c.b;
            atomic_fetch_min_explicit(&glassMap[uint(t.y) * u.shadowSize + uint(t.x)], key, memory_order_relaxed);
        }
        return;
    }
    if (authored.a < 0.4) return;
    float3 position = float3(s.position);
    float3x3 R = unpackRotation(s.rotation);
    float fade = 1.0, glow = 1.0;
    if (u.motion != 0) applyMotion(position, R, fade, glow, splatIndex, instance, u);
    // Here modelView takes the model to the shadow map's space directly.
    float3 at = (instance.modelView * float4(position, 1)).xyz;
    float3 extent = float3(half4(s.scale).xyz);
    float scale = length(instance.modelView[0].xyz);
    int reach = clamp(int(ceil(1.5 * max(extent.x, max(extent.y, extent.z)) * scale)), 1, 2);
    int2 texel = int2(floor(at.xy));
    uint depth = as_type<uint>(max(at.z, 0.0));
    for (int y = -reach; y <= reach; y++) {
        for (int x = -reach; x <= reach; x++) {
            int2 t = texel + int2(x, y);
            if (any(t < 0) || any(t >= int2(u.shadowSize))) continue;
            atomic_fetch_min_explicit(&shadow[uint(t.y) * u.shadowSize + uint(t.x)], depth, memory_order_relaxed);
        }
    }
}

// MARK: Lamp shadow maps
//
// Every caster is stamped into the map of every lamp whose light reaches it:
// the texels round its direction from the lamp keep the least distance, by
// an atomic minimum as in the sun's map. The nearer a splat is to the lamp
// the more texels it covers.

kernel void lampShadowSplats(uint id [[thread_position_in_grid]],
                             const device Splat *splats [[buffer(0)]],
                             device atomic_uint *maps [[buffer(1)]],
                             constant Uniforms &u [[buffer(2)]],
                             const device Instance *instances [[buffer(3)]],
                             constant uint &instanceCount [[buffer(4)]],
                             constant uint &total [[buffer(5)]],
                             const device float4 *lampPlaces [[buffer(6)]]) {     // world position; w: range
    if (id >= total) return;
    uint low = 0, high = instanceCount;
    while (high - low > 1) {
        uint middle = (low + high) / 2;
        if (instances[middle].first <= id) low = middle; else high = middle;
    }
    const device Instance &instance = instances[low];
    uint splatIndex = instance.splat + (id - instance.first);
    Splat s = splats[splatIndex];
    float4 authored = unpack_unorm4x8_to_float(s.color);
    if (authored.a < max(u.glassBelow, 0.4)) return;
    // What glows is the light itself, a flame or a lantern's panes, and
    // would shut its own lamp in.
    if ((uint(fract(float(half4(s.scale).w)) / 0.9 * 255.0 + 0.5) >> 4) != 0) return;
    float3 position = float3(s.position);
    float3x3 R = unpackRotation(s.rotation);
    float fade = 1.0, glow = 1.0;
    if (u.motion != 0) applyMotion(position, R, fade, glow, splatIndex, instance, u);
    // Here modelView takes the model to the world.
    float3 at = (instance.modelView * float4(position, 1)).xyz;
    float3 extent = float3(half4(s.scale).xyz);
    float reach = 1.5 * max(extent.x, max(extent.y, extent.z)) * length(instance.modelView[0].xyz);
    float3 thinnest = extent.x <= extent.y ? (extent.x <= extent.z ? R[0] : R[2]) : (extent.y <= extent.z ? R[1] : R[2]);
    float3x3 W = float3x3(instance.modelView[0].xyz, instance.modelView[1].xyz, instance.modelView[2].xyz);
    float3 normal = normalize(W * thinnest);        // near enough, for a transform that does not shear
    int size = int(u.lampShadowSize);
    for (uint lamp = 0; lamp < u.lampShadows; lamp++) {
        float3 off = at - lampPlaces[lamp].xyz;
        float distance = length(off);
        // So would a lamp's own fitting, right on top of it: the wick, the
        // frame of a lantern, the logs of a fire.
        if (distance > lampPlaces[lamp].w || distance < max(2.0 * reach, 0.06 * lampPlaces[lamp].w)) continue;
        // Half the map's side spans about a radian of directions. Each
        // texel the splat's disc reaches keeps the distance at which its own
        // direction meets the disc's plane, not the centre's distance: on a
        // floor that the light grazes, neighbouring texels are at very
        // different distances, and the centre's would shadow the floor with
        // itself.
        int spread = clamp(int(ceil(reach / distance * 0.5 * float(size))), 1, 4);
        int2 texel = int2(octahedral(off / distance) * float(size));
        float planeOffset = dot(off, normal);
        for (int y = -spread; y <= spread; y++) {
            for (int x = -spread; x <= spread; x++) {
                int2 t = texel + int2(x, y);
                if (any(t < 0) || any(t >= size)) continue;
                float3 direction = octahedralDirection((float2(t) + 0.5) / float(size));
                float facing = dot(direction, normal);
                float along = abs(facing) > 1e-3 ? planeOffset / facing : distance;
                if (along <= 0.0 || distance_squared(direction * along, off) > reach * reach) {
                    if (x != 0 || y != 0) continue;
                    along = distance;       // its own texel it always marks
                }
                atomic_fetch_min_explicit(&maps[(lamp * uint(size) + uint(t.y)) * uint(size) + uint(t.x)], as_type<uint>(along), memory_order_relaxed);
            }
        }
    }
}

// Per texel of every lamp's map: the mean distance and mean squared distance
// over the 5 x 5 texels round it. A texel nothing was stamped into counts as
// the lamp's range, beyond which it gives no light anyway.
kernel void lampShadowBlur(uint id [[thread_position_in_grid]],
                           const device uint *maps [[buffer(0)]],
                           device float2 *moments [[buffer(1)]],
                           constant Uniforms &u [[buffer(2)]],
                           const device float4 *lampPlaces [[buffer(3)]]) {
    uint size = u.lampShadowSize, area = size * size;
    if (id >= u.lampShadows * area) return;
    uint lamp = id / area;
    int2 texel = int2(int((id % area) % size), int((id % area) / size));
    float range = lampPlaces[lamp].w;
    float2 sum = float2(0);
    for (int y = -2; y <= 2; y++) {
        for (int x = -2; x <= 2; x++) {
            int2 t = clamp(texel + int2(x, y), int2(0), int2(size) - 1);
            float distance = min(as_type<float>(maps[lamp * area + uint(t.y) * size + uint(t.x)]), range);
            sum += float2(distance, distance * distance);
        }
    }
    moments[id] = sum / 25.0;
}

// MARK: Bounce light
//
// A grid of probes over the scene, each gathering the light arriving from
// every direction as second-order spherical harmonics. One thread group per
// probe walks a sample of the scene's splats: each is a small patch giving
// off its colour (lit by the sun from its side), seen from the probe at the
// solid angle its disc subtends. Nothing blocks it, so light leaks through
// walls; it is soft fill light, not exact.

kernel void gatherBounce(uint probe [[threadgroup_position_in_grid]],
                         uint local [[thread_index_in_threadgroup]],
                         const device Splat *splats [[buffer(0)]],
                         device float4 *probes [[buffer(1)]],
                         constant Uniforms &u [[buffer(2)]],
                         const device Instance *instances [[buffer(3)]],
                         constant uint &instanceCount [[buffer(4)]],
                         constant uint2 &sampling [[buffer(5)]],      // splats over all instances, and the step between samples
                         constant float3 &sun [[buffer(6)]]) {        // towards the sun, in world space
    uint side = PROBE_SIDE;
    float3 at = u.probeOrigin.xyz + (float3(probe % side, (probe / side) % side, probe / (side * side)) + 0.5) * u.probeOrigin.w;
    float3 sum[9];
    for (uint k = 0; k < 9; k++) sum[k] = float3(0);
    for (uint id = local * sampling.y; id < sampling.x; id += 256 * sampling.y) {
        uint low = 0, high = instanceCount;
        while (high - low > 1) {
            uint middle = (low + high) / 2;
            if (instances[middle].first <= id) low = middle; else high = middle;
        }
        const device Instance &instance = instances[low];
        Splat s = splats[instance.splat + (id - instance.first)];
        float4 color = unpack_unorm4x8_to_float(s.color);
        float3x3 W = float3x3(instance.modelView[0].xyz, instance.modelView[1].xyz, instance.modelView[2].xyz);
        float3 p = (instance.modelView * float4(float3(s.position), 1)).xyz;
        float3 off = p - at;
        float distance2 = max(dot(off, off), 1e-8);
        float3 d = off * rsqrt(distance2);
        float3x3 R = unpackRotation(s.rotation);
        float3 extent = float3(half4(s.scale).xyz);
        float3 thinnest = extent.x <= extent.y ? (extent.x <= extent.z ? R[0] : R[2]) : (extent.y <= extent.z ? R[1] : R[2]);
        float3 n = normalize(W * thinnest);
        float area = M_PI_F * (extent.x * extent.y + extent.y * extent.z + extent.x * extent.z) / 3.0 * length(W[0]) * length(W[1]);
        float solid = min(area * abs(dot(n, d)) / distance2, 0.5) * float(sampling.y);
        float3 radiance = color.rgb * color.a * (0.35 + 0.65 * abs(dot(n, sun)));
        float y[9];
        shBasis(d, y);
        for (uint k = 0; k < 9; k++) sum[k] += radiance * y[k] * solid;
    }
    threadgroup float3 shared[256];
    for (uint k = 0; k < 9; k++) {
        shared[local] = sum[k];
        threadgroup_barrier(mem_flags::mem_threadgroup);
        for (uint stride = 128; stride > 0; stride >>= 1) {
            if (local < stride) shared[local] += shared[local + stride];
            threadgroup_barrier(mem_flags::mem_threadgroup);
        }
        if (local == 0) probes[probe * 9 + k] = float4(shared[0], 0);
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
}

// MARK: Tile size
//
// The screen is divided into square tiles, at most TILE_SIDE across and down.
// Each visible splat goes into the list of every tile its bounding box
// touches. Small tiles make short lists, which is what the rasteriser wants,
// but big splats then need many entries each. So the tile size is chosen per
// camera move: the smallest of TILE_LEVELS sizes whose entries fit the
// buffers. If none does, the whole screen becomes one tile, which always fits.

#define TILE_SIDE 256u
#define TILE_LEVELS 8u         // 1, 1.5, 2, 3, 4, 6, 8 and 12 times the smallest tile
#define TILE_UNIT_SHIFT 6u     // entry totals are kept in units of 64, so they fit 32 bits
#define EXACT_TEST_ENTRIES 8u  // tile entries per splat from which the ellipse test is worth its cost

// Must match `TileGrid` in Renderer.swift.
struct TileGrid {
    uint size;                     // chosen tile edge in pixels
    uint wide;
    uint high;
    uint exact;                    // non-zero if tiles are tested against ellipses, not just boxes
    uint wanted[TILE_LEVELS];      // per level: entries needed, in units (see above), rounded up
    uint overflowed[TILE_LEVELS];  // per level: set if that total did not fit 32 bits
};

// The two smallest tile sizes; the rest are these doubled, and doubled again.
static inline uint2 tileBases(uint minTileSize) {
    return uint2(minTileSize, (3 * minTileSize + 1) / 2);
}

kernel void gridReset(uint id [[thread_position_in_grid]],
                      device TileGrid &grid [[buffer(0)]]) {
    if (id != 0) return;
    for (uint level = 0; level < TILE_LEVELS; level++) {
        grid.wanted[level] = 0;
        grid.overflowed[level] = 0;
    }
}

// Projects every splat of every instance and appends the ones that reach the
// screen to the list to be sorted: the footprint and its bounding box go into the next free
// slot, along with a depth key (ascending from near to far). The order of the
// list is arbitrary; the sort fixes it.
//
// Also totals the tile entries the visible splats would need at each tile
// size. Threads work in groups of SORT_GROUP so that each group adds to the
// shared totals once rather than once per splat.
kernel void cullSplats(uint group [[threadgroup_position_in_grid]],
                       uint local [[thread_index_in_threadgroup]],
                       const device Splat *splats [[buffer(0)]],
                       device uint *keys [[buffer(1)]],
                       device atomic_uint *totals [[buffer(2)]],    // TileGrid.wanted, then .overflowed
                       device atomic_uint *visible [[buffer(3)]],   // CountState.count
                       constant Uniforms &u [[buffer(4)]],
                       device Projected *projected [[buffer(5)]],
                       device ushort4 *boxes [[buffer(6)]],
                       device Surface *surfaces [[buffer(7)]],
                       const device Instance *instances [[buffer(8)]],
                       const device uint *occlusion [[buffer(9)]],
                       const device float4 *ramps [[buffer(10)]],
                       device RayGaussian *rays [[buffer(11)]],
                       const device Harmonics *harmonics [[buffer(12)]],
                       const device Lamp *lamps [[buffer(13)]],
                       const device float2 *lampMoments [[buffer(18)]],
                       const device uint *shadow [[buffer(14)]],
                       const device float4 *probes [[buffer(15)]],
                       constant Sky &sky [[buffer(16)]],
                       const device uint *glassMap [[buffer(17)]]) {
    threadgroup atomic_uint sums[TILE_LEVELS];
    if (local < TILE_LEVELS) atomic_store_explicit(&sums[local], 0, memory_order_relaxed);
    threadgroup_barrier(mem_flags::mem_threadgroup);

    uint id = group * SORT_GROUP + local;
    Projected p;
    ushort4 box;
    Surface surface;
    float depth;
    RayGaussian ray;
    if (id < u.count) {
        // Find the instance this splat belongs to: the last one that starts at or before it.
        uint low = 0, high = u.instanceCount;
        while (high - low > 1) {
            uint middle = (low + high) / 2;
            if (instances[middle].first <= id) low = middle; else high = middle;
        }
        const device Instance &instance = instances[low];
        uint splatIndex = instance.splat + (id - instance.first);
        Splat s = splats[splatIndex];
        if (projectSplat(s, instance, u, occlusion, ramps, p, box, surface, depth, ray, harmonics, splatIndex, lamps, shadow, probes, sky, glassMap, lampMoments)) {
            surface.splat = instance.splat + (id - instance.first);
            surface.instance = instance.index;
            // The tile follows the splat's colour, so a material keeps one texture.
            surface.detail = hashUint(s.color & 0xFFFFFFu) % DETAIL_TILE_COUNT;
            uint slot = atomic_fetch_add_explicit(visible, 1, memory_order_relaxed);
            // Stable order: depths are put in slabs of the tolerance's
            // thickness, and within a slab every splat has a fixed place of
            // its own (from a hash of which splat it is). Splats that lie
            // nearly in one plane (a pane, a sheet of water, a decal) then
            // keep one order while the camera moves, instead of swapping
            // places at every hair's breadth; they change places only as
            // one crosses into the next slab.
            if (u.stableOrder > 0.0) {
                float slab = floor(depth / u.stableOrder);
                depth = (slab + 0.98 * hash01(splatIndex * 2654435761u + instance.index * 40503u)) * u.stableOrder;
            }
            keys[slot] = uint(clamp((depth - u.depthNear) * u.keyScale, 0.0f, float(u.keyMax)));
            projected[slot] = p;
            boxes[slot] = box;
            surfaces[slot] = surface;
            if (u.flags & FLAG_RAY_SPACE) rays[slot] = ray;

            uint2 bases = tileBases(u.minTileSize);
            uint4 rect[2] = { uint4(box) / bases.x, uint4(box) / bases.y };
            for (uint level = 0; level < TILE_LEVELS; level++) {
                uint4 r = rect[level & 1] >> (level / 2);
                atomic_fetch_add_explicit(&sums[level], (r.z - r.x + 1) * (r.w - r.y + 1), memory_order_relaxed);
            }
        }
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);

    // One add per group and level to the shared totals.
    if (local < TILE_LEVELS) {
        uint total = atomic_load_explicit(&sums[local], memory_order_relaxed);
        uint units = (total + (1u << TILE_UNIT_SHIFT) - 1) >> TILE_UNIT_SHIFT;
        if (units > 0) {
            uint before = atomic_fetch_add_explicit(&totals[local], units, memory_order_relaxed);
            if (before + units < before) {
                atomic_store_explicit(&totals[TILE_LEVELS + local], 1, memory_order_relaxed);
            }
        }
    }
}

// A single thread: picks the smallest tile size whose entries fit.
kernel void gridChoose(uint id [[thread_position_in_grid]],
                       device TileGrid &grid [[buffer(0)]],
                       constant Uniforms &u [[buffer(1)]],
                       const device CountState &visible [[buffer(2)]]) {
    if (id != 0) return;
    uint level = 0;
    while (level < TILE_LEVELS
           && (grid.overflowed[level] != 0 || grid.wanted[level] > (u.entryCapacity >> TILE_UNIT_SHIFT))) level++;
    grid.size = level < TILE_LEVELS ? tileBases(u.minTileSize)[level & 1] << (level / 2)
                                    : u.minTileSize * TILE_SIDE;
    uint2 tiles = (uint2(u.viewport) + grid.size - 1) / grid.size;
    grid.wide = tiles.x;
    grid.high = tiles.y;
    // The ellipse test costs a footprint fetch per entry and pays for itself
    // only where splats span many tiles, which is where boxes fit worst.
    grid.exact = (u.flags & FLAG_TILE_TEST) && level < TILE_LEVELS
              && grid.wanted[level] >= ((EXACT_TEST_ENTRIES * visible.count) >> TILE_UNIT_SHIFT);
}

// MARK: Tile lists
//
// The lists are built by splitting rather than sorting. The depth-sorted
// splats start as one list for the whole TILE_SIDE x TILE_SIDE grid. Each of
// four rounds splits every region into 4 x 4 children: an entry is copied to
// each child its box touches, with the box clipped to that child. Copies keep
// their relative order, so every list stays nearest first, and after four
// rounds a region is a single tile. The depth sort moves the entries
// themselves, so its output is already the list for the whole grid.
//
// A round writes its output child number by child number: first every
// region's child 0, then every region's child 1, and so on. Entries of one
// region stay together in that layout, so a round never needs to know where
// regions begin or end. It only needs, for each of the 16 child numbers, how
// many entries come earlier. Entries are handled in chunks of SORT_GROUP, one
// thread per chunk:
//
//   splitCount     per chunk, count the copies it makes for each child number
//   splitScan*     turn the counts into each chunk's first output positions
//   splitWrite     per chunk and child number, copy the entries there
//
// splitWrite reads each chunk 16 times over so that every thread writes one
// contiguous run. Reading is cheap; a thread writing to 16 places at once is
// not.
//
// An entry is two words: the box in tiles (x0, y0, x1, y1, a byte each) and
// the footprint's slot number. The last round writes only the slot numbers,
// and notes where each tile's list starts and ends as it goes.
//
// A bounding box is a loose fit for a slanted ellipse: its corners are tiles
// the splat never reaches. So the last round can test each tile against the
// ellipse itself (FLAG_TILE_TEST, when gridChoose finds it worthwhile), which
// shortens the lists the rasteriser walks. splitCount does the test once per entry and leaves a 16-bit mask of
// the children that passed for splitWrite.

// Must match `SplitRound` in Renderer.swift.
struct SplitRound {
    uint shift;    // log2 of a child's edge in tiles: 6, 4, 2, then 0
    uint last;     // non-zero in the round whose children are single tiles
};

// Where a tile's list lies in the finished entries. Several threads can
// contribute to one tile, each widening the range to cover what it wrote.
// Read elsewhere as two plain words.
struct TileRange {
    atomic_uint first;     // 0xffffffff while the tile is empty
    atomic_uint end;       // one past the last entry
};

static inline void widenRange(device TileRange &range, uint first, uint end) {
    atomic_fetch_min_explicit(&range.first, first, memory_order_relaxed);
    atomic_fetch_max_explicit(&range.end, end, memory_order_relaxed);
}

static inline uint4 unpackBox(uint box) {
    return uint4(box, box >> 8, box >> 16, box >> 24) & 255u;
}

static inline float footprintR2(const Projected p, float2 d) {
    return p.conic.x * d.x * d.x + 2.0 * p.conic.y * d.x * d.y + p.conic.z * d.y * d.y;
}

// The least footprintR2 could really be at an offset, given rounding. For a
// long thin splat far from its centre the three terms are large and nearly
// cancel, so the sum is much less exact than its size suggests.
static inline float footprintR2Floor(const Projected p, float2 d) {
    float size = p.conic.x * d.x * d.x + 2.0 * abs(p.conic.y * d.x * d.y) + p.conic.z * d.y * d.y;
    return footprintR2(p, d) - 1e-5 * size;
}

// The smallest r^2 a footprint has anywhere in a rectangle (lo and hi are
// offsets from the footprint's centre), erring on the low side. If the centre is outside, the
// smallest value lies on an edge facing it, where r^2 is a parabola along
// the edge.
static inline float nearestR2(const Projected p, float2 lo, float2 hi) {
    float2 nearest = clamp(float2(0), lo, hi);
    float best = 1e30;
    if (nearest.x != 0) {
        float2 d = float2(nearest.x, clamp(-p.conic.y * nearest.x / p.conic.z, lo.y, hi.y));
        best = footprintR2Floor(p, d);
    }
    if (nearest.y != 0) {
        float2 d = float2(clamp(-p.conic.y * nearest.y / p.conic.x, lo.x, hi.x), nearest.y);
        best = min(best, footprintR2Floor(p, d));
    }
    return all(nearest == 0) ? 0.0 : best;
}

// Whether a footprint can colour any pixel of a tile. The rectangle tested
// spans the tile's pixel centres, which is where the rasteriser samples.
static inline bool reachesTile(const Projected p, uint2 tile, uint size, float2 viewport) {
    float2 first = float2(tile * size), last = min(float2((tile + 1) * size), viewport) - 1.0;
    float2 lo = float2(first.x + 0.5 - 0.5 * viewport.x, 0.5 * viewport.y - last.y - 0.5) - p.centre;
    float2 hi = float2(last.x + 0.5 - 0.5 * viewport.x, 0.5 * viewport.y - first.y - 0.5) - p.centre;
    return nearestR2(p, lo, hi) <= p.cut * 1.0001;
}

// Per visible splat: its entry, the value the depth sort carries.
kernel void splitSeed(uint slot [[thread_position_in_grid]],
                      const device ushort4 *boxes [[buffer(0)]],
                      device uint2 *entries [[buffer(1)]],
                      const device CountState &visible [[buffer(2)]],
                      const device TileGrid &grid [[buffer(3)]]) {
    if (slot >= visible.count) return;
    uint4 rect = uint4(boxes[slot]) / grid.size;
    entries[slot] = uint2(rect.x | rect.y << 8 | rect.z << 16 | rect.w << 24, slot);
}

// counts[chunk * SPLIT_FAN + child] = copies the chunk makes for that child number.
kernel void splitCount(uint chunk [[thread_position_in_grid]],
                       const device uint2 *entries [[buffer(0)]],
                       device uint *counts [[buffer(1)]],
                       const device CountState &state [[buffer(2)]],
                       constant SplitRound &round [[buffer(3)]],
                       const device Projected *projected [[buffer(4)]],
                       device ushort *masks [[buffer(5)]],
                       constant Uniforms &u [[buffer(6)]],
                       const device TileGrid &grid [[buffer(7)]]) {
    if (chunk >= state.groupCount) return;
    uint made[SPLIT_FAN];
    for (uint child = 0; child < SPLIT_FAN; child++) made[child] = 0;
    bool exact = round.last != 0 && grid.exact != 0;
    uint end = min((chunk + 1) * SORT_GROUP, state.count);
    for (uint i = chunk * SORT_GROUP; i < end; i++) {
        // Which of the 4 x 4 children the box touches. The box lies inside
        // one region, so only these two bits of each coordinate vary.
        uint2 entry = entries[i];
        uint4 box = unpackBox(entry.x);
        uint4 span = (box >> round.shift) & 3u;
        if (exact) {
            Projected p = projected[entry.y];
            uint mask = 0;
            for (uint y = span.y; y <= span.w; y++) {
                for (uint x = span.x; x <= span.z; x++) {
                    if (!reachesTile(p, (box.xy & ~3u) + uint2(x, y), grid.size, u.viewport)) continue;
                    mask |= 1u << (y * 4 + x);
                    made[y * 4 + x]++;
                }
            }
            masks[i] = ushort(mask);
            continue;
        }
        for (uint y = span.y; y <= span.w; y++) {
            for (uint x = span.x; x <= span.z; x++) made[y * 4 + x]++;
        }
    }
    for (uint child = 0; child < SPLIT_FAN; child++) counts[chunk * SPLIT_FAN + child] = made[child];
}

// One thread per (run of SORT_SUPER chunks, child number): replaces each
// count with the copies made earlier in the run, and records the run's total.
kernel void splitScanRuns(uint2 id [[thread_position_in_grid]],
                          device uint *counts [[buffer(0)]],
                          device uint *runTotals [[buffer(1)]],
                          const device CountState &state [[buffer(2)]]) {
    uint run = id.x, child = id.y;
    uint end = min((run + 1) * SORT_SUPER, state.groupCount);
    uint sum = 0;
    for (uint chunk = run * SORT_SUPER; chunk < end; chunk++) {
        uint n = counts[chunk * SPLIT_FAN + child];
        counts[chunk * SPLIT_FAN + child] = sum;
        sum += n;
    }
    runTotals[run * SPLIT_FAN + child] = sum;
}

// One thread per child number: replaces each run total with the copies made
// in earlier runs, and records the child number's overall total.
kernel void splitScanChildren(uint child [[thread_position_in_grid]],
                              device uint *runTotals [[buffer(0)]],
                              device uint *childTotals [[buffer(1)]],
                              const device CountState &state [[buffer(2)]]) {
    if (child >= SPLIT_FAN) return;
    uint sum = 0;
    for (uint run = 0; run < state.superCount; run++) {
        uint n = runTotals[run * SPLIT_FAN + child];
        runTotals[run * SPLIT_FAN + child] = sum;
        sum += n;
    }
    childTotals[child] = sum;
}

// A single thread: turns the totals into each child number's first output
// position, and sets the number of entries the round produces.
kernel void splitScanTotals(uint id [[thread_position_in_grid]],
                            device uint *childTotals [[buffer(0)]],
                            device CountState &produced [[buffer(1)]],
                            constant Uniforms &u [[buffer(2)]]) {
    if (id != 0) return;
    uint sum = 0;
    for (uint child = 0; child < SPLIT_FAN; child++) {
        uint n = childTotals[child];
        childTotals[child] = sum;
        sum += n;
    }
    produced.wanted = sum;
    produced.count = min(sum, u.entryCapacity);   // the tile size was chosen so that everything fits
    prepareCounts(produced);
}

// Per chunk and child number: copies the chunk's entries that touch that
// child. The last round writes the finished lists instead: slot numbers only,
// and the range of positions each tile received.
kernel void splitWrite(uint2 id [[thread_position_in_grid]],
                       const device uint2 *entries [[buffer(0)]],
                       const device uint *counts [[buffer(1)]],
                       const device uint *runTotals [[buffer(2)]],
                       const device uint *childTotals [[buffer(3)]],
                       device uint2 *children [[buffer(4)]],
                       device uint *entrySlots [[buffer(5)]],
                       device TileRange *ranges [[buffer(6)]],
                       const device CountState &state [[buffer(7)]],
                       constant SplitRound &round [[buffer(8)]],
                       constant Uniforms &u [[buffer(9)]],
                       const device ushort *masks [[buffer(10)]],
                       const device TileGrid &grid [[buffer(11)]]) {
    uint chunk = id.x, child = id.y;
    if (chunk >= state.groupCount) return;
    uint at = childTotals[child]
            + runTotals[(chunk / SORT_SUPER) * SPLIT_FAN + child]
            + counts[chunk * SPLIT_FAN + child];
    uint2 which = uint2(child & 3u, child >> 2);
    uint edge = 1u << round.shift;                 // a child's edge in tiles
    uint end = min((chunk + 1) * SORT_GROUP, state.count);
    uint tile = 0, tileFirst = at;                 // last round: the tile being written, and where it began
    bool wrote = false;
    bool exact = round.last != 0 && grid.exact != 0;
    for (uint i = chunk * SORT_GROUP; i < end; i++) {
        if (exact && !((uint(masks[i]) >> child) & 1u)) continue;
        uint2 entry = entries[i];
        uint4 box = unpackBox(entry.x);
        uint4 span = (box >> round.shift) & 3u;
        if (any(which < span.xy) || any(which > span.zw)) continue;
        if (at >= u.entryCapacity) break;
        // The child's first tile: the region the box lies in, then across and down.
        uint2 lo = (box.xy & ~(4 * edge - 1)) + which * edge;
        if (round.last != 0) {
            // Entries of one region are consecutive, so a tile's are too.
            uint here = lo.y * TILE_SIDE + lo.x;
            if (wrote && here != tile) {
                widenRange(ranges[tile], tileFirst, at);
                tileFirst = at;
            }
            tile = here;
            wrote = true;
            entrySlots[at] = entry.y;
        } else {
            uint2 from = max(box.xy, lo), to = min(box.zw, lo + edge - 1);
            children[at] = uint2(from.x | from.y << 8 | to.x << 16 | to.y << 24, entry.y);
        }
        at++;
    }
    if (wrote) widenRange(ranges[tile], tileFirst, at);
}

// Per tile: empties its range.
kernel void tileClear(uint tile [[thread_position_in_grid]],
                      device TileRange *ranges [[buffer(0)]]) {
    if (tile >= TILE_SIDE * TILE_SIDE) return;
    atomic_store_explicit(&ranges[tile].first, 0xffffffffu, memory_order_relaxed);
    atomic_store_explicit(&ranges[tile].end, 0, memory_order_relaxed);
}

// MARK: Rasterisation

// What a pixel has accumulated so far.
struct Blend {
    float3 color;
    float remaining;   // how much of what lies behind still shows through
    uint front;        // the last splat blended while more than half still showed through
    uint last;         // the last splat blended
    float depth;       // depth of the splat blended last
    float error;       // visible depth-order error: see SHOW_SORT_ERROR
};

// A splat's contribution to one pixel.
struct Fragment {
    float4 color;      // a = alpha at this pixel
    float depth;       // where the pixel's ray meets the splat's surface
    uint slot;
};

static inline void blendOver(thread Blend &blend, const Fragment f) {
    if (blend.remaining > 0.5) blend.front = f.slot;
    blend.last = f.slot;
    float weight = blend.remaining * f.color.a;
    if (TRACK_DEPTH) {
        // A splat nearer than the one before it was blended out of order.
        blend.error += weight * max(blend.depth - f.depth, 0.0);
        blend.depth = f.depth;
    }
    blend.color += weight * f.color.rgb;
    blend.remaining *= 1.0 - f.color.a;
}

// Per pixel: blends the splats in its tile front to back, and stops as soon
// as the pixel is opaque. That early exit is what the hardware rasteriser
// cannot do for blended geometry.
//
// A tile's list is in order of the splats' centres, which is not always the
// order in which a given pixel's ray meets them: big or slanted splats that
// overlap can be the other way round, and as the camera turns their order
// flips, which shows as popping. With the window, the pixel holds back four
// splats, sorted, and each new one pushes out whichever is nearest along the
// pixel's own ray, so nearby splats are blended in their exact order (a
// small k-buffer, as StopThePop evaluates). The four are kept as vectors,
// one per attribute, so that inserting is a few selects with no memory
// traffic.
//
// The surface a pixel shows is taken to be the splat that carries it past
// half opacity. Its depth and normal are what the depth and normal views
// draw and what the G-buffer textures receive; a pixel that never gets that
// far has no surface (infinite depth, zero normal).
//
// For occlusion culling, each thread group is one OCCLUSION_BLOCK-sized block
// of pixels, and it records the depth by which every one of its pixels had
// become opaque: the farthest centre of any splat at which one of them
// stopped blending, or infinity if any never did. Nothing farther than that
// can show anywhere in the block.
kernel void rasterTiles(uint2 pixel [[thread_position_in_grid]],
                        uint2 block [[threadgroup_position_in_grid]],
                        uint local [[thread_index_in_threadgroup]],
                        device uint *occlusion [[buffer(6)]],
                        texture2d<float, access::write> target [[texture(0)]],
                        texture2d<float, access::write> depthTarget [[texture(1)]],
                        texture2d<float, access::write> normalTarget [[texture(2)]],
                        texture2d<uint, access::write> idTarget [[texture(3)]],
                        texture2d<float, access::write> glassTarget [[texture(4)]],
                        const device Surface *surfaces [[buffer(5)]],
                        const device Projected *projected [[buffer(0)]],
                        const device uint *entrySlots [[buffer(1)]],
                        const device uint *ranges [[buffer(2)]],
                        constant Uniforms &u [[buffer(3)]],
                        const device TileGrid &grid [[buffer(4)]],
                        const device RayGaussian *rays [[buffer(7)]]) {
    threadgroup atomic_uint opaqueBy;      // a depth, as the bits of a float: for positive floats the order is the same
    if (WRITE_OCCLUSION) {
        if (local == 0) atomic_store_explicit(&opaqueBy, 0, memory_order_relaxed);
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
    uint2 range = uint2(0);
    if (u.count > 0) {             // otherwise nothing is loaded and the buffers are placeholders
        uint tile = (pixel.y / grid.size) * TILE_SIDE + pixel.x / grid.size;
        range = uint2(ranges[2 * tile], ranges[2 * tile + 1]);
    }
    // The pixel's sample point, relative to the viewport centre, y up.
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * u.viewport.x,
                          0.5 * u.viewport.y - float(pixel.y) - 0.5);
    Blend blend = { float3(0), 1.0, 0u, 0u, 0.0, 0.0 };
    // The pixel's ray in view space, for splats evaluated along it.
    float3 rayDirection = float3((point - u.shift) / float2(u.focal * u.stretch, u.focal), -1.0);

    // The window: always full, nearest first in x. It starts out holding
    // empty fragments nearer than anything, which blend as nothing when
    // pushed out.
    // With top-k blending the same registers hold the nearest surfaces
    // found so far, nearest first, and start out empty.
    float4 heldDepth = float4(TOP_K ? INFINITY : -1e30);
    bool more = false;      // top-k: surfaces lie beyond the ones kept
    float4 heldR = float4(0), heldG = float4(0), heldB = float4(0), heldA = float4(0);
    uint4 heldSlot = uint4(0);

    // With the depth test: the nearest surface found so far at this pixel.
    Fragment nearest = { float4(0), INFINITY, 0u };
    // Glass in front of what the pixel shows: its tint and thickness.
    float3 glassTint = float3(0);      // summed, weighted by alpha
    float glassThickness = 0.0;

    uint walked = 0;        // list entries this pixel looked at, for SHOW_WALK
    for (uint i = range.x; i < range.y; i++) {
        walked++;
        uint slot = entrySlots[i];
        Projected p = projected[slot];
        float2 d = point - p.centre;
        float r2 = footprintR2(p, d);
        if (RAY_SPACE) {
            // The Gaussian at its densest along the ray: with P its inverse
            // covariance and c its centre, the ray t d comes nearest (in P's
            // measure) at t = d.Pc / d.Pd, where the squared distance is
            // c.Pc - (d.Pc)^2 / d.Pd. That is exact however wide the view
            // and however the splat is turned, where the screen ellipse is a
            // linear approximation; for a flat splat it is the point where
            // the ray meets its plane.
            RayGaussian g = rays[slot];
            float3 c = g.centre.xyz;
            float3x3 P = float3x3(float3(g.centre.w, g.inverse.x, g.inverse.y),
                                  float3(g.inverse.x, g.inverse.z, g.inverse.w),
                                  float3(g.inverse.y, g.inverse.w, g.last.x));
            float3 Pd = P * rayDirection;
            float dPd = dot(rayDirection, Pd), dPc = dot(c, Pd);
            // Halved: exp(-r^2) here is exp(-1/2 m) for the Mahalanobis distance m.
            r2 = 0.5 * max(dot(c, P * c) - dPc * dPc / max(dPd, 1e-30), 0.0);
        }
        if (r2 > p.cut) continue;
        if (SQUARE_SPLATS) {
            // Take the ellipse apart into its axes and measure along each
            // separately: r^2 becomes the larger of the two terms that an
            // ellipse adds, which is constant on rectangles. A round splat
            // has no axes of its own and comes out square to the screen.
            float a = p.conic.x, b = p.conic.y, c = p.conic.z;
            float mid = 0.5 * (a + c), spread = length(float2(0.5 * (a - c), b));
            float2 e = float2(b, mid + spread - a);
            e = dot(e, e) > 1e-12 * mid * mid ? normalize(e) : float2(1, 0);
            float along = dot(d, e), across = dot(d, float2(-e.y, e.x));
            r2 = shapeR2(float2(sqrt(mid + spread) * along, sqrt(max(mid - spread, 0.0)) * across), u.shape);
            if (2.0 * r2 > p.cut) continue;
        }
        // Coverage edges: solid where the Gaussian is above about a quarter,
        // gone below a sixth, with a short smooth ramp between, which keeps
        // surfaces hard-edged without the rim aliasing of a crisp disc.
        float falloff = HARD_EDGES ? (COVERAGE_EDGES ? smoothstep(0.16, 0.30, exp(-r2)) : saturate((HARD_EDGE + HARD_BAND - r2) / (2.0 * HARD_BAND))) : kernelFalloff(r2, u.flags);
        if (GLASS && float(p.color.a) < 0.0) {
            // A glass splat is not blended: it tints what lies behind it and
            // adds to how thick the glass is here, which the glass pass then
            // bends the view by.
            float a = saturate(-float(p.color.a) * falloff);
            glassTint += a * float3(p.color.rgb);
            glassThickness += a;
            continue;
        }
        Fragment f = { float4(float3(p.color.rgb), float(p.color.a) * falloff), 0.0, slot };
        if (DETAIL_TILES) {
            // Where the pixel lies on the splat, along its own axes and
            // scaled so that the ellipse is the unit circle; the tile spans
            // the drawn disc, out to where a hard edge ends.
            float a = p.conic.x, b = p.conic.y, c = p.conic.z;
            float mid = 0.5 * (a + c), spread = length(float2(0.5 * (a - c), b));
            float2 e = float2(b, mid + spread - a);
            e = dot(e, e) > 1e-12 * mid * mid ? normalize(e) : float2(1, 0);
            float2 local = float2(sqrt(mid + spread) * dot(d, e), sqrt(max(mid - spread, 0.0)) * dot(d, float2(-e.y, e.x)));
            int2 cell = clamp(int2(floor((local / sqrt(HARD_EDGE) * 0.5 + 0.5) * 4.0)), int2(0), int2(3));
            float mark = float(detailTiles[surfaces[slot].detail][cell.y * 4 + cell.x]);
            f.color.rgb = saturate(f.color.rgb * (1.0 + u.detailStrength * mark));
        }
        if (TOP_K) {
            // Blend only the pixel's k nearest surfaces, ordered by where
            // each meets the pixel's own ray. Like the depth test, this does
            // not depend on the order of centres, so overlapping splats do
            // not swap places as the camera turns; unlike it, each surface
            // comes in with its own alpha, so where two cross, one fades
            // into the other instead of cutting it off. Faint fringes are
            // left out, or they would use up the k places.
            if (f.color.a < TOP_K_ALPHA) continue;
            float3 plane = float3(surfaces[slot].plane);
            float centreDepth = planeDepth(plane, float3(p.centre, 1), u);
            float farthest = u.topK >= 4 ? heldDepth.w : u.topK == 3 ? heldDepth.z : u.topK == 2 ? heldDepth.y : heldDepth.x;
            // Nothing later can be among the k nearest once centres are
            // farther than the k-th by more than a surface strays from its centre.
            if (centreDepth - u.reach > farthest) { more = true; break; }
            f.depth = clamp(planeDepth(plane, float3(point, 1), u), centreDepth - u.reach, centreDepth + u.reach);
            if (f.depth >= farthest) { more = true; continue; }
            if (farthest < INFINITY) more = true;       // the k-th is pushed out
            // Each place keeps what it has if that is nearer than the
            // newcomer, takes the newcomer if the place before it kept
            // its own, and otherwise takes what the place before it had.
            bool4 keep = heldDepth < f.depth;
            bool4 here = bool4(true, keep.xyz);
            heldDepth = select(select(float4(0, heldDepth.xyz), float4(f.depth), here), heldDepth, keep);
            heldR = select(select(float4(0, heldR.xyz), float4(f.color.r), here), heldR, keep);
            heldG = select(select(float4(0, heldG.xyz), float4(f.color.g), here), heldG, keep);
            heldB = select(select(float4(0, heldB.xyz), float4(f.color.b), here), heldB, keep);
            heldA = select(select(float4(0, heldA.xyz), float4(f.color.a), here), heldA, keep);
            heldSlot = select(select(uint4(0, heldSlot.xyz), uint4(f.slot), here), heldSlot, keep);
            continue;
        }
        if (OWNER_TAKES_ALL) {
            // No blending: the first splat that is at least half opaque, and
            // whose disc (the same disc hard edges draw) covers the pixel,
            // is the pixel, whole. One colour per pixel, straight from one
            // splat, and the walk ends there.
            if (float(p.color.a) < 0.5 || r2 > HARD_EDGE) continue;
            f.color.a = 1.0;
            if (DEPTH_TEST) {
                // The list is in order of the splats' centres, but where
                // discs overlap, which is in front at this pixel depends on
                // where each one's surface meets this pixel's ray: a tilted
                // disc can be nearer here than one whose centre is nearer.
                // Going by centres, the winner among overlapping discs
                // changes as the camera turns, and a surface built of
                // overlapping discs of different colours changes its
                // pattern. Going by the ray, discs divide along the lines
                // where they cross, which are fixed in the scene.
                float3 plane = float3(surfaces[slot].plane);
                float centreDepth = planeDepth(plane, float3(p.centre, 1), u);
                // No later splat can be nearer once centres are farther than
                // the nearest surface by more than a surface strays from its centre.
                if (centreDepth - u.reach > nearest.depth) break;
                float depth = clamp(planeDepth(plane, float3(point, 1), u), centreDepth - u.reach, centreDepth + u.reach);
                if (depth < nearest.depth) { nearest = f; nearest.depth = depth; }
                continue;
            }
            blendOver(blend, f);
            break;
        }
        if (TRACK_DEPTH) f.depth = planeDepth(float3(surfaces[slot].plane), float3(point, 1), u);
        if (USE_WINDOW && !TOP_K && f.depth > heldDepth.x) {
            // The window's nearest goes next and the newcomer takes its
            // place in order: each position gets the fragment after it if
            // that one is nearer than the newcomer, otherwise the newcomer
            // if the position before it moved up, otherwise what it had.
            Fragment next = { float4(heldR.x, heldG.x, heldB.x, heldA.x), heldDepth.x, heldSlot.x };
            float4 after = float4(heldDepth.yzw, INFINITY);
            bool4 up = after < f.depth;
            bool4 here = bool4(true, up.xyz);
            heldDepth = select(select(heldDepth, float4(f.depth), here), after, up);
            heldR = select(select(heldR, float4(f.color.r), here), float4(heldR.yzw, 0), up);
            heldG = select(select(heldG, float4(f.color.g), here), float4(heldG.yzw, 0), up);
            heldB = select(select(heldB, float4(f.color.b), here), float4(heldB.yzw, 0), up);
            heldA = select(select(heldA, float4(f.color.a), here), float4(heldA.yzw, 0), up);
            heldSlot = select(select(heldSlot, uint4(f.slot), here), uint4(heldSlot.yzw, 0), up);
            f = next;
        }
        blendOver(blend, f);
        if (blend.remaining < 1.0 / 255.0) break;
    }
    if (DEPTH_TEST && nearest.depth < INFINITY) blendOver(blend, nearest);
    if (TOP_K) {
        for (uint k = 0; k < min(u.topK, 4u); k++) {
            if (heldDepth[k] == INFINITY) break;
            blendOver(blend, Fragment { float4(heldR[k], heldG[k], heldB[k], heldA[k]), heldDepth[k], heldSlot[k] });
        }
        // Where more surfaces lay behind, the pixel is inside the model:
        // what the k let through would have been covered by them, not by
        // the background, so the k share the pixel between them.
        if (more && blend.remaining < 1.0) {
            blend.color /= 1.0 - blend.remaining;
            blend.remaining = 0.0;
        }
    }
    if (USE_WINDOW && !TOP_K) {
        for (uint k = 0; k < 4; k++) {
            if (blend.remaining < 1.0 / 255.0) break;
            blendOver(blend, Fragment { float4(heldR[k], heldG[k], heldB[k], heldA[k]), heldDepth[k], heldSlot[k] });
        }
    }

    if (WRITE_OCCLUSION) {
        // The depth that counts is that of the last splat's centre: centres
        // are what the lists are sorted by, so a splat whose centre is
        // farther comes later in the list and is never reached here.
        float closed = INFINITY;
        if (blend.remaining < 1.0 / 255.0) {
            closed = planeDepth(float3(surfaces[blend.last].plane), float3(projected[blend.last].centre, 1), u);
        }
        atomic_fetch_max_explicit(&opaqueBy, as_type<uint>(closed), memory_order_relaxed);
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (local == 0) {
            occlusion[block.y * u.blocks.x + block.x] = atomic_load_explicit(&opaqueBy, memory_order_relaxed);
        }
    }

    float3 color = blend.color + blend.remaining * u.background.rgb;
    // The depth-order error, as a share of the scene's depth range.
    float error = blend.error / (u.depthFar - u.depthNear);
    if (u.show != SHOW_COLOR || (u.flags & (FLAG_GBUFFER | FLAG_IDS))) {
        bool solid = blend.remaining < 0.5;
        float depth = INFINITY;
        float3 normal = float3(0);
        if (solid) {
            Surface surface = surfaces[blend.front];
            depth = planeDepth(float3(surface.plane), float3(point, 1), u);
            normal = unpackNormal(surface.normal);
        }
        if (u.flags & FLAG_IDS) {
            // Which splat of which instance the pixel shows; instance 0 is none.
            idTarget.write(solid ? uint4(surfaces[blend.front].splat, surfaces[blend.front].instance + 1, as_type<uint>(depth), 0) : uint4(0), pixel);
        }
        if (u.flags & FLAG_GBUFFER) {
            // Measuring sort error borrows the depth texture for the raw figure.
            depthTarget.write(float4(TRACK_DEPTH && u.show == SHOW_SORT_ERROR ? error : u.show == SHOW_WALK ? float(walked) : depth), pixel);
            normalTarget.write(float4(normal, solid ? 1 : 0), pixel);
        }
        if (TRACK_DEPTH && u.show == SHOW_SORT_ERROR) {
            // The image, dimmed, with the error over it: red from 0.01% of
            // the depth range, through yellow at 0.1%, to white at 1%.
            float level = saturate((log10(max(error, 1e-9)) + 4.0) / 2.0);
            float3 heat = level < 0.5 ? mix(float3(1, 0, 0), float3(1, 1, 0), level * 2.0)
                                      : mix(float3(1, 1, 0), float3(1), level * 2.0 - 1.0);
            color = error > 1e-4 ? heat : color * 0.35;
        } else if (solid && u.show == SHOW_DEPTH) {
            color = float3(1.0 - 0.9 * saturate((depth - u.depthNear) / (u.depthFar - u.depthNear)));
        } else if (solid && u.show == SHOW_NORMALS) {
            color = normal * 0.5 + 0.5;
        } else if (u.show == SHOW_WALK) {
            // Entries walked, on a log scale: black at 1, white at 4096.
            color = float3(saturate(log2(float(max(walked, 1u))) / 12.0));
        } else if (u.show != SHOW_COLOR) {
            color = u.background.rgb;
        }
    }
    if (GLASS) glassTarget.write(float4(glassThickness > 0.0 ? glassTint / glassThickness : float3(1), glassThickness), pixel);
    target.write(float4(color, (u.flags & FLAG_COVERAGE) ? 1.0 - blend.remaining : 1.0), pixel);
}

// MARK: The art grid
//
// For a pixel-art look the scene is drawn on a grid several times coarser
// than the target and enlarged without smoothing. Everything above works at
// the grid's resolution; this last step puts it on screen.

// Must match `PresentUniforms` in PixelArt.swift.
struct Present {
    float2 targetSize;
    float2 artSize;      // the grid, which has a spare pixel all round
    float2 shift;        // art pixels the image is slid by, for sub-pixel camera moves
    float pixelSize;     // target pixels per art pixel, down
    float aspect;        // and how many times as wide as tall an art pixel is
};

#define PALETTE_MAX 64u    // must match PixelArtOptions.mostColors

// Must match `StyliseUniforms` in PixelArt.swift.
struct Stylise {
    uint2 size;          // the art grid
    uint paletteCount;   // 0 for no palette
    float dither;        // 0 to 1: how wide a band between two palette colours is mixed by the pattern
    float chromaWeight;  // how much colourfulness counts when matching, against lightness
    float lightnessScale;    // lightness is put through scale * L + offset before matching
    float lightnessOffset;
    uint outlines;       // bit 0: draw outlines; bit 1: draw creases; bit 2: last frame's palette choices are usable
    int2 anchor;         // the art pixel a fixed point of the scene is pinned to; patterns are laid out from it
    int2 history;        // how far that pixel has moved since last frame
    float4 background;   // what shows where nothing is drawn
    float horizon;       // nothing farther off than this is outlined
    uint ditherPattern;  // DITHER_: which threshold pattern
    uint ditherSpace;    // SPACE_: what the pattern is fixed to
    float cell;          // in world, object and view space: the pattern's cell, in world units
    float focal;         // the art grid's focal length in pixels, and
    float2 shift;        // the shift it was drawn with, to find each pixel's ray
    float4x4 viewToWorld;
    float4x4 viewToSnapped;  // view space to the plane the view-space pattern is laid on
    uint match;          // MATCH_: how closeness to a palette colour is measured
    float previousFocal; // how the last frame was drawn, for surface history
    float2 previousSize;
    float2 previousShift;
    uint cycleStart;     // palette cycling: the first entry of the range that cycles,
    uint cycleLength;    // how many entries it has (0 for no cycling),
    uint cycleShift;     // and how far round they have turned
    float stretch;       // the grid's horizontal focal length over `focal`
    float ortho;         // orthographic projection: the depth points are projected as if at, 0 for perspective
    uint pairs;          // pair dithering: every 50% mix of two entries is a candidate too
    float padB, padC;
};

// With pair dithering a pixel's candidate is an entry or an even mix of two, coded a + 64 b (b = a for a single
// entry) as the chosen-entry textures store it, and matched at the midpoint of the two entries' match points.
static inline float candidateDistance(float3 at, uint code, const device PaletteEntry *palette, constant Stylise &s) {
    uint a = code & 63u, b = code >> 6;
    float3 d = at - 0.5 * (matchPoint(palette[a].lab.xyz, palette[a].day.rgb, s.match, s.chromaWeight) +
                           matchPoint(palette[b].lab.xyz, palette[b].day.rgb, s.match, s.chromaWeight));
    return dot(d, d);
}


#define DITHER_BAYER 0u
#define DITHER_BLUE 1u
#define DITHER_CHECKER 2u
#define DITHER_DIAGONAL 3u
#define DITHER_HALFTONE 4u
#define DITHER_ENGRAVING 5u
#define DITHER_STIPPLE 6u

#define SPACE_SCREEN 0u
#define SPACE_WORLD 1u
#define SPACE_OBJECT 2u
#define SPACE_VIEW 3u

// Per instance, for patterns fixed to an object. Must match `DitherInstance` in Renderer.swift.
struct DitherInstance {
    float4x4 viewToObject;
    float cell;          // the pattern's cell in the object's own units
    float pad0, pad1, pad2;
};

// The threshold a pattern gives at a cell, 0 to 1. `along` is the direction
// engraving lines run in at the pixel.
static inline float patternThreshold(int2 c, uint pattern, const device ushort *blue, float2 along) {
    switch (pattern) {
    case DITHER_BLUE: {
        uint2 at = uint2(c & int(BLUE_SIDE - 1));
        return (float(blue[at.y * BLUE_SIDE + at.x]) + 0.5) / float(BLUE_SIDE * BLUE_SIDE);
    }
    // Stipple: blue noise in clusters of two by two, so the dots read as
    // dots of ink rather than a fine grain.
    case DITHER_STIPPLE: {
        uint2 at = uint2((c >> 1) & int(BLUE_SIDE - 1));
        return (float(blue[at.y * BLUE_SIDE + at.x]) + 0.5) / float(BLUE_SIDE * BLUE_SIDE);
    }
    case DITHER_CHECKER: return ((c.x + c.y) & 1) ? 0.75 : 0.25;
    // Lines on the diagonal that thicken as the tone moves towards the second colour.
    case DITHER_DIAGONAL: return (float((c.x + c.y) & 3) + 0.5) / 4.0;
    // A halftone screen at 45 degrees: dots that grow from the centre of
    // each cell, as in print.
    case DITHER_HALFTONE: {
        float2 p = float2(c) + 0.5;
        float2 q = float2(p.x + p.y, p.x - p.y) / (4.0 * 1.41421356);
        return saturate(length(fract(q) - 0.5) / 0.70710678);
    }
    // Engraving: parallel lines whose width follows the tone, turned to run
    // across the form (along the surface's tilt), as an engraver cuts.
    case DITHER_ENGRAVING: {
        float2 p = float2(c) + 0.5;
        return abs(fract(dot(p, along) / 3.0) - 0.5) * 2.0;
    }
    default: return bayer(uint2(c & 3));
    }
}

// A cell of a 3D lattice, folded onto the 2D pattern so that the six
// neighbours of a cell land on different pattern cells.
static inline int2 latticeCell(float3 p, float cell) {
    int3 i = int3(floor(p / cell));
    return int2(i.x + 3 * i.y + 2 * i.z, 2 * i.x + i.y + 3 * i.z);
}

// A neighbour is behind a pixel if it is this much farther, as a share of the
// pixel's depth, and a crease is where normals differ by more than this.
#define OUTLINE_DEPTH_STEP 0.08
#define OUTLINE_CREASE_COSINE 0.55
#define PART_BEND 0.012
// Last frame's palette entry is kept while its (squared) distance is within
// this factor of the nearest entry's.
#define HYSTERESIS 1.7

// Per art pixel: the finishing touches that work on whole pixels. With a
// palette, the pixel becomes the palette colour nearest to it in OKLab, or
// by the dither pattern the second nearest, so that a colour between two
// entries comes out as a mix of both.
kernel void styliseArt(uint2 pixel [[thread_position_in_grid]],
                       texture2d<float, access::read> raw [[texture(0)]],
                       texture2d<float, access::write> styled [[texture(1)]],
                       texture2d<float, access::read> depths [[texture(2)]],
                       texture2d<float, access::read> normals [[texture(3)]],
                       texture2d<uint, access::read> chosenBefore [[texture(4)]],
                       texture2d<uint, access::write> chosen [[texture(5)]],
                       texture2d<uint, access::read> ids [[texture(6)]],
                       texture2d<uint, access::read> idsBefore [[texture(7)]],
                       const device PaletteEntry *palette [[buffer(0)]],
                       constant Stylise &s [[buffer(1)]],
                       const device DitherInstance *ditherInstances [[buffer(2)]],
                       const device ushort *blueNoise [[buffer(3)]],
                       const device float4x4 *historyInstances [[buffer(4)]]) {
    if (pixel.x >= s.size.x || pixel.y >= s.size.y) return;
    float3 color = saturate(raw.read(pixel).rgb);
    if (s.outlines != 0) {
        // Outlines belong to the nearer surface, so they are drawn on its
        // own pixels: a pixel is on an outline if one of its four neighbours
        // shows nothing, or something well behind it. Failing that, it is on
        // a crease if a neighbour on the same surface faces a very different
        // way. Either darkens the pixel's own colour, so lines take on the
        // colour of what they outline instead of being black.
        float4 normal = normals.read(pixel);
        if (normal.w > 0.0) {
            float depth = depths.read(pixel).r;
            bool edge = false, crease = false;
            const int2 around[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
            for (uint i = 0; i < 4; i++) {
                int2 at = int2(pixel) + around[i];
                if (any(at < 0) || any(at >= int2(s.size))) continue;
                float4 other = normals.read(uint2(at));
                float beyond = depths.read(uint2(at)).r;
                if ((other.w == 0.0 || beyond > depth * (1.0 + OUTLINE_DEPTH_STEP)) && depth < s.horizon) edge = true;
                else if (beyond > depth * (1.0 - OUTLINE_DEPTH_STEP) && dot(other.xyz, normal.xyz) < OUTLINE_CREASE_COSINE) crease = true;
            }
            if (edge && (s.outlines & 1u)) color *= 0.4;
            else if (crease && (s.outlines & 2u)) color *= 0.72;
            else if ((s.outlines & 16u) && !edge) {
                // Part lines: where the depth bends, along x or y, the pixel
                // is on a line between two parts of a form. The second
                // difference of depth is nothing on any plane, a floor
                // running away from the camera included, so only real folds
                // and steps show. The side facing up and left, towards the
                // light as pixel artists place it, gets a lighter line, the
                // other a darker one.
                const int2 axes[2] = { int2(1, 0), int2(0, 1) };
                for (uint i = 0; i < 2; i++) {
                    int2 a = int2(pixel) + axes[i], b = int2(pixel) - axes[i];
                    if (any(b < 0) || any(a >= int2(s.size))) continue;
                    if (normals.read(uint2(a)).w == 0.0 || normals.read(uint2(b)).w == 0.0) continue;
                    float after = depths.read(uint2(a)).r, before = depths.read(uint2(b)).r;
                    if (abs(after + before - 2.0 * depth) > PART_BEND * depth) {
                        color *= abs(after - depth) > abs(depth - before) ? 1.25 : 0.75;
                        break;
                    }
                }
            }
        }
    }
    if (s.paletteCount > 0) {
        // A palette that is a single ramp (four greens, say) cannot match
        // hues, so for one the image's lightness is stretched over the ramp
        // and colourfulness is ignored.
        float3 lab = oklab(color);
        lab.x = lab.x * s.lightnessScale + s.lightnessOffset;
        float3 at = matchPoint(lab, color, s.match, s.chromaWeight);
        uint best = 0, second = 0;
        float nearest = INFINITY, next = INFINITY;
        for (uint i = 0; i < s.paletteCount; i++) {
            float3 d = at - matchPoint(palette[i].lab.xyz, palette[i].day.rgb, s.match, s.chromaWeight);
            float distance = dot(d, d);
            if (distance < nearest) {
                next = nearest; second = best;
                nearest = distance; best = i;
            } else if (distance < next) {
                next = distance; second = i;
            }
        }
        // Pair dithering: besides each entry, each 50% checkerboard of two entries is a colour of its own, matched
        // at the midpoint of the two. Then every pair can be reached, each from its own colour, instead of only
        // the pairs that happen to be nearest neighbours; and a pixel is always either one entry or an even mix.
        uint partner = best;
        if (s.pairs != 0u) {
            for (uint i = 0; i < s.paletteCount; i++) {
                for (uint j = i + 1; j < s.paletteCount; j++) {
                    float distance = candidateDistance(at, i + 64u * j, palette, s);
                    if (distance < nearest) { nearest = distance; best = i; partner = j; }
                }
            }
        }
        // Pairs lie closer together than entries, and the colours meant for them are exact, so they hold on less.
        float holdScale = s.pairs != 0u ? 1.2 : HYSTERESIS, holdSlack = s.pairs != 0u ? 2e-6 : 2e-5;
        uint code = best + 64u * partner;
        // Hysteresis: a pixel whose colour lies near the boundary between
        // two entries would flip between them from frame to frame as the
        // picture shifts by a hair. If the entry this bit of the scene had
        // last frame is still nearly as close as the nearest, it keeps it.
        // Not where nothing is drawn: under a fixed palette the background
        // is rarely exactly an entry, so whatever the model left behind as
        // it moved away would count as nearly as close, and stay for good.
        bool empty = all(abs(color - s.background.rgb) < 1.0 / 255.0);
        uint4 id = ids.read(pixel);
        if ((s.outlines & 8u) && !empty && id.g > 0) {
            // Surface history: where this bit of surface was in the last
            // frame, carried back through its instance's and the camera's
            // movement. Its colour there counts only if the same instance
            // was there, at the same depth: otherwise it has just come into view.
            float depth = as_type<float>(id.b);
            float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(s.size.x), 0.5 * float(s.size.y) - float(pixel.y) - 0.5) - s.shift;
            float3 then = (historyInstances[id.g - 1] * float4(point * (s.ortho > 0.0 ? s.ortho : depth) / float2(s.focal * s.stretch, s.focal), -depth, 1)).xyz;
            if (-then.z > 0.0) {
                float2 was = float2(s.previousFocal * s.stretch, s.previousFocal) * then.xy / (s.ortho > 0.0 ? s.ortho : -then.z) + s.previousShift;
                int2 from = int2(floor(float2(was.x + 0.5 * s.previousSize.x, 0.5 * s.previousSize.y - was.y)));
                if (all(from >= 0) && all(from < int2(s.previousSize))) {
                    uint4 old = idsBefore.read(uint2(from));
                    uint before = chosenBefore.read(uint2(from)).r;
                    if (old.g == id.g && abs(as_type<float>(old.b) / -then.z - 1.0) < 0.04 && (before & 63u) < s.paletteCount &&
                        (before >> 6) < s.paletteCount && before != code) {
                        float distance = candidateDistance(at, before, palette, s);
                        if (distance <= nearest * holdScale + holdSlack) {
                            second = best; next = nearest;
                            best = before & 63u; partner = before >> 6; nearest = distance;
                        }
                    }
                }
            }
        } else if ((s.outlines & 4u) && !empty) {
            int2 from = int2(pixel) - s.history;
            if (all(from >= 0) && all(from < int2(s.size))) {
                uint before = chosenBefore.read(uint2(from)).r;
                if ((before & 63u) < s.paletteCount && (before >> 6) < s.paletteCount && before != code) {
                    float distance = candidateDistance(at, before, palette, s);
                    if (distance <= nearest * holdScale + holdSlack) {
                        second = best; next = nearest;
                        best = before & 63u; partner = before >> 6; nearest = distance;
                    }
                }
            }
        }
        chosen.write(uint4(best + 64u * partner), pixel);
        // Dither between the two nearest entries. How far the pixel lies
        // from the nearest towards the second, 0 to a half, is how often the
        // second should show; the pattern decides which pixels those are.
        // A pixel that is on a palette colour is never disturbed. Lower
        // strengths narrow the band around the midpoint where mixing happens.
        // Empty background is left out: it is one flat colour, and should
        // become one palette colour, not a checkerboard of two.
        // With pair dithering the choice is already made: one entry, or an even mix of two.
        bool mixing = s.pairs != 0u ? partner != best : s.dither > 0.0 && s.paletteCount > 1;
        if (mixing && !empty) {
            float share = 0.5;
            if (s.pairs != 0u) {
                second = partner;
            } else {
                float3 from = matchPoint(palette[best].lab.xyz, palette[best].day.rgb, s.match, s.chromaWeight);
                float3 span = matchPoint(palette[second].lab.xyz, palette[second].day.rgb, s.match, s.chromaWeight) - from;
                float along = dot(at - from, span) / max(dot(span, span), 1e-9);
                share = 0.5 + (along - 0.5) / s.dither;
            }
            // The pattern is laid out from the scene's anchor, so that it
            // moves with the scene when the camera pans instead of the scene
            // sliding underneath it. Or it is fixed to the scene itself: to
            // a lattice in the world, or in each object (which then carries
            // its pattern as it moves), or to a plane facing the camera that
            // only turns in steps of 45 degrees. Then the pattern stays on
            // the surfaces as the camera moves, instead of the surfaces
            // sliding through it; but where the lattice is much finer than
            // an art pixel (far off, or seen edge-on) it would only alias
            // into noise, so there it fades away.
            int2 cell = int2(pixel) - s.anchor + 4096;
            float strength = 1.0;
            float depth = depths.read(pixel).r;
            if (s.ditherSpace != SPACE_SCREEN && depth < INFINITY) {
                float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(s.size.x), 0.5 * float(s.size.y) - float(pixel.y) - 0.5) - s.shift;
                float3 v = float3(point * (s.ortho > 0.0 ? s.ortho : depth) / float2(s.focal * s.stretch, s.focal), -depth);
                if (s.ditherSpace == SPACE_VIEW) {
                    float3 q = (s.viewToSnapped * float4(v, 1)).xyz;
                    cell = int2(floor(q.xy / s.cell));
                } else {
                    uint instance = s.ditherSpace == SPACE_OBJECT ? ids.read(pixel).g : 0u;
                    cell = instance > 0 ? latticeCell((ditherInstances[instance - 1].viewToObject * float4(v, 1)).xyz, ditherInstances[instance - 1].cell)
                                        : latticeCell((s.viewToWorld * float4(v, 1)).xyz, s.cell);
                }
                // The dither footprint: the long axis of an art pixel laid on
                // the surface, against the lattice's cell.
                float facing = max(abs(dot(normals.read(pixel).xyz, s.ortho > 0.0 ? float3(0, 0, -1) : normalize(v))), 0.15);
                float across = (s.ortho > 0.0 ? s.ortho : depth) / (s.focal * facing) / s.cell;
                strength = saturate(2.0 - across);
            }
            float3 surfaceNormal = normals.read(pixel).xyz;
            float2 lines = length(surfaceNormal.xy) > 0.05 ? normalize(float2(-surfaceNormal.y, -surfaceNormal.x)) : float2(0.70710678);
            if (share > 0.5 + (patternThreshold(cell, s.ditherPattern, blueNoise, lines) - 0.5) * strength) best = second;
        }
        // Palette cycling: the entries of a range show each other's colours
        // in turn, so that water flows and fire flickers with no pixel
        // changing which entry it is.
        uint shown = best;
        if (s.cycleLength > 1 && best >= s.cycleStart && best < s.cycleStart + s.cycleLength) {
            shown = s.cycleStart + (best - s.cycleStart + s.cycleShift) % s.cycleLength;
        }
        color = palette[shown].rgb.rgb;
    }
    styled.write(float4(color, 1), pixel);
}

// Per target pixel: the art pixel it falls in.
kernel void presentArt(uint2 pixel [[thread_position_in_grid]],
                       texture2d<float, access::read> art [[texture(0)]],
                       texture2d<float, access::write> target [[texture(1)]],
                       constant Present &p [[buffer(0)]]) {
    if (pixel.x >= uint(p.targetSize.x) || pixel.y >= uint(p.targetSize.y)) return;
    float2 at = (float2(pixel) + 0.5 - 0.5 * p.targetSize) / (p.pixelSize * float2(p.aspect, 1.0)) + 0.5 * p.artSize - p.shift;
    int2 texel = clamp(int2(floor(at)), int2(0), int2(p.artSize) - 1);
    target.write(art.read(uint2(texel)), pixel);
}

// MARK: Radix sort
//
// A stable least-significant-digit radix sort of (key, value) pairs, 8 bits
// per pass. A value is two words: here, a tile-list entry. Every element gets its own GPU thread. Threads work in groups of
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
                        const device uint2 *valuesIn [[buffer(1)]],
                        device uint *keysOut [[buffer(2)]],
                        device uint2 *valuesOut [[buffer(3)]],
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
