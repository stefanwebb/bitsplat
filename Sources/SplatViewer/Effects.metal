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
//
// Every thread keeps the energy of its own few cells, and whether each is
// taken, to itself: no other thread reads them, and a thread group has only
// 32 KB to share, half of that under Metal's shader validation, which the
// energies alone would fill.

#define BLUE_CELLS (BLUE_SIDE * BLUE_SIDE)
#define BLUE_THREADS 1024u
#define BLUE_PER_THREAD (BLUE_CELLS / BLUE_THREADS)

kernel void blueNoiseRanks(uint local [[thread_index_in_threadgroup]],
                           uint lane [[thread_index_in_simdgroup]],
                           uint simd [[simdgroup_index_in_threadgroup]],
                           device ushort *ranks [[buffer(0)]]) {
    float energy[BLUE_PER_THREAD];
    bool taken[BLUE_PER_THREAD];
    threadgroup float groupBest[32];
    threadgroup uint groupCell[32];
    threadgroup uint chosen;
    for (uint k = 0; k < BLUE_PER_THREAD; k++) {
        uint cell = local * BLUE_PER_THREAD + k;
        energy[k] = hash01(cell * 2654435761u + 12345u) * 1e-3;   // breaks ties without a pattern
        taken[k] = false;
    }
    const float spread = 1.0 / (2.0 * 1.9 * 1.9);
    for (uint rank = 0; rank < BLUE_CELLS; rank++) {
        float least = INFINITY;
        uint cell = 0xffffffffu;
        for (uint k = 0; k < BLUE_PER_THREAD; k++) {
            if (!taken[k] && energy[k] < least) { least = energy[k]; cell = local * BLUE_PER_THREAD + k; }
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
                ranks[which] = ushort(rank);
            }
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        int2 at = int2(chosen % BLUE_SIDE, chosen / BLUE_SIDE);
        for (uint k = 0; k < BLUE_PER_THREAD; k++) {
            uint c = local * BLUE_PER_THREAD + k;
            if (c == chosen) taken[k] = true;
            int2 d = abs(int2(c % BLUE_SIDE, c / BLUE_SIDE) - at);
            d = min(d, int2(BLUE_SIDE) - d);
            energy[k] += exp(-float(d.x * d.x + d.y * d.y) * spread);
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
}

// MARK: Holes and stray pixels

// Per art pixel, before the palette: fills pinholes. A pixel that shows
// nothing, or something well behind both of two opposite neighbours that lie
// on one surface, is a gap between splats rather than something seen
// through the model; it takes the colour, depth and normal of the nearer of
// the two.
kernel void fillHoles(uint2 pixel [[thread_position_in_grid]],
                      texture2d<float, access::read> color [[texture(0)]],
                      texture2d<float, access::read> depth [[texture(1)]],
                      texture2d<float, access::read> normal [[texture(2)]],
                      texture2d<float, access::write> outColor [[texture(3)]],
                      texture2d<float, access::write> outDepth [[texture(4)]],
                      texture2d<float, access::write> outNormal [[texture(5)]],
                      constant uint2 &size [[buffer(0)]]) {
    if (pixel.x >= size.x || pixel.y >= size.y) return;
    float4 c = color.read(pixel), n = normal.read(pixel);
    float d = depth.read(pixel).r;
    const int2 pairs[4] = { int2(1, 0), int2(0, 1), int2(1, 1), int2(1, -1) };
    float bestDepth = INFINITY;
    uint2 from = pixel;
    for (uint i = 0; i < 4; i++) {
        int2 a = int2(pixel) + pairs[i], b = int2(pixel) - pairs[i];
        if (any(a < 0) || any(b < 0) || any(a >= int2(size)) || any(b >= int2(size))) continue;
        if (normal.read(uint2(a)).w == 0.0 || normal.read(uint2(b)).w == 0.0) continue;
        float da = depth.read(uint2(a)).r, db = depth.read(uint2(b)).r;
        if (abs(da - db) > 0.1 * min(da, db)) continue;
        if (n.w > 0.0 && d < 1.1 * max(da, db)) continue;
        float nearer = min(da, db);
        if (nearer < bestDepth) { bestDepth = nearer; from = uint2(da <= db ? a : b); }
    }
    if (bestDepth < INFINITY) {
        c = color.read(from); n = normal.read(from); d = depth.read(from).r;
    }
    outColor.write(c, pixel);
    outDepth.write(float4(d), pixel);
    outNormal.write(n, pixel);
}

// Per art pixel, before the palette: a lone pixel clearly unlike all four of
// its neighbours, three or more of which look alike, takes their colour.
// Before the palette, so that dither patterns, whose dots are lone by
// design, are made afterwards and left alone.
kernel void cleanPixels(uint2 pixel [[thread_position_in_grid]],
                        texture2d<float, access::read> image [[texture(0)]],
                        texture2d<float, access::write> cleaned [[texture(1)]],
                        constant uint2 &size [[buffer(0)]]) {
    if (pixel.x >= size.x || pixel.y >= size.y) return;
    float4 c = image.read(pixel);
    if (pixel.x == 0 || pixel.y == 0 || pixel.x + 1 >= size.x || pixel.y + 1 >= size.y) { cleaned.write(c, pixel); return; }
    float3 around[4] = { image.read(pixel + uint2(1, 0)).rgb, image.read(pixel - uint2(1, 0)).rgb,
                         image.read(pixel + uint2(0, 1)).rgb, image.read(pixel - uint2(0, 1)).rgb };
    float3 lab = oklab(saturate(c.rgb));
    float3 labs[4];
    bool lone = true;
    for (uint i = 0; i < 4; i++) {
        labs[i] = oklab(saturate(around[i]));
        lone = lone && distance(labs[i], lab) > 0.08;
    }
    if (lone) {
        for (uint i = 0; i < 4; i++) {
            uint agree = 0;
            float3 sum = float3(0);
            for (uint j = 0; j < 4; j++) {
                if (distance(labs[j], labs[i]) <= 0.03) { agree++; sum += around[j]; }
            }
            if (agree >= 3) { c.rgb = sum / float(agree); break; }
        }
    }
    cleaned.write(c, pixel);
}

// MARK: Supersampled edges
//
// With supersampling the scene is drawn at twice the art grid's resolution
// and each art pixel is resolved from its 2 x 2 samples. Inside a surface
// (all four covered) its colour is their average, which the palette and
// dithering then work on as usual. At an edge, with a palette, the covered
// samples vote: each is given its nearest palette entry and the most common
// one wins, so an edge pixel takes a colour the surface really has instead
// of a blend that matches some unrelated entry. Three covered samples give
// the winner; two give an ink tone, the winner darkened and drawn a little
// towards the background, as a pixel artist anti-aliases an edge by hand;
// one leaves the pixel to the background.

// Must match `ResolveUniforms` in PixelArt.swift.
struct Resolve {
    uint2 size;              // the art grid
    uint paletteCount;       // 0 for no palette: edges are plain averages
    uint match;
    float chromaWeight;
    float lightnessScale;
    float lightnessOffset;
    float pad;
    float4 background;
};

kernel void resolveFine(uint2 pixel [[thread_position_in_grid]],
                        texture2d<float, access::read> fineColor [[texture(0)]],
                        texture2d<float, access::read> fineDepth [[texture(1)]],
                        texture2d<float, access::read> fineNormal [[texture(2)]],
                        texture2d<uint, access::read> fineIds [[texture(3)]],
                        texture2d<float, access::write> outColor [[texture(4)]],
                        texture2d<float, access::write> outDepth [[texture(5)]],
                        texture2d<float, access::write> outNormal [[texture(6)]],
                        texture2d<uint, access::write> outIds [[texture(7)]],
                        const device PaletteEntry *palette [[buffer(0)]],
                        constant Resolve &r [[buffer(1)]]) {
    if (pixel.x >= r.size.x || pixel.y >= r.size.y) return;
    float3 colors[4];
    float depths[4];
    float4 normals[4];
    uint covered = 0, nearest = 0;
    float3 sum = float3(0), coveredSum = float3(0);
    float alpha = 0.0;
    for (uint i = 0; i < 4; i++) {
        uint2 at = pixel * 2 + uint2(i & 1, i >> 1);
        float4 sample = fineColor.read(at);
        colors[i] = sample.rgb;
        alpha += 0.25 * sample.a;
        depths[i] = fineDepth.read(at).r;
        normals[i] = fineNormal.read(at);
        sum += colors[i];
        if (normals[i].w > 0.0) {
            coveredSum += colors[i];
            if (covered == 0 || depths[i] < depths[nearest]) nearest = i;
            covered++;
        }
    }
    uint2 front = pixel * 2 + uint2(nearest & 1, nearest >> 1);
    float3 color = sum * 0.25;
    bool surface = covered > 0;
    if (covered == 4) {
        color = coveredSum * 0.25;
    } else if (covered > 0 && r.paletteCount > 0) {
        uint labels[4];
        uint winner = 0, most = 0;
        for (uint i = 0; i < 4; i++) {
            labels[i] = normals[i].w > 0.0 ? nearestEntry(colors[i], palette, r.paletteCount, r.match, r.chromaWeight, r.lightnessScale, r.lightnessOffset) : 0xffffffffu;
        }
        for (uint i = 0; i < 4; i++) {
            if (labels[i] == 0xffffffffu) continue;
            uint votes = 0;
            for (uint j = 0; j < 4; j++) votes += labels[j] == labels[i] ? 1 : 0;
            // Ties go to the nearer sample's entry.
            if (votes > most || (votes == most && i == nearest)) { most = votes; winner = labels[i]; }
        }
        float3 body = palette[winner].day.rgb;
        if (covered >= 3) {
            color = body;
        } else if (covered == 2) {
            float3 ink = mix(r.background.rgb, body * 0.64, 0.65);
            color = palette[nearestEntry(ink, palette, r.paletteCount, r.match, r.chromaWeight, r.lightnessScale, r.lightnessOffset)].day.rgb;
        } else {
            color = r.background.rgb;
            surface = false;
        }
    }
    outColor.write(float4(color, alpha), pixel);
    outDepth.write(float4(surface ? depths[nearest] : INFINITY), pixel);
    outNormal.write(surface ? normals[nearest] : float4(0), pixel);
    outIds.write(surface ? fineIds.read(front) : uint4(0), pixel);
}

// MARK: Effects on the drawn scene
//
// These run on the art grid before the palette, on the scene's colour with
// its depth and normal. Must match `FinishUniforms` in Effects.swift.
struct Finish {
    float4x4 viewToWorld;
    float4 background;
    float4 light;          // xyz: towards the light in view space; w: ambient
    uint2 size;            // the art grid
    float focal;           // its focal length in pixels
    float time;            // the scene's clock, in seconds
    float2 shift;          // the shift it was drawn with
    float aoStrength;
    float aoRadius;
    float contactStrength;
    float contactReach;    // how far contact shadows march, as a share of the pixel's depth
    float4x4 viewToLight;  // to the sun's shadow map, as in the renderer's uniforms
    float4 fogColor;
    float fogDensity;      // per world unit, at the scene's foot
    float fogFalloff;      // the height over which it thins to a third
    float fogBase;         // the height of the scene's foot
    float fogBands;        // flat bands of fog, 0 for smooth
    float scatter;         // sunlight scattered by the haze
    float sceneRadius;
    uint shadowSize;       // 0 when there is no shadow map
    float shadowBias;
    float4 waterAbsorb;    // per world unit, per channel
    float4 waterTint;      // what deep water looks like
    float waterLevel;      // the height of the water plane in world space
    float waterRefraction; // art pixels the ripples bend the view under water by
    float waterFoam;       // depth of water over a surface, in scene radii, under which foam breaks
    float glassRefraction; // art pixels the steepest glass bends the view by
    uint glassStep;        // texels of the glass texture per art pixel: 1, or 2 when supersampling
    float glassDepthScale; // the glass map's depth units per world unit
    float bloom;           // how much the blurred bright parts add back
    float bloomThreshold;  // the level above which a colour blooms
    float bloomRadius;     // in art pixels
    float halation;        // red glow round bright edges
    float chromatic;       // how far red and blue are pulled apart
    float glitch;          // how often bands are knocked sideways
    float sortThreshold;   // pixel sorting: the brightness above which runs are sorted
    float letterbox;       // the aspect ratio letterbox bars bring the picture to, 0 for none
    float4 fadeColor;      // rgb, and in a, how far the picture has faded to it
    uint visionRepair;     // colour-vision deficiency to repair for: 1 protan, 2 deutan, 3 tritan, 0 none
    uint visionSimulate;   // and to show the picture as seen with
    uint lampCount;        // lamps, for their glow in the fog
    float stretch;         // the grid's horizontal focal length over `focal`: below 1 when art pixels are wider than tall
    float ortho;           // orthographic projection: the depth points are projected as if at, 0 for perspective
    float dofLens;         // depth of field: the lens's radius in world units
    float dofFocus;        // the depth in focus
    float dofMost;         // the widest any point is blurred to, in art pixels
    int2 patternOrigin;    // where the grid's corner is in the lattice its per-pixel noise is laid on: nowhere but the corner, unless the grid is part of a probe's face
};

// A lamp as the cull pass reads it (`Lamp` in Shaders.metal), in view space.
struct FogLamp {
    float4 position;
    float4 color;        // w: range
    float4 axis;
    float4 across;
    float4 up;
};

// The view-space point a pixel's surface lies at, from its depth.
static inline float3 viewPoint(uint2 pixel, float depth, constant Finish &f) {
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(f.size.x), 0.5 * float(f.size.y) - float(pixel.y) - 0.5) - f.shift;
    return float3(point * (f.ortho > 0.0 ? f.ortho : depth) / float2(f.focal * f.stretch, f.focal), -depth);
}

// The direction of a pixel's ray in view space.
static inline float3 viewRay(uint2 pixel, constant Finish &f) {
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(f.size.x), 0.5 * float(f.size.y) - float(pixel.y) - 0.5) - f.shift;
    if (f.ortho > 0.0) return float3(0, 0, -1);
    return normalize(float3(point / float2(f.focal * f.stretch, f.focal), -1.0));
}

