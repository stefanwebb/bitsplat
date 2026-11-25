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
};

// The view-space point a pixel's surface lies at, from its depth.
static inline float3 viewPoint(uint2 pixel, float depth, constant Finish &f) {
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(f.size.x), 0.5 * float(f.size.y) - float(pixel.y) - 0.5) - f.shift;
    return float3(point * depth / f.focal, -depth);
}

// The direction of a pixel's ray in view space.
static inline float3 viewRay(uint2 pixel, constant Finish &f) {
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(f.size.x), 0.5 * float(f.size.y) - float(pixel.y) - 0.5) - f.shift;
    return normalize(float3(point / f.focal, -1.0));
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
        float turn = hash2(int2(pixel)) * M_PI_F * 0.25;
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
        float jitter = hash2(int2(pixel));
        float shade = 0.0;
        for (uint i = 0; i < 16; i++) {
            float3 q = p + f.light.xyz * step * (float(i) + jitter);
            if (-q.z <= 0.0) break;
            float2 at = f.focal * q.xy / -q.z + f.shift;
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
        float3 d = normalize((f.viewToWorld * float4(viewRay(pixel, f), 0)).xyz);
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
                const device uint *shadow [[buffer(1)]]) {
    if (pixel.x >= f.size.x || pixel.y >= f.size.y) return;
    float4 c = color.read(pixel);
    float d = depth.read(pixel).r;
    float3 ray = viewRay(pixel, f);
    float3 worldRay = (f.viewToWorld * float4(ray, 0)).xyz;
    float3 eye = f.viewToWorld[3].xyz;
    bool surface = d < INFINITY;
    float distance = surface ? d / max(-ray.z, 1e-4) : 4.0 * f.sceneRadius;
    if (surface && f.fogDensity > 0.0) {
        // The density falls off exponentially with height above the
        // scene's foot; integrated along the ray, by the mean height.
        float meanHeight = eye.y + worldRay.y * distance * 0.5 - f.fogBase;
        float thickness = f.fogDensity * exp(-max(meanHeight, 0.0) / max(f.fogFalloff, 1e-6)) * distance;
        float amount = 1.0 - exp(-thickness);
        if (f.fogBands > 0.0) amount = floor(amount * f.fogBands + 0.5) / f.fogBands;
        c.rgb = mix(c.rgb, f.fogColor.rgb, amount * max(c.a, surface ? 1.0 : 0.0));
    }
    if (f.scatter > 0.0 && f.shadowSize > 0) {
        float march = min(distance, 4.0 * f.sceneRadius);
        float step = march / 24.0;
        float jitter = hash2(int2(pixel));
        float lit = 0.0;
        for (uint i = 0; i < 24; i++) {
            float3 p = ray * (step * (float(i) + jitter));
            float3 at = (f.viewToLight * float4(p, 1)).xyz;
            int2 texel = int2(floor(at.xy));
            if (any(texel < 0) || any(texel >= int2(f.shadowSize))) { lit += 1.0; continue; }
            lit += at.z <= as_type<float>(shadow[uint(texel.y) * f.shadowSize + uint(texel.x)]) + f.shadowBias ? 1.0 : 0.0;
        }
        float g = 0.6, cosine = dot(ray, f.light.xyz);
        float phase = (1.0 - g * g) / (4.0 * M_PI_F * pow(1.0 + g * g - 2.0 * g * cosine, 1.5));
        float density = max(f.fogDensity, 0.3 / f.sceneRadius);
        c.rgb += f.scatter * float3(1.0, 0.95, 0.82) * phase * 4.0 * (lit / 24.0) * (1.0 - exp(-density * march));
    }
    out.write(c, pixel);
}
