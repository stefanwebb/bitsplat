// Definitions shared by Shaders.metal (the renderer) and Effects.metal (the
// passes that work on the finished image).
#pragma once
#include <metal_stdlib>
using namespace metal;

static inline uint packNormal(float3 n) {
    uint3 q = uint3(round(saturate(n * 0.5 + 0.5) * 1023.0));
    return q.x | q.y << 10 | q.z << 20;
}

static inline float3 unpackNormal(uint packed) {
    float3 q = float3(packed & 1023u, (packed >> 10) & 1023u, (packed >> 20) & 1023u);
    return normalize(q / 1023.0 * 2.0 - 1.0);
}

// Display-space (sRGB-encoded) rgb to OKLab, where distances match how
// different colours look. Must match `OKLab` in PixelArt.swift.
static inline float3 oklab(float3 srgb) {
    float3 c = select(pow((srgb + 0.055) / 1.055, float3(2.4)), srgb / 12.92, srgb <= 0.04045);
    float3 lms = pow(max(float3(0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z,
                                0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z,
                                0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z), 0.0), float3(1.0 / 3.0));
    return float3(0.2104542553 * lms.x + 0.7936177850 * lms.y - 0.0040720468 * lms.z,
                  1.9779984951 * lms.x - 2.4285922050 * lms.y + 0.4505937099 * lms.z,
                  0.0259040371 * lms.x + 0.7827717662 * lms.y - 0.8086757660 * lms.z);
}

// OKLab back to display-space rgb, clipped to the gamut.
static inline float3 fromOklab(float3 lab) {
    float3 lms = float3(lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z,
                        lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z,
                        lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z);
    lms = lms * lms * lms;
    float3 c = saturate(float3(4.0767416621 * lms.x - 3.3077115913 * lms.y + 0.2309699292 * lms.z,
                               -1.2684380046 * lms.x + 2.6097574011 * lms.y - 0.3413193965 * lms.z,
                               -0.0041960863 * lms.x - 0.7034186147 * lms.y + 1.7076147010 * lms.z));
    return select(1.055 * pow(c, float3(1.0 / 2.4)) - 0.055, c * 12.92, c <= 0.0031308);
}

static inline float3 linearFromDisplay(float3 srgb) {
    return select(pow((srgb + 0.055) / 1.055, float3(2.4)), srgb / 12.92, srgb <= 0.04045);
}

static inline float3 displayFromLinear(float3 c) {
    c = max(c, 0.0);
    return select(1.055 * pow(c, float3(1.0 / 2.4)) - 0.055, c * 12.92, c <= 0.0031308);
}

static inline float luminance(float3 rgb) { return dot(rgb, float3(0.2126, 0.7152, 0.0722)); }

// A palette colour, as it is shown and as it is matched.
// Must match `PaletteEntry` in Renderer.swift.
struct PaletteEntry {
    float4 rgb;      // what it shows (under the mood)
    float4 lab;      // what it is matched as: its daytime colour in OKLab,
    float4 day;      // and in display-space rgb
};

// The 4 x 4 ordered-dither pattern: every level from 0 to 15 once, arranged
// so that neighbours differ as much as possible.
static inline float bayer(uint2 p) {
    const uint pattern[16] = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
    return (float(pattern[(p.x & 3) + ((p.y & 3) << 2)]) + 0.5) / 16.0;
}

#define MATCH_PERCEPTUAL 0u
#define MATCH_RGB 1u
#define MATCH_BRIGHTNESS 2u
#define MATCH_CHROMA 3u
#define MATCH_HUE 4u