// Where a pixel's ray starts in view space: the camera, or in an orthographic
// view the point of the camera's plane straight in front of the pixel.
static inline float3 viewOrigin(uint2 pixel, constant Finish &f) {
    if (f.ortho <= 0.0) return float3(0);
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(f.size.x), 0.5 * float(f.size.y) - float(pixel.y) - 0.5) - f.shift;
    return float3(point * f.ortho / float2(f.focal * f.stretch, f.focal), 0);
}

// The ray a perspective camera would have at the pixel. The sky is drawn
// along it in either projection: parallel rays would all see one point of it.
static inline float3 skyRay(uint2 pixel, constant Finish &f) {
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(f.size.x), 0.5 * float(f.size.y) - float(pixel.y) - 0.5) - f.shift;
    return normalize(float3(point / float2(f.focal * f.stretch, f.focal), -1.0));
}

// Screen-space ambient occlusion: eight samples on a ring around the pixel,
// turned by a per-pixel amount so that the ring's pattern does not show.
// A sample whose surface is nearer than the pixel's, and lies in front of
// its surface rather than beside it, occludes it, less so the further in
// front it is, so that a wall far in front casts no dark halo.
kernel void ambientOcclusion(uint2 pixel [[thread_position_in_grid]],
                             texture2d<float, access::read> color [[texture(0)]],
                             texture2d<float, access::read> depth [[texture(1)]],
                             texture2d<float, access::read> normal [[texture(2)]],
                             texture2d<float, access::write> out [[texture(3)]],
                             constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float4 n = normal.read(pixel);
    if (n.w > 0.0) {
        float d = depth.read(pixel).r;
        float3 p = viewPoint(pixel, d, f);
        float turn = hash2(int2(pixel) + f.patternOrigin) * M_PI_F * 0.25;
        float occlusion = 0.0;
        for (uint i = 0; i < 8; i++) {
            float angle = float(i) * M_PI_F * 0.25 + turn;
            float reach = f.aoRadius * (0.5 + 0.5 * float((i * 5) & 7) / 7.0);
            int2 at = int2(round(float2(pixel) + reach * float2(cos(angle), sin(angle))));
            if (any(at < 0) || any(at >= int2(f.size))) continue;
            float od = depth.read(uint2(at)).r;
            if (od == INFINITY) continue;
            float3 q = viewPoint(uint2(at), od, f) - p;
            float rise = dot(q, n.xyz) / max(length(q), 1e-6);         // how far in front of the surface, as a cosine
            float range = length(q) / (d * 0.15);                        // against a fixed share of the depth
            occlusion += saturate(rise - 0.1) * saturate(1.0 - range * range);
        }
        c.rgb *= 1.0 - f.aoStrength * saturate(occlusion / 4.0);
    }
    out.write(c, pixel);
}

// Depth of field. Through a lens of radius R focused at depth f, a point at
// depth z lands not on one spot but over a disc of radius
// focal * R * |1/z - 1/f| pixels. Each pixel gathers what the pixels round
// it spread onto it: a neighbour counts if its own disc reaches this far,
// with its light shared out over its disc's area. A neighbour that lies
// behind this pixel's surface is hidden by it in so far as this surface is
// sharp, so its disc is taken to be no wider than this pixel's own; that is
// what keeps a blurred background from bleeding over a sharp edge in front
// of it, while a blurred thing in front still spreads over what is behind.
//
// A first pass works out every pixel's disc and keeps it beside the colour,
// signed: negative nearer than the focus, positive beyond it, so that it
// also says which of two pixels is in front. A soft splat's fringe never
// carries a pixel past half opacity, so such pixels have no surface and no
// depth, and would be blurred as if they lay at the horizon; each one the
// scene covers at all takes the depth of the nearest surface within three
// pixels of it, since the fringe belongs to what it fringes.
kernel void depthOfFieldDiscs(uint2 pixel [[thread_position_in_grid]],
                              texture2d<float, access::read> color [[texture(0)]],
                              texture2d<float, access::read> depth [[texture(1)]],
                              texture2d<float, access::write> out [[texture(2)]],
                              constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float d = depth.read(pixel).r;
    if (d == INFINITY && c.a > 0.02) {
        float nearest = INFINITY;
        for (int y = -3; y <= 3; y++) {
            for (int x = -3; x <= 3; x++) {
                int2 at = int2(pixel) + int2(x, y);
                if (any(at < 0) || any(at >= int2(f.size))) continue;
                float od = depth.read(uint2(at)).r;
                float away = float(x * x + y * y);
                if (od != INFINITY && away < nearest) { nearest = away; d = od; }
            }
        }
    }
    float spread = d == INFINITY ? (f.ortho > 0.0 ? 1e9 : f.focal / f.dofFocus)
                 : f.ortho > 0.0 ? f.focal / f.ortho * (d - f.dofFocus) / f.dofFocus
                                 : f.focal * (1.0 / f.dofFocus - 1.0 / d);
    out.write(float4(c.rgb, clamp(f.dofLens * spread, -f.dofMost, f.dofMost)), pixel);
}

// The gathering. Near the pixel every neighbour is looked at, the 5 x 5
// block round it, so that what is nearly sharp is gathered exactly; beyond
// that the taps are on six rings, as many to a ring as keeps them evenly
// spread, each standing for its share of the ring's area.
#define DOF_RINGS 6
#define DOF_BLOCK 2            // the block reaches this many pixels each way

kernel void depthOfField(uint2 pixel [[thread_position_in_grid]],
                         texture2d<float, access::read> discs [[texture(0)]],     // rgb, and the signed disc
                         texture2d<float, access::read_write> picture [[texture(1)]],     // written over, but for its alpha
                         constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = discs.read(pixel);
    float own = abs(c.a);
    float weight = 1.0 / (M_PI_F * max(own * own, 0.25));
    float3 sum = c.rgb * weight;
    for (int y = -DOF_BLOCK; y <= DOF_BLOCK; y++) {
        for (int x = -DOF_BLOCK; x <= DOF_BLOCK; x++) {
            int2 at = int2(pixel) + int2(x, y);
            if ((x == 0 && y == 0) || any(at < 0) || any(at >= int2(f.size))) continue;
            float4 o = discs.read(uint2(at));
            float disc = o.a > c.a ? min(abs(o.a), own) : abs(o.a);
            if (disc < length(float2(x, y))) continue;
            float w = 1.0 / (M_PI_F * max(disc * disc, 0.25));
            sum += o.rgb * w;
            weight += w;
        }
    }
    // Beyond the block: rings at least a pixel wide, as many as fit, up to six.
    float inner = float(DOF_BLOCK) + 0.5;
    uint rings = uint(clamp(ceil(f.dofMost - inner), 0.0, float(DOF_RINGS)));
    float ring = (f.dofMost - inner) / float(max(rings, 1u));
    for (uint k = 0; k < rings; k++) {
        float radius = inner + (float(k) + 0.5) * ring;
        // Taps about a ring's width and a half apart along it, and every
        // other ring turned by half a step. Each tap is the one before it
        // turned by the step, which saves a sine and cosine apiece.
        uint taps = clamp(uint(2.0 * M_PI_F * radius / (1.5 * max(ring, 1.0)) + 0.5), 6u, 32u);
        float area = 2.0 * M_PI_F * radius * ring / float(taps);
        float step = 2.0 * M_PI_F / float(taps);
        float2 turn = float2(cos(step), sin(step));
        float2 off = radius * float2(cos(0.5 * step * float(k & 1)), sin(0.5 * step * float(k & 1)));
        for (uint i = 0; i < taps; i++) {
            int2 at = int2(round(float2(pixel) + off));
            off = float2(off.x * turn.x - off.y * turn.y, off.x * turn.y + off.y * turn.x);
            if (any(at < 0) || any(at >= int2(f.size))) continue;
            float4 o = discs.read(uint2(at));
            float disc = o.a > c.a ? min(abs(o.a), own) : abs(o.a);
            if (disc < radius) continue;
            float w = area / (M_PI_F * max(disc * disc, 0.25));
            sum += o.rgb * w;
            weight += w;
        }
    }
    picture.write(float4(sum / weight, picture.read(pixel).a), pixel);
}

// Contact shadows: from each pixel's surface, a short march towards the sun
// through the depth buffer. If the march passes behind a nearer surface (and
// not so far behind that it must be a separate object well in front), that
// surface shades the pixel: the small dark contacts where things touch the
// ground, finer than any shadow map shows.
kernel void contactShadows(uint2 pixel [[thread_position_in_grid]],
                           texture2d<float, access::read> color [[texture(0)]],
                           texture2d<float, access::read> depth [[texture(1)]],
                           texture2d<float, access::read> normal [[texture(2)]],
                           texture2d<float, access::write> out [[texture(3)]],
                           constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float4 n = normal.read(pixel);
    if (n.w > 0.0 && dot(n.xyz, f.light.xyz) > 0.0) {
        float d = depth.read(pixel).r;
        float3 p = viewPoint(pixel, d, f) + n.xyz * d * 0.004;
        float step = d * f.contactReach / 16.0;
        float jitter = hash2(int2(pixel) + f.patternOrigin);
        float shade = 0.0;
        for (uint i = 0; i < 16; i++) {
            float3 q = p + f.light.xyz * step * (float(i) + jitter);
            if (-q.z <= 0.0) break;
            float2 at = float2(f.focal * f.stretch, f.focal) * q.xy / (f.ortho > 0.0 ? f.ortho : -q.z) + f.shift;
            int2 texel = int2(floor(float2(at.x + 0.5 * float(f.size.x), 0.5 * float(f.size.y) - at.y)));
            if (any(texel < 0) || any(texel >= int2(f.size))) break;
            float there = depth.read(uint2(texel)).r;
            float behind = -q.z - there;
            if (behind > d * 0.002 && behind < d * f.contactReach * 0.6) {
                shade = 1.0 - float(i) / 16.0;
                break;
            }
        }
        c.rgb *= 1.0 - f.contactStrength * shade;
    }
    out.write(c, pixel);
}