// Where a colour lies in the space a palette is matched in: the distance
// between two colours is the distance between their points, so the nearest
// entry, and how far a colour lies between two entries, are both measured
// there. `lab` is in OKLab, `rgb` the same colour in display space.
static inline float3 matchPoint(float3 lab, float3 rgb, uint match, float chromaWeight) {
    switch (match) {
    // Weighted rgb: green counts most and blue least, as the eye weighs them.
    case MATCH_RGB: return rgb * float3(sqrt(0.30), sqrt(0.55), sqrt(0.15));
    // Lightness alone: hue and colourfulness are ignored.
    case MATCH_BRIGHTNESS: return float3(lab.x, 0, 0);
    // Lightness and colourfulness, whatever the hue.
    case MATCH_CHROMA: return float3(lab.x, 2.0 * length(lab.yz), 0);
    // Hue first: the direction of a colour in the colour plane counts for
    // more than its lightness.
    case MATCH_HUE: return float3(0.6 * lab.x, 2.0 * lab.yz);
    default: return lab * float3(1, sqrt(chromaWeight), sqrt(chromaWeight));
    }
}

#define BLUE_SIDE 64u          // the blue-noise tile is BLUE_SIDE x BLUE_SIDE; must match Renderer.blueNoiseSide

// A cheap integer hash, for patterns that must look random but stay put.
static inline uint hashUint(uint x) {
    x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16;
    return x;
}
static inline float hash01(uint x) { return float(hashUint(x) & 0xffffffu) / 16777216.0; }
static inline float hash2(int2 p) { return hash01(uint(p.x) * 73856093u ^ uint(p.y) * 19349663u); }
static inline float hash3(int3 p) { return hash01(uint(p.x) * 73856093u ^ uint(p.y) * 19349663u ^ uint(p.z) * 83492791u); }

// Smooth value noise and a few octaves of it, for clouds, ripples and the like.
static inline float valueNoise(float2 p) {
    int2 i = int2(floor(p));
    float2 f = fract(p), w = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash2(i), hash2(i + int2(1, 0)), w.x), mix(hash2(i + int2(0, 1)), hash2(i + int2(1, 1)), w.x), w.y);
}
static inline float fbm(float2 p, uint octaves) {
    float sum = 0.0, amplitude = 0.5;
    for (uint i = 0; i < octaves; i++) {
        sum += amplitude * valueNoise(p);
        p = float2(1.6 * p.x - 1.2 * p.y, 1.2 * p.x + 1.6 * p.y) + 17.0;
        amplitude *= 0.5;
    }
    return sum / (1.0 - amplitude * 2.0);
}

// The palette entry nearest a colour, as matched under `match`.
static inline uint nearestEntry(float3 rgb, const device PaletteEntry *palette, uint count, uint match, float chromaWeight,
                                float lightnessScale, float lightnessOffset) {
    float3 lab = oklab(saturate(rgb));
    lab.x = lab.x * lightnessScale + lightnessOffset;
    float3 at = matchPoint(lab, saturate(rgb), match, chromaWeight);
    uint best = 0;
    float nearest = INFINITY;
    for (uint i = 0; i < count; i++) {
        float3 d = at - matchPoint(palette[i].lab.xyz, palette[i].day.rgb, match, chromaWeight);
        if (dot(d, d) < nearest) { nearest = dot(d, d); best = i; }
    }
    return best;
}

// MARK: Sky
//
// A procedural sky: a gradient from the horizon up to the zenith and down to
// the ground, optionally in flat bands, a sun disc with a glow round it, and
// a field of clouds on a plane high over the scene, drifting with the clock.
// The image's background, reflections and the clouds' shadows all read it.
// Must match `SkyUniforms` in Effects.swift.
struct Sky {
    float4 zenith;
    float4 horizon;
    float4 ground;
    float4 sun;            // xyz: towards the sun in world space; w: cosine of the disc's radius (0 for no disc)
    float4 sunColor;
    float4 cloudColor;
    float4 eye;            // the camera in world space; w: the height of the cloud plane
    float4 scene;          // the scene's centre in world space, and its radius
    float cloudScale;      // features per world unit on the cloud plane
    float cloudCoverage;   // 0 to 1
    float cloudShadow;     // how much clouds darken the sunlight on the scene below
    float bands;           // flat bands in the gradient, 0 for a smooth one
    float time;
    float on;              // non-zero when the sky is drawn
    float horizonBands;    // painted bands of land round the horizon, 0 to 4
    float sunGlow;         // how strongly the sky glows round the sun
};

// How much cloud there is at a point of the cloud plane, 0 to 1.
static inline float cloudCover(float2 at, constant Sky &sky) {
    float2 p = at * sky.cloudScale + float2(0.6, 0.25) * sky.time * 0.05;
    float n = fbm(p, 5);
    return smoothstep(1.0 - sky.cloudCoverage, 1.0 - sky.cloudCoverage + 0.18, n);
}

// The sky's colour seen along world-space direction d.
static inline float3 skyColor(float3 d, constant Sky &sky) {
    float h = d.y;
    float up = sqrt(saturate(h));
    if (sky.bands > 0.0) up = floor(up * sky.bands + 0.5) / sky.bands;
    float3 color = h >= 0.0 ? mix(sky.horizon.rgb, sky.zenith.rgb, up) : mix(sky.horizon.rgb, sky.ground.rgb, saturate(-h * 6.0));
    float facing = dot(d, sky.sun.xyz);
    color += sky.sunColor.rgb * sky.sunGlow * pow(saturate(facing), 48.0);
    if (sky.sun.w > 0.0) color = mix(color, sky.sunColor.rgb, smoothstep(sky.sun.w - 0.00015, sky.sun.w + 0.00015, facing));
    // Horizon bands: rings of land round the scene, each a silhouette on a
    // cylinder (mountains far off, then hills, then a line of trees), drawn
    // farthest first. Each ray meets each cylinder at its own place, so the
    // nearer bands slide past the farther ones as the camera moves.
    for (int band = int(sky.horizonBands) - 1; band >= 0; band--) {
        float k = float(band) / 3.0;                         // 0 nearest ... 1 farthest
        float2 from = sky.eye.xz - sky.scene.xz;
        // The rings stand round the scene, and always beyond the camera,
        // however far out it is: seen from outside, a ring's far wall
        // would hang in the sky upside down.
        float radius = max(sky.scene.w * (2.5 + 6.0 * k * k + 1.5 * k), length(from) * 1.15 + sky.scene.w * (0.5 + 1.5 * k));
        float2 along = d.xz;
        float a = dot(along, along), b = dot(from, along), c = dot(from, from) - radius * radius;
        float root = b * b - a * c;
        if (a < 1e-8 || root < 0.0) continue;
        float t = (-b + sqrt(root)) / a;                     // the far crossing: the camera is inside
        if (t <= 0.0) continue;
        float3 hit = sky.eye.xyz + d * t;
        float2 round = normalize(hit.xz - sky.scene.xz);
        float frequency = 2.0 + 10.0 * (1.0 - k);
        float rough = band == 0 ? fbm(round * frequency * 3.0 + 3.1, 3) : fbm(round * frequency + float(band) * 7.3, 4);
        float top = sky.scene.y - sky.scene.w + sky.scene.w * (0.3 + (0.4 + 2.2 * k) * rough);
        if (hit.y < top) {
            float haze = 0.15 + 0.6 * k;
            float3 land = sky.ground.rgb * (0.55 + 0.25 * k) * float3(0.85, 1.0, 0.8);
            color = mix(land, sky.horizon.rgb, haze);
        }
    }
    if (sky.cloudCoverage > 0.0 && h > 0.01) {
        float3 onPlane = sky.eye.xyz + d * (sky.eye.w - sky.eye.y) / h;
        float cover = cloudCover(onPlane.xz, sky) * saturate(h * 10.0);
        float3 lit = sky.cloudColor.rgb * (0.75 + 0.25 * saturate(facing + 0.5));
        color = mix(color, lit, cover);
    }
    return color;
}

// How much sunlight reaches a world-space point past the clouds, 0 to 1.
static inline float cloudLight(float3 p, constant Sky &sky) {
    if (sky.cloudCoverage <= 0.0 || sky.cloudShadow <= 0.0 || sky.sun.y <= 0.01) return 1.0;
    float3 onPlane = p + sky.sun.xyz * (sky.eye.w - p.y) / sky.sun.y;
    return 1.0 - sky.cloudShadow * cloudCover(onPlane.xz, sky);
}