// The sky, where the scene leaves the background showing: the image's alpha
// says how much of each pixel the splats covered, and the rest of it, which
// shows the plain background, shows the sky instead.
kernel void drawSky(uint2 pixel [[thread_position_in_grid]],
                    texture2d<float, access::read> color [[texture(0)]],
                    texture2d<float, access::read> depth [[texture(1)]],
                    texture2d<float, access::read> normal [[texture(2)]],
                    texture2d<float, access::write> out [[texture(3)]],
                    constant Finish &f [[buffer(0)]],
                    constant Sky &sky [[buffer(1)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float open = 1.0 - c.a;
    if (open > 0.0) {
        float3 d = normalize((f.viewToWorld * float4(skyRay(pixel, f), 0)).xyz);
        c.rgb = max(c.rgb + open * (skyColor(d, sky) - f.background.rgb), 0.0);
    }
    out.write(c, pixel);
}

// Fog: exponential height fog over the surfaces, thicker lower down, which
// can be quantised into a few flat bands for a pixel-art look; and light
// scattered by it towards the camera, marched through the sun's shadow map
// so that shadows cast shafts through the haze (single scattering with a
// Henyey-Greenstein phase function, leaning forwards).
kernel void fog(uint2 pixel [[thread_position_in_grid]],
                texture2d<float, access::read> color [[texture(0)]],
                texture2d<float, access::read> depth [[texture(1)]],
                texture2d<float, access::read> normal [[texture(2)]],
                texture2d<float, access::write> out [[texture(3)]],
                constant Finish &f [[buffer(0)]],
                const device uint *shadow [[buffer(1)]],
                const device uint *glassMap [[buffer(2)]],
                const device FogLamp *lamps [[buffer(3)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float d = depth.read(pixel).r;
    float3 ray = viewRay(pixel, f);
    float3 worldRay = (f.viewToWorld * float4(ray, 0)).xyz;
    float3 origin = viewOrigin(pixel, f);
    float3 eye = (f.viewToWorld * float4(origin, 1)).xyz;
    bool surface = d < INFINITY;
    float distance = surface ? d / max(-ray.z, 1e-4) : 4.0 * f.sceneRadius;
    // Where the pixel shows the scene's water, the fog lies over the water,
    // however deep whatever is seen through it; and where it shows nothing,
    // the fog goes on into the distance, so that mist does not stop where
    // the model does.
    float reach = distance;
    if (f.waterLevel > -1e29 && worldRay.y < -1e-4 && eye.y > f.waterLevel) reach = min(reach, (f.waterLevel - eye.y) / worldRay.y);
    if (f.fogDensity > 0.0) {
        // The density falls off exponentially with height above the fog's
        // base. Along a ray from height h0 climbing at rate s, that
        // integrates exactly: exp(-h0 / H) (1 - exp(-s L / H)) / (s / H).
        // At and below the base the fog is at its full density.
        float fall = max(f.fogFalloff, 1e-6);
        float start = max(eye.y - f.fogBase, 0.0) / fall, climb = worldRay.y / fall;
        float through = abs(climb * reach) < 1e-3 ? reach : (1.0 - exp(-climb * reach)) / climb;
        float thickness = f.fogDensity * min(exp(-start) * through, reach);
        float amount = 1.0 - exp(-max(thickness, 0.0));
        if (f.fogBands > 0.0) amount = floor(amount * f.fogBands + 0.5) / f.fogBands;
        c.rgb = mix(c.rgb, f.fogColor.rgb, amount);
    }
    // Lamps glow in the fog: the light each scatters towards the camera
    // along the ray, from the inverse square of its distance, integrated in
    // closed form (an arctangent), so a lamp in mist gets its halo.
    if (f.fogDensity > 0.0) {
        float reach = surface ? distance : 8.0 * f.sceneRadius;
        for (uint i = 0; i < f.lampCount; i++) {
            float3 p = lamps[i].position.xyz - origin;
            float along = dot(p, ray);
            float h = max(length(p - ray * along), f.sceneRadius * 0.01);
            float seen = (atan((reach - along) / h) - atan(-along / h)) / h;
            float fade = saturate(1.0 - length(p) / (lamps[i].color.w * 4.0));
            c.rgb += lamps[i].color.rgb * seen * f.fogDensity * f.sceneRadius * 0.05 * (0.3 + 0.7 * fade);
        }
    }
    if (f.scatter > 0.0 && f.shadowSize > 0) {
        float march = min(distance, 4.0 * f.sceneRadius);
        float step = march / 24.0;
        float jitter = hash2(int2(pixel) + f.patternOrigin);
        float3 lit = float3(0);
        for (uint i = 0; i < 24; i++) {
            float3 p = origin + ray * (step * (float(i) + jitter));
            float3 at = (f.viewToLight * float4(p, 1)).xyz;
            int2 texel = int2(floor(at.xy));
            // Only within the scene: the haze beyond it would be one even
            // glow over everything, with no shadows to shape it into shafts.
            if (any(texel < 0) || any(texel >= int2(f.shadowSize))) continue;
            uint index = uint(texel.y) * f.shadowSize + uint(texel.x);
            if (at.z > as_type<float>(shadow[index]) + f.shadowBias) continue;
            // Light that has come through glass takes on its colour: the
            // shafts behind a stained window are stained too.
            uint key = glassMap[index];
            float3 tint = float3(1);
            if (key != 0xffffffffu && at.z * f.glassDepthScale > float(key >> 16)) {
                tint = float3((key >> 11) & 31u, (key >> 5) & 63u, key & 31u) / float3(31, 63, 31);
            }
            lit += tint;
        }
        float g = 0.6, cosine = dot(ray, f.light.xyz);
        float phase = (1.0 - g * g) / (4.0 * M_PI_F * pow(1.0 + g * g - 2.0 * g * cosine, 1.5));
        float density = max(f.fogDensity, 0.3 / f.sceneRadius);
        c.rgb += f.scatter * float3(1.0, 0.95, 0.82) * phase * 4.0 * (lit / 24.0) * (1.0 - exp(-density * march));
    }
    out.write(c, pixel);
}

// MARK: Water
//
// A plane of water at a given height, laid over the drawn scene. Wherever a
// pixel's ray meets the plane before the surface it shows, the pixel shows
// water instead: what lies under it, seen through it, and what it mirrors,
// in the proportion Fresnel's law gives for the angle.
//
// Under the water, light is absorbed with distance travelled (Beer-Lambert,
// red first, so the deep goes blue-green), the bottom is lit by caustics,
// and the view is bent by the ripples: refraction as a shift of whole art
// pixels, which keeps the image crisp. The mirror image is found by marching
// the reflected ray through the depth buffer (screen-space reflection), and
// is the sky where that finds nothing. Where the water is shallow over a
// surface, foam breaks.

// The rippled water's normal at a point of its plane: a few trains of small
// waves crossing, moving with the clock.
static inline float3 waterNormal(float2 p, float time, float scale) {
    const float4 trains[4] = { float4(0.8, 0.6, 1.0, 0.05), float4(-0.6, 0.8, 1.7, 0.04), float4(0.2, -1.0, 2.9, 0.03), float4(-0.9, -0.4, 4.3, 0.02) };
    float2 slope = float2(0);
    for (uint i = 0; i < 4; i++) {
        float k = trains[i].z * scale;
        slope += trains[i].w * trains[i].z * trains[i].xy * cos(dot(p, trains[i].xy) * k + time * 1.6 * sqrt(trains[i].z));
    }
    return normalize(float3(-slope.x, 1.0, -slope.y));
}

// Caustics: the bright net that focused sunlight draws on a shallow bottom.
static inline float caustics(float2 p, float time) {
    float2 q = p + float2(0.07, 0.05) * time;
    float a = abs(fbm(q * 1.0, 3) - 0.5), b = abs(fbm(q * 1.3 + 4.0 - 0.04 * time, 3) - 0.5);
    return pow(saturate(1.0 - 6.0 * min(a, b)), 6.0);
}

kernel void water(uint2 pixel [[thread_position_in_grid]],
                  texture2d<float, access::read> color [[texture(0)]],
                  texture2d<float, access::read> depth [[texture(1)]],
                  texture2d<float, access::read> normal [[texture(2)]],
                  texture2d<float, access::write> out [[texture(3)]],
                  constant Finish &f [[buffer(0)]],
                  constant Sky &sky [[buffer(1)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float3 ray = viewRay(pixel, f);
    float3 worldRay = (f.viewToWorld * float4(ray, 0)).xyz;
    float3 origin = viewOrigin(pixel, f);
    float3 eye = (f.viewToWorld * float4(origin, 1)).xyz;
    if (worldRay.y >= -1e-4 || eye.y <= f.waterLevel) { out.write(c, pixel); return; }
    float t = (f.waterLevel - eye.y) / worldRay.y;           // along the (unit) ray
    float d = depth.read(pixel).r;
    float beyond = d < INFINITY ? d / max(-ray.z, 1e-4) : INFINITY;
    if (t >= beyond) { out.write(c, pixel); return; }
    float3 onWater = eye + worldRay * t;
    float scale = 6.0 / f.sceneRadius;
    // Ripples flatten with distance, where they would be finer than a pixel and only alias.
    float3 n = normalize(mix(float3(0, 1, 0), waterNormal(onWater.xz * scale, f.time, 1.0), 1.0 / (1.0 + t / (2.0 * f.sceneRadius))));
    float3 viewNormal = normalize((transpose(f.viewToWorld) * float4(n, 0)).xyz);   // the view matrix is a rotation here

    // What lies under it: the scene a few art pixels over, as the ripple bends
    // the ray, if that is still under the water; dimmed by the path through it.
    int2 bent = int2(pixel) + int2(round(float2(viewNormal.x, -viewNormal.y) * f.waterRefraction));
    bent = clamp(bent, int2(0), int2(f.size) - 1);
    float bentDepth = depth.read(uint2(bent)).r;
    float bentBeyond = bentDepth < INFINITY ? bentDepth / max(-viewRay(uint2(bent), f).z, 1e-4) : INFINITY;
    uint2 under = bentBeyond > t ? uint2(bent) : pixel;
    float path = (under.x == pixel.x && under.y == pixel.y ? beyond : bentBeyond) - t;
    float3 below = color.read(under).rgb;
    if (path < INFINITY) {
        float3 bottom = onWater + worldRay * path;
        below += sky.sunColor.rgb * 0.6 * caustics(bottom.xz * scale * 0.5, f.time) * exp(-path * f.waterAbsorb.g);
    }
    float3 through = exp(-min(path, 1e6) * f.waterAbsorb.rgb);
    below = below * through + f.waterTint.rgb * (1.0 - through);

    // What it mirrors: the reflected ray marched through the depth buffer.
    float3 reflected = reflect(worldRay, n);
    float3 mirrored = sky.on > 0.0 ? skyColor(reflected, sky) : f.background.rgb;
    float3 start = origin + ray * t;
    float3 viewReflected = normalize((transpose(f.viewToWorld) * float4(reflected, 0)).xyz);
    float stride = f.sceneRadius * 0.06;
    for (uint i = 1; i <= 32; i++) {
        float3 q = start + viewReflected * stride * float(i) * (1.0 + 0.1 * float(i));
        if (-q.z <= 0.0) break;
        float2 at = float2(f.focal * f.stretch, f.focal) * q.xy / (f.ortho > 0.0 ? f.ortho : -q.z) + f.shift;
        int2 texel = int2(floor(float2(at.x + 0.5 * float(f.size.x), 0.5 * float(f.size.y) - at.y)));
        if (any(texel < 0) || any(texel >= int2(f.size))) break;
        float there = depth.read(uint2(texel)).r;
        if (there < -q.z && -q.z - there < stride * 3.0) { mirrored = color.read(uint2(texel)).rgb; break; }
    }
    float facing = saturate(dot(-worldRay, n));
    float fresnel = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
    float3 water = mix(below, mirrored, fresnel);
    water += sky.sunColor.rgb * pow(saturate(dot(reflected, sky.sun.xyz)), 200.0) * 1.5;
    // Foam where it is shallow over a surface, broken up by noise.
    if (path < INFINITY && f.waterFoam > 0.0) {
        float shallow = saturate(1.0 - path / (f.waterFoam * f.sceneRadius));
        float breakup = smoothstep(0.45, 0.6, fbm(onWater.xz * scale * 1.5 + float2(0.1, 0.05) * f.time, 3) + shallow * 0.4);
        water = mix(water, float3(0.95, 0.97, 1.0), shallow * breakup);
    }
    out.write(float4(water, 1), pixel);
}

// Glass: the rasteriser gathered, per pixel, the tint and thickness of the
// glass splats in front of what it shows, without blending them. Here the
// view through the glass is bent by the slope of its thickness (thick in the
// middle of a pane or a bottle, thin at its rim), as a lens bends it, and
// tinted; its edges, where the thickness changes fastest, catch the light.
kernel void glass(uint2 pixel [[thread_position_in_grid]],
                  texture2d<float, access::read> color [[texture(0)]],
                  texture2d<float, access::read> depth [[texture(1)]],
                  texture2d<float, access::read> normal [[texture(2)]],
                  texture2d<float, access::write> out [[texture(3)]],
                  texture2d<float, access::read> glass [[texture(4)]],
                  constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    uint2 g = pixel * f.glassStep;
    float4 here = glass.read(g);
    if (here.a <= 0.0) { out.write(color.read(pixel), pixel); return; }
    uint2 last = uint2(glass.get_width(), glass.get_height()) - 1;
    float right = glass.read(min(g + uint2(f.glassStep, 0), last)).a, left = glass.read(uint2(max(int2(g) - int2(f.glassStep, 0), int2(0)))).a;
    float down = glass.read(min(g + uint2(0, f.glassStep), last)).a, up = glass.read(uint2(max(int2(g) - int2(0, f.glassStep), int2(0)))).a;
    // Thickness counts overlapping splats, so it is put on a scale that
    // levels off: the slope of 1 - exp(-thickness).
    float2 slope = float2(exp(-left) - exp(-right), exp(-up) - exp(-down)) * 0.5;
    int2 bent = clamp(int2(pixel) - int2(round(slope * f.glassRefraction * 4.0)), int2(0), int2(f.size) - 1);
    // The bent view must still be a view through the glass: bent past its
    // edge it would show the frame or the wall beside it, as if that were
    // behind the pane. (On a coarse art grid a pane is only a few pixels.)
    if (glass.read(min(uint2(bent) * f.glassStep, last)).a <= 0.0) bent = int2(pixel);
    float4 behind = color.read(uint2(bent));
    // Coloured glass absorbs more of what is not its colour the thicker it is.
    float3 seen = behind.rgb * mix(float3(1), here.rgb, 1.0 - exp(-1.5 * here.a));
    seen += 0.25 * saturate(length(slope) * 2.0) * float3(1.0, 1.0, 0.95);
    out.write(float4(saturate(seen), max(behind.a, saturate(here.a))), pixel);
}

// MARK: Bloom and halation
//
// Bloom: what is brighter than a threshold spills light round itself. The
// bright part is taken out, blurred by two passes of a Gaussian (across,
// then down), and added back. Halation is film's red glow round bright
// edges, where light scattered back through the emulsion: a wider, redder
// share of the same blur.

kernel void bloomBright(uint2 pixel [[thread_position_in_grid]],
                        texture2d<float, access::read> color [[texture(0)]],
                        texture2d<float, access::write> bright [[texture(1)]],
                        constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float3 c = color.read(pixel).rgb;
    float level = max(c.r, max(c.g, c.b));
    float over = max(level - f.bloomThreshold, 0.0) / max(1.0 - f.bloomThreshold, 1e-3);
    bright.write(float4(c * (over / max(level, 1e-4)), 1), pixel);
}

// One pass of the blur, along `direction` (1, 0 or 0, 1), thirteen taps
// spread over the bloom's radius.
kernel void bloomBlur(uint2 pixel [[thread_position_in_grid]],
                      texture2d<float, access::read> source [[texture(0)]],
                      texture2d<float, access::write> blurred [[texture(1)]],
                      constant Finish &f [[buffer(0)]],
                      constant int2 &direction [[buffer(1)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float3 sum = float3(0);
    float total = 0.0;
    float spacing = max(f.bloomRadius / 6.0, 1.0);
    for (int i = -6; i <= 6; i++) {
        int2 at = clamp(int2(pixel) + direction * int(round(float(i) * spacing)), int2(0), int2(f.size) - 1);
        float w = exp(-float(i * i) / 18.0);
        sum += w * source.read(uint2(at)).rgb;
        total += w;
    }
    blurred.write(float4(sum / total, 1), pixel);
}

kernel void bloomAdd(uint2 pixel [[thread_position_in_grid]],
                     texture2d<float, access::read> color [[texture(0)]],
                     texture2d<float, access::read> depth [[texture(1)]],
                     texture2d<float, access::read> normal [[texture(2)]],
                     texture2d<float, access::write> out [[texture(3)]],
                     texture2d<float, access::read> glow [[texture(4)]],
                     constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float3 g = glow.read(pixel).rgb;
    c.rgb += f.bloom * g + f.halation * g * float3(1.0, 0.32, 0.18) * 2.0;
    out.write(c, pixel);
}

// MARK: Effects on the finished pixels
//
// These run after the palette, on the art pixels as they will be shown, so
// they move whole pixels about and keep to the palette's colours (all but
// chromatic aberration, which splits them).

// Chromatic aberration: red and blue pulled apart, outwards from the centre,
// by whole art pixels.
kernel void chromatic(uint2 pixel [[thread_position_in_grid]],
                      texture2d<float, access::read> image [[texture(0)]],
                      texture2d<float, access::write> out [[texture(1)]],
                      constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float2 from = (float2(pixel) + 0.5) / float2(f.size) * 2.0 - 1.0;
    int2 shift = int2(round(from * f.chromatic * float(max(f.size.x, f.size.y)) / 160.0));
    int2 last = int2(f.size) - 1;
    float4 c = image.read(pixel);
    c.r = image.read(uint2(clamp(int2(pixel) - shift, int2(0), last))).r;
    c.b = image.read(uint2(clamp(int2(pixel) + shift, int2(0), last))).b;
    out.write(c, pixel);
}

// Block glitches: bands of the picture knocked sideways, a different few
// every tenth of a second.
kernel void glitch(uint2 pixel [[thread_position_in_grid]],
                   texture2d<float, access::read> image [[texture(0)]],
                   texture2d<float, access::write> out [[texture(1)]],
                   constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    uint tick = uint(floor(f.time * 10.0));
    uint band = pixel.y / max(f.size.y / 24u, 1u);
    int2 at = int2(pixel);
    if (hash01(band * 7919u + tick * 104729u) < f.glitch * 0.35) {
        int span = int(f.size.x) / 8;
        at.x += int((hash01(band * 31u + tick * 977u) - 0.5) * 2.0 * float(span));
        // Every other glitched band also loses a channel's alignment.
        if ((band + tick) & 1u) at.y += 1;
    }
    at = clamp(at, int2(0), int2(f.size) - 1);
    out.write(image.read(uint2(at)), pixel);
}

// Pixel sorting: in every row, each run of pixels brighter than a threshold
// is sorted by brightness, which smears bright areas into streaks. One
// thread group per row, one thread per pixel: an odd-even transposition
// sort, in which neighbours swap only if both lie in the same run. What is
// sorted is which pixel of the row each place shows, not the colours
// themselves: a thread group has only 32 KB to share, half of that under
// Metal's shader validation, and a row of colours would take all of it.
#define SORT_ROW_MAX 1024u
kernel void pixelSort(uint2 group [[threadgroup_position_in_grid]],
                      uint x [[thread_index_in_threadgroup]],
                      texture2d<float, access::read> image [[texture(0)]],
                      texture2d<float, access::write> out [[texture(1)]],
                      constant Finish &f [[buffer(0)]]) {
    threadgroup ushort from[SORT_ROW_MAX];        // the pixel each place shows
    threadgroup float levels[SORT_ROW_MAX];
    threadgroup ushort runs[SORT_ROW_MAX];        // which run each place belongs to, 0 for none
    uint row = group.y;
    uint width = min(f.size.x, SORT_ROW_MAX);
    bool live = x < width && row < f.size.y;
    if (live) {
        from[x] = ushort(x);
        levels[x] = luminance(image.read(uint2(x, row)).rgb);
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    if (live) {
        // A run's number is the place where it starts, plus one.
        bool in = levels[x] > f.sortThreshold;
        uint start = x;
        if (in) { while (start > 0 && levels[start - 1] > f.sortThreshold) start--; }
        runs[x] = in ? ushort(start + 1) : 0;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    for (uint pass = 0; pass < width; pass++) {
        uint i = x * 2 + (pass & 1);
        if (live && i + 1 < width && runs[i] != 0 && runs[i] == runs[i + 1] && levels[i] > levels[i + 1]) {
            ushort p = from[i]; from[i] = from[i + 1]; from[i + 1] = p;
            float l = levels[i]; levels[i] = levels[i + 1]; levels[i + 1] = l;
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
    if (live) out.write(image.read(uint2(from[x], row)), uint2(x, row));
    else if (x < f.size.x && row < f.size.y) out.write(image.read(uint2(x, row)), uint2(x, row));
}

// MARK: Colour grading
//
// Before the palette: exposure, white balance, contrast, saturation, lift,
// gamma and gain, then curves, then a 3D look-up table, in that order.
// Must match `GradeUniforms` in Effects.swift.
struct Grade {
    float4 lift;           // rgb, added to the shadows
    float4 gamma;          // rgb, bends the mid-tones
    float4 gain;           // rgb, scales the highlights
    float4 curves[4][8];   // master, red, green, blue: up to eight points each, x and y in .xy
    uint curvePoints[4];   // points in each curve, 0 for none
    float exposure;        // stops
    float temperature;     // -1 cool to 1 warm
    float tint;            // -1 green to 1 magenta
    float contrast;        // 1 for none
    float saturation;      // 1 for none
    float lutMix;          // how much of the look-up table, 0 for none
    float pad0, pad1;
};

// A curve through its points, smooth and without overshoot (monotone cubic
// interpolation, Fritsch-Carlson), flat beyond its ends.
static inline float curveAt(float x, constant float4 *points, uint count) {
    if (count == 0) return x;
    if (x <= points[0].x) return points[0].y;
    if (x >= points[count - 1].x) return points[count - 1].y;
    uint i = 0;
    while (i + 2 < count && x > points[i + 1].x) i++;
    float2 a = points[i].xy, b = points[i + 1].xy;
    float h = max(b.x - a.x, 1e-5), delta = (b.y - a.y) / h;
    float m0 = delta, m1 = delta;
    if (i > 0) { float2 p = points[i - 1].xy; float d = (a.y - p.y) / max(a.x - p.x, 1e-5); m0 = d * delta > 0.0 ? 2.0 / (1.0 / d + 1.0 / delta) : 0.0; }
    if (i + 2 < count) { float2 n = points[i + 2].xy; float d = (n.y - b.y) / max(n.x - b.x, 1e-5); m1 = d * delta > 0.0 ? 2.0 / (1.0 / d + 1.0 / delta) : 0.0; }
    float t = (x - a.x) / h, t2 = t * t, t3 = t2 * t;
    return (2.0 * t3 - 3.0 * t2 + 1.0) * a.y + (t3 - 2.0 * t2 + t) * h * m0 + (-2.0 * t3 + 3.0 * t2) * b.y + (t3 - t2) * h * m1;
}

kernel void grade(uint2 pixel [[thread_position_in_grid]],
                  texture2d<float, access::read> color [[texture(0)]],
                  texture2d<float, access::read> depth [[texture(1)]],
                  texture2d<float, access::read> normal [[texture(2)]],
                  texture2d<float, access::write> out [[texture(3)]],
                  texture3d<float, access::sample> lut [[texture(4)]],
                  constant Finish &f [[buffer(0)]],
                  constant Grade &g [[buffer(1)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    // Exposure and white balance act on light, so in linear terms.
    float3 light = linearFromDisplay(saturate(c.rgb)) * exp2(g.exposure);
    light *= float3(1.0 + 0.12 * g.temperature, 1.0 - 0.08 * g.tint, 1.0 - 0.12 * g.temperature) * float3(1.0 + 0.04 * g.tint, 1.0, 1.0 + 0.04 * g.tint);
    float3 rgb = displayFromLinear(light);
    rgb = (rgb - 0.5) * g.contrast + 0.5;
    float grey = luminance(rgb);
    rgb = mix(float3(grey), rgb, g.saturation);
    rgb = saturate(rgb);
    rgb = g.gain.rgb * pow(saturate(rgb + g.lift.rgb * (1.0 - rgb)), 1.0 / max(g.gamma.rgb, 0.01));
    rgb = saturate(rgb);
    for (uint channel = 0; channel < 3; channel++) {
        float v = curveAt(rgb[channel], g.curves[0], g.curvePoints[0]);
        rgb[channel] = curveAt(v, g.curves[channel + 1], g.curvePoints[channel + 1]);
    }
    if (g.lutMix > 0.0) {
        constexpr sampler linear(filter::linear, address::clamp_to_edge);
        float size = float(lut.get_width());
        float3 at = (saturate(rgb) * (size - 1.0) + 0.5) / size;     // texel centres
        rgb = mix(rgb, lut.sample(linear, at).rgb, g.lutMix);
    }
    out.write(float4(saturate(rgb), c.a), pixel);
}

// Letterbox bars and a fade, on the finished pixels.
kernel void frame(uint2 pixel [[thread_position_in_grid]],
                  texture2d<float, access::read> image [[texture(0)]],
                  texture2d<float, access::write> out [[texture(1)]],
                  constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = image.read(pixel);
    c.rgb = mix(c.rgb, f.fadeColor.rgb, f.fadeColor.a);
    if (f.letterbox > 0.0) {
        // Bars top and bottom (or at the sides) to bring the picture to the aspect ratio.
        // (The grid's width counted in art-pixel heights, since art pixels need not be square.)
        float wide = float(f.size.x) / f.stretch;
        float aspect = wide / float(f.size.y);
        if (aspect < f.letterbox) {
            float keep = wide / f.letterbox;
            float bar = 0.5 * (float(f.size.y) - keep);
            if (float(pixel.y) < floor(bar) || float(pixel.y) >= float(f.size.y) - floor(bar)) c.rgb = float3(0);
        } else {
            float keep = float(f.size.y) * f.letterbox * f.stretch;
            float bar = 0.5 * (float(f.size.x) - keep);
            if (float(pixel.x) < floor(bar) || float(pixel.x) >= float(f.size.x) - floor(bar)) c.rgb = float3(0);
        }
    }
    out.write(c, pixel);
}

// MARK: ASCII
//
// The picture as text: the screen is divided into character cells, and each
// shows the glyph whose shape best matches the cell's (the brightness of its
// four quarters against how much of each quarter the glyph covers), drawn
// in the cell's own colour on black. It replaces the last step that enlarges
// the art grid onto the screen.

#define GLYPHS 17u
constant uchar glyphRows[GLYPHS][8] = {
    { 0, 0, 0, 0, 0, 0, 0, 0 },                              // space
    { 0, 0, 0, 0, 0, 0x18, 0x18, 0 },                        // .
    { 0, 0x18, 0x18, 0, 0, 0x18, 0x18, 0 },                  // :
    { 0, 0, 0, 0x7E, 0, 0, 0, 0 },                           // -
    { 0, 0, 0x7E, 0, 0x7E, 0, 0, 0 },                        // =
    { 0, 0x18, 0x18, 0x7E, 0x18, 0x18, 0, 0 },               // +
    { 0, 0x66, 0x3C, 0xFF, 0x3C, 0x66, 0, 0 },               // *
    { 0x18, 0x3C, 0x66, 0, 0, 0, 0, 0 },                     // ^
    { 0, 0, 0, 0, 0, 0, 0, 0xFF },                           // _
    { 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0x18, 0 },         // |
    { 0x03, 0x06, 0x0C, 0x18, 0x30, 0x60, 0xC0, 0 },         // /
    { 0xC0, 0x60, 0x30, 0x18, 0x0C, 0x06, 0x03, 0 },         // backslash
    { 0, 0, 0x3C, 0x66, 0x66, 0x66, 0x3C, 0 },               // o
    { 0x63, 0x66, 0x0C, 0x18, 0x30, 0x66, 0xC6, 0 },         // %
    { 0x36, 0x36, 0x7F, 0x36, 0x7F, 0x36, 0x36, 0 },         // #
    { 0x3C, 0x66, 0x6E, 0x6E, 0x60, 0x62, 0x3C, 0 },         // @
    { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF },      // full block
};

// How much of each quarter of a glyph is inked, 0 to 1.
static inline float4 glyphQuarters(uint g) {
    float4 q = float4(0);
    for (uint row = 0; row < 8; row++) {
        uint bits = glyphRows[g][row];
        float left = float(popcount(bits & 0xF0u)), right = float(popcount(bits & 0x0Fu));
        if (row < 4) q.xy += float2(left, right); else q.zw += float2(left, right);
    }
    return q / 16.0;
}

// Must match `PresentUniforms` in PixelArt.swift (as `Present` in Shaders.metal), plus the cell size.
struct PresentText {
    float2 targetSize;
    float2 artSize;
    float2 shift;
    float pixelSize;
    float cell;          // screen pixels per character cell
    float aspect;        // how many times as wide as tall an art pixel is
    float pad;
};

static inline float4 artAt(float2 screen, texture2d<float, access::read> art, constant PresentText &p) {
    float2 at = (screen - 0.5 * p.targetSize) / (p.pixelSize * float2(p.aspect, 1.0)) + 0.5 * p.artSize - p.shift;
    int2 texel = clamp(int2(floor(at)), int2(0), int2(p.artSize) - 1);
    return art.read(uint2(texel));
}

kernel void presentASCII(uint2 pixel [[thread_position_in_grid]],
                         texture2d<float, access::read> art [[texture(0)]],
                         texture2d<float, access::write> target [[texture(1)]],
                         constant PresentText &p [[buffer(0)]]) {
    if (pixel.x >= uint(p.targetSize.x) || pixel.y >= uint(p.targetSize.y)) return;
    uint cell = uint(p.cell);
    uint2 corner = pixel / cell * cell;
    // The cell's colour and the brightness of its four quarters, from four
    // samples in each.
    float4 quarters = float4(0);
    float3 sum = float3(0);
    for (uint i = 0; i < 16; i++) {
        uint2 sub = uint2(i & 3, i >> 2);
        float2 at = float2(corner) + (float2(sub) + 0.5) * (float(cell) / 4.0);
        float3 c = artAt(at, art, p).rgb;
        sum += c;
        float l = luminance(c);
        uint quarter = (sub.x >> 1) + (sub.y >> 1) * 2;
        quarters[quarter] += l * 0.25;
    }
    float3 mean = sum / 16.0;
    float level = max(quarters.x, max(quarters.y, max(quarters.z, quarters.w)));
    uint best = 0;
    float bestScore = INFINITY;
    for (uint g = 0; g < GLYPHS; g++) {
        float4 d = glyphQuarters(g) - quarters;
        float score = dot(d, d);
        if (score < bestScore) { bestScore = score; best = g; }
    }
    uint2 inCell = (pixel - corner) * 8 / cell;
    bool inked = (glyphRows[best][inCell.y] >> (7 - inCell.x)) & 1u;
    float3 ink = mean / max(max(mean.r, max(mean.g, mean.b)), 1e-3) * saturate(level * 1.6 + 0.25);
    target.write(float4(inked ? ink : float3(0), 1), pixel);
}

// MARK: Error diffusion
//
// Floyd-Steinberg dithering to the palette: each pixel takes its nearest
// entry and hands what that got wrong on to the pixels not yet done, 7/16 to
// the right and 3, 5 and 1/16 to the three below. Error diffusion is serial
// by nature, but only along a wavefront: a row can go as soon as the row
// above is two pixels ahead of it. So one thread takes each row, and at
// step s the thread for row r does pixel s - 2r; a barrier between steps
// keeps the wavefront in order. Rows beyond the thread group's size are done
// in further bands, each starting from the errors the last left behind.

// Must match `ResolveUniforms` in PixelArt.swift (as `Resolve` above).
kernel void diffuseErrors(uint row [[thread_index_in_threadgroup]],
                          uint rows [[threads_per_threadgroup]],
                          texture2d<float, access::read> image [[texture(0)]],
                          texture2d<float, access::write> out [[texture(1)]],
                          texture2d<uint, access::write> chosen [[texture(2)]],
                          const device PaletteEntry *palette [[buffer(0)]],
                          constant Resolve &r [[buffer(1)]],
                          device float4 *errors [[buffer(2)]]) {
    uint width = r.size.x, height = r.size.y;
    for (uint y = row; y < height; y += rows) {
        for (uint x = 0; x < width; x++) errors[y * width + x] = float4(0);
    }
    threadgroup_barrier(mem_flags::mem_device);
    for (uint band = 0; band < height; band += rows) {
        uint y = band + row;
        float3 carried = float3(0);
        for (uint step = 0; step < width + 2 * rows; step++) {
            int x = int(step) - 2 * int(row);
            if (y < height && x >= 0 && x < int(width)) {
                uint2 at = uint2(x, y);
                float3 c = image.read(at).rgb;
                bool empty = all(abs(c - r.background.rgb) < 1.0 / 255.0);
                float3 wanted = empty ? c : saturate(c + carried + errors[y * width + uint(x)].rgb);
                uint best = nearestEntry(wanted, palette, r.paletteCount, r.match, r.chromaWeight, r.lightnessScale, r.lightnessOffset);
                float3 error = empty ? float3(0) : wanted - palette[best].day.rgb;
                carried = error * (7.0 / 16.0);
                if (y + 1 < height) {
                    device float4 *below = errors + (y + 1) * width;
                    if (x > 0) below[x - 1].rgb += error * (3.0 / 16.0);
                    below[x].rgb += error * (5.0 / 16.0);
                    if (x + 1 < int(width)) below[x + 1].rgb += error * (1.0 / 16.0);
                }
                out.write(float4(palette[best].rgb.rgb, 1), at);
                chosen.write(uint4(best * 65u), at);   // coded as the stylise pass codes a single entry: a + 64 a
            }
            threadgroup_barrier(mem_flags::mem_device);
        }
    }
}

// MARK: Colour vision
//
// What a viewer with a colour-vision deficiency sees (Machado, Oliveira and
// Fernandes 2009, at full severity, in linear rgb), and a repair
// (daltonisation): the difference between the colour and what such a viewer
// sees of it is lost to them, so it is moved into channels they can see.

static inline float3x3 visionMatrix(uint kind) {
    // Columns, as Metal constructs matrices: each is a column of the paper's row-major matrix.
    if (kind == 1) return transpose(float3x3(float3(0.152286, 1.052583, -0.204868), float3(0.114503, 0.786281, 0.099216), float3(-0.003882, -0.048116, 1.051998)));
    if (kind == 2) return transpose(float3x3(float3(0.367322, 0.860646, -0.227968), float3(0.280085, 0.672501, 0.047413), float3(-0.011820, 0.042940, 0.968881)));
    return transpose(float3x3(float3(1.255528, -0.076749, -0.178779), float3(-0.078411, 0.930809, 0.147602), float3(0.004733, 0.691367, 0.303900)));
}

static inline float3 seenWith(float3 display, uint kind) {
    return displayFromLinear(saturate(visionMatrix(kind) * linearFromDisplay(saturate(display))));
}

// Repair before the palette (on the scene, with its depth and normal bound
// like the other effects).
kernel void repairVision(uint2 pixel [[thread_position_in_grid]],
                         texture2d<float, access::read> color [[texture(0)]],
                         texture2d<float, access::read> depth [[texture(1)]],
                         texture2d<float, access::read> normal [[texture(2)]],
                         texture2d<float, access::write> out [[texture(3)]],
                         constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float3 lost = c.rgb - seenWith(c.rgb, f.visionRepair);
    // Red-green losses go into blue and lightness; blue-yellow into red and green.
    float3x3 shift = f.visionRepair == 3 ? float3x3(float3(1, 0, 0), float3(0, 1, 0), float3(0.7, 0.7, 0))
                                         : float3x3(float3(0, 0.7, 0.7), float3(0, 1, 0), float3(0, 0, 1));
    c.rgb = saturate(c.rgb + transpose(shift) * lost);
    out.write(c, pixel);
}

// Simulation after the palette, on the finished pixels: the picture as such a viewer sees it.
kernel void simulateVision(uint2 pixel [[thread_position_in_grid]],
                           texture2d<float, access::read> image [[texture(0)]],
                           texture2d<float, access::write> out [[texture(1)]],
                           constant Finish &f [[buffer(0)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = image.read(pixel);
    c.rgb = seenWith(c.rgb, f.visionSimulate);
    out.write(c, pixel);
}

// MARK: Mixed resolution
//
// The scene on the art grid, the sky behind it at the screen's own
// resolution: wherever an art pixel shows only background (nothing of the
// scene covers any of it), the screen pixel shows the sky as seen along its
// own ray, smooth, instead of the art pixel's blocky, palette-matched sky.
struct PresentSky {
    float4x4 viewToWorld;
    float2 targetSize;
    float2 artSize;
    float2 shift;
    float pixelSize;
    float focal;         // the screen's focal length in pixels
    float aspect;        // how many times as wide as tall an art pixel is
    float pad0, pad1, pad2;
};

kernel void presentWithSky(uint2 pixel [[thread_position_in_grid]],
                           texture2d<float, access::read> art [[texture(0)]],
                           texture2d<float, access::write> target [[texture(1)]],
                           texture2d<float, access::read> coverage [[texture(2)]],
                           constant PresentSky &p [[buffer(0)]],
                           constant Sky &sky [[buffer(1)]]) {
    if (pixel.x >= uint(p.targetSize.x) || pixel.y >= uint(p.targetSize.y)) return;
    float2 at = (float2(pixel) + 0.5 - 0.5 * p.targetSize) / (p.pixelSize * float2(p.aspect, 1.0)) + 0.5 * p.artSize - p.shift;
    uint2 texel = uint2(clamp(int2(floor(at)), int2(0), int2(p.artSize) - 1));
    float4 c = art.read(texel);
    if (coverage.read(texel).a <= 0.0) {
        float2 point = float2(float(pixel.x) + 0.5 - 0.5 * p.targetSize.x, 0.5 * p.targetSize.y - float(pixel.y) - 0.5);
        float3 d = normalize((p.viewToWorld * float4(normalize(float3(point / p.focal, -1.0)), 0)).xyz);
        c = float4(skyColor(d, sky), 1);
    }
    target.write(c, pixel);
}
