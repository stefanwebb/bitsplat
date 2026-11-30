#include "ShaderCommon.h"

// The deferred pipeline: 3D drawn as pixel art the way t3ssel8r's renders
// are. The tile pipeline of Shaders.metal lights every splat when it projects
// it, so a pixel's light is whatever its splats brought with them, and the
// edge of a shadow or of a band of light is as soft as the splats are large.
// Here the splats keep their own colours (FLAG_DEFERRED) and the rasteriser
// records, for every art pixel, the colour, depth and normal of the one
// surface it shows. The passes in this file then work on whole art pixels:
//
//   shadePixels     light each pixel from the sun and the lamps, in a few flat
//                   tones, with shadows that end on a pixel's edge; then draw
//                   lines from the depth and normal of its four neighbours, a
//                   darker one along silhouettes and a lighter one along the
//                   edges that face the camera
//   presentSmooth   enlarge the art grid onto the screen with every art pixel
//                   flat inside and blended over one screen pixel at its
//                   border, so that sliding the picture by part of an art
//                   pixel, as a snapped camera does, moves it smoothly

// Must match `DeferredUniforms` in Deferred.swift.
struct Deferred {
    float4x4 viewToWorld;
    float4x4 viewToLight;  // view space to the sun's shadow map: x, y in texels, z depth from the sun
    float4 light;          // xyz: towards the sun in view space; w: the ambient level
    float4 sunColor;       // rgb: the colour of the sun's light; w: its strength
    float4 shadeColor;     // rgb: the colour of the light that reaches what the sun does not
    float4 probeOrigin;    // the corner of the bounce-light probe grid in world space; w: a cell's size
    float4 rimColor;       // rgb: the facing colour; w: how much of it shows at grazing angles
    uint2 size;            // the art grid
    float focal;           // its focal length in pixels
    float stretch;         // the grid's horizontal focal length over `focal`
    float2 shift;          // the shift it was drawn with
    float ortho;           // orthographic projection: the depth points are projected as if at, 0 for perspective
    float horizon;         // nothing farther off than this is outlined
    uint shadowSize;       // the shadow map's side in texels, 0 for no shadows
    float shadowBias;
    float glassDepthScale; // the glass map's depth units per world unit, 0 for no glass
    uint lampCount;
    uint lampShadows;      // how many of the lamps, counting from the first, have a shadow map
    uint lampShadowSize;
    uint probeSide;        // probes along each edge of the grid, 0 for no bounce light
    float bounce;
    float bands;           // the steps sunlight comes in between the shade and full light, 0 for smooth shading
    float lampBands;       // and the steps a lamp's light falls off in
    float edgeShade;       // how much darker an outline is than what it outlines, 0 for none
    float edgeLight;       // how much lighter an edge that faces the camera is, 0 for none
    float creaseShade;     // how much darker an inside corner is, 0 for none
    float specular;        // highlights, as a flat patch of light, 0 for none
    float roughness;
    float subsurface;      // sunlight through thin parts from behind
    float subsurfaceDepth;
    uint clouds;           // non-zero when the sky's clouds shade the scene
    uint shadows;          // non-zero when the shadow map darkens what the sun does not reach (it may be there only for how thick things are)
    float shadeForm;       // the share by which the light in shade rises towards the sun and falls away from it, 0 for one flat tone
};

// The view-space point a pixel's surface lies at, from its depth.
static inline float3 pixelPoint(int2 pixel, float depth, constant Deferred &d) {
    float2 point = float2(float(pixel.x) + 0.5 - 0.5 * float(d.size.x), 0.5 * float(d.size.y) - float(pixel.y) - 0.5) - d.shift;
    return float3(point * (d.ortho > 0.0 ? d.ortho : depth) / float2(d.focal * d.stretch, d.focal), -depth);
}

// A level of light, 0 to 1, in flat tones: rounded up to the next of `bands`
// even steps, so that whatever the light reaches at all is at least on the
// first step, and only what it does not reach is in the tone of the shade.
// (The step every toon shader in this family takes: ceil(d * cuts) / cuts.)
// With no bands the level is left as it is.
static inline float toned(float level, float bands) {
    if (bands < 1.0) return level;
    return ceil(saturate(level) * bands - 0.02) / bands;
}

// How much of the sun reaches a view-space point: a vote among the 3 x 3
// texels of the shadow map round it, which takes the stair-steps off the
// map's own texels and still gives a yes or a no. `thickness` is how far the
// sunlight has travelled through whatever lies in front of the point.
static inline float sunReaches(float3 v, constant Deferred &d, const device uint *shadow, thread float &thickness) {
    float3 at = (d.viewToLight * float4(v, 1)).xyz;
    int2 texel = int2(floor(at.xy));
    float lit = 0.0, nearest = INFINITY;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            int2 t = clamp(texel + int2(x, y), int2(0), int2(d.shadowSize) - 1);
            float occluder = as_type<float>(shadow[uint(t.y) * d.shadowSize + uint(t.x)]);
            nearest = min(nearest, occluder);
            lit += at.z <= occluder + d.shadowBias ? 1.0 : 0.0;
        }
    }
    thickness = max(at.z - nearest, 0.0);
    return lit / 9.0;
}

// A neighbour stands in front of nothing of this pixel's surface, and this
// pixel is on an outline, when it is this many art pixels' widths deeper and
// lies that far off the plane of this pixel's surface. (Depth alone would
// outline every row of a floor that runs away from the camera.)
#define EDGE_DEPTH_STEP 1.5
#define EDGE_PLANE_STEP 1.5
// Two faces meet in an edge worth a line where their normals differ by this
// much: 1 - cosine of the angle between them, summed over the neighbours.
#define EDGE_TURN 0.1

// Per art pixel: its light, and its lines.
kernel void shadePixels(uint2 pixel [[thread_position_in_grid]],
                        texture2d<float, access::read> colors [[texture(0)]],
                        texture2d<float, access::read> depths [[texture(1)]],
                        texture2d<float, access::read> normals [[texture(2)]],
                        texture2d<float, access::write> out [[texture(3)]],
                        constant Deferred &d [[buffer(0)]],
                        const device uint *shadow [[buffer(1)]],
                        const device uint *glassMap [[buffer(2)]],
                        const device Lamp *lamps [[buffer(3)]],
                        const device float2 *lampMoments [[buffer(4)]],
                        const device float4 *probes [[buffer(5)]],
                        constant Sky &sky [[buffer(6)]]) {
    if (pixel.x >= d.size.x || pixel.y >= d.size.y) return;
    float4 color = colors.read(pixel);
    float4 surface = normals.read(pixel);
    if (surface.w == 0.0) {             // nothing is drawn here: the backdrop, as it is
        out.write(color, pixel);
        return;
    }
    float depth = depths.read(pixel).r;
    float3 n = surface.xyz;
    float glow = saturate(surface.w - 1.0);
    float3 v = pixelPoint(int2(pixel), depth, d);
    float3 toEye = d.ortho > 0.0 ? float3(0, 0, 1) : normalize(-v);
    float3 albedo = color.rgb;

    // The sun. A pixel is in its light or out of it: the shadow map and the
    // clouds each give a yes or a no, so a shadow ends on a pixel's edge.
    float facing = dot(n, d.light.xyz);
    float reach = d.sunColor.w, thickness = 0.0;
    float3 stain = d.sunColor.rgb;
    if (d.shadowSize > 0) {
        // Looked up a little way out along the normal, so that a surface
        // does not shadow itself where it slopes away from the sun.
        float lit = sunReaches(v + n * d.shadowBias * (1.0 + 2.0 * (1.0 - abs(facing))), d, shadow, thickness);
        if (d.shadows != 0) reach *= d.bands >= 1.0 ? step(0.5, lit) : lit;
        // Sunlight that has come through glass arrives in the glass's colour.
        if (d.glassDepthScale > 0.0) {
            float3 at = (d.viewToLight * float4(v, 1)).xyz;
            int2 texel = int2(floor(at.xy));
            if (all(texel >= 0) && all(texel < int2(d.shadowSize))) {
                uint key = glassMap[uint(texel.y) * d.shadowSize + uint(texel.x)];
                if (key != 0xffffffffu && at.z * d.glassDepthScale > float(key >> 16) + 4.0) {
                    stain *= float3((key >> 11) & 31u, (key >> 5) & 63u, key & 31u) / float3(31, 63, 31);
                }
            }
        }
    }
    if (d.clouds != 0) {
        float under = cloudLight((d.viewToWorld * float4(v, 1)).xyz, sky);
        reach *= d.bands >= 1.0 ? mix(1.0 - sky.cloudShadow, 1.0, step(1.0 - 0.5 * sky.cloudShadow, under)) : under;
    }
    // (Each step stands for the levels that round up to it, so it is as
    // bright as the middle of them: the picture is then as bright as a
    // smoothly shaded one.)
    float sun = toned(reach * max(facing, 0.0), d.bands);
    if (d.bands >= 1.0) sun = max(sun - 0.5 / d.bands, 0.0);
    // Light through thin parts from behind, on the side turned away.
    float through = 0.0;
    if (d.subsurface > 0.0 && d.shadowSize > 0) {
        through = toned(d.subsurface * d.sunColor.w * exp(-thickness / max(d.subsurfaceDepth, 1e-6) * 1.1) * saturate(0.5 - 0.5 * facing), d.bands);
    }
    // The shade is not one flat tone: what the sun does not reach still
    // shows which way it faces, lighter towards the sun and darker away
    // from it, in the same steps and with no colour of its own.
    float form = toned(0.5 + 0.5 * facing, d.bands);
    if (d.bands >= 1.0) form = max(form - 0.5 / d.bands, 0.0);
    float ambient = d.light.w * (1.0 + d.shadeForm * (2.0 * form - 1.0));
    float3 light = ambient * d.shadeColor.rgb + (1.0 - d.light.w) * (1.4 * sun * stain + through * d.sunColor.rgb);
    // What glows shows that share of its colour whatever the light does.
    float3 rgb = albedo * mix(light, float3(1.0), glow);

    // The lamps: each one's light falls off in steps, as rings on the floor round it.
    float3 lamped = float3(0), shine = float3(0);
    float gloss = 2.0 / max(pow(d.roughness, 4.0), 1e-3);
    for (uint i = 0; i < d.lampCount; i++) {
        float3 towards;
        float3 lampRGB = lampLight(lamps[i], v, n, towards);
        float most = max(lampRGB.r, max(lampRGB.g, lampRGB.b));
        if (most <= 0.0) continue;
        float3 hue = lampRGB / most;
        float brightest = max(lamps[i].color.r, max(lamps[i].color.g, lamps[i].color.b));
        float amount = most / max(brightest, 1e-6);
        if (i < d.lampShadows) {
            float3 off = v + n * (0.02 * length(v - lamps[i].position.xyz)) - lamps[i].position.xyz;
            float seen = lampVisibility(i, (d.viewToWorld * float4(off, 0)).xyz, d.lampShadowSize, lampMoments);
            amount *= d.bands >= 1.0 ? step(0.5, seen) : seen;
        }
        if (d.lampBands >= 1.0) amount = floor(saturate(amount) * d.lampBands + 0.5) / d.lampBands;
        lamped += hue * brightest * amount;
        if (d.specular > 0.0 && amount > 0.0) {
            float glint = pow(saturate(dot(n, normalize(towards + toEye))), gloss);
            shine += hue * brightest * amount * (d.bands >= 1.0 ? step(0.5, glint) : glint);
        }
    }
    if (d.probeSide > 0) {
        float3 worldNormal = normalize((d.viewToWorld * float4(n, 0)).xyz);
        lamped += d.bounce * bounceLight((d.viewToWorld * float4(v, 1)).xyz, worldNormal, d.probeOrigin, d.probeSide, probes);
    }
    rgb += albedo * lamped;
    // Highlights are a flat patch of light where the surface throws the sun at the camera.
    if (d.specular > 0.0 && sun > 0.0) {
        float glint = pow(saturate(dot(n, normalize(d.light.xyz + toEye))), gloss);
        shine += stain * reach * (d.bands >= 1.0 ? step(0.5, glint) : glint);
    }
    rgb += 0.35 * d.specular * shine;
    if (d.rimColor.w > 0.0) rgb = mix(rgb, d.rimColor.rgb, d.rimColor.w * toned(pow(1.0 - saturate(dot(n, toEye)), 3.0), d.bands));

    // Lines, from the four neighbours. An outline belongs to the nearer of
    // two surfaces and is drawn on its own pixels; an edge between two faces
    // of one form is drawn on one of them only, so both are one pixel wide.
    if (d.edgeShade > 0.0 || d.edgeLight > 0.0 || d.creaseShade > 0.0) {
        float pixelWorld = (d.ortho > 0.0 ? d.ortho : depth) / d.focal;      // an art pixel's width at this depth
        bool outline = false;
        float ridge = 0.0, crease = 0.0;
        const int2 around[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
        for (uint i = 0; i < 4; i++) {
            int2 at = int2(pixel) + around[i];
            if (any(at < 0) || any(at >= int2(d.size))) continue;
            float4 other = normals.read(uint2(at));
            if (other.w == 0.0) {
                outline = outline || depth < d.horizon;
                continue;
            }
            float beyond = depths.read(uint2(at)).r;
            float3 there = pixelPoint(at, beyond, d);
            // How far the neighbour's surface stands off the plane of this
            // pixel's: behind it (negative) round an outward corner, in
            // front of it in an inside one.
            float off = dot(n, there - v);
            float deeper = beyond - depth;
            if (deeper > EDGE_DEPTH_STEP * pixelWorld && abs(off) > EDGE_PLANE_STEP * pixelWorld) {
                outline = outline || depth < d.horizon;
            } else if (deeper > -EDGE_DEPTH_STEP * pixelWorld) {
                // The two pixels are on faces that meet. Of the two, the
                // line goes on the one that faces more up, right and towards
                // the camera, where a pixel artist puts the light on an edge.
                float mine = smoothstep(-0.01, 0.01, dot(n - other.xyz, float3(1, 1, 1)));
                float turn = (1.0 - dot(n, other.xyz)) * mine;
                if (off <= 0.0) ridge += turn; else crease += turn;
            }
        }
        if (outline) rgb *= 1.0 - d.edgeShade;
        else if (ridge >= EDGE_TURN && ridge >= crease) rgb *= 1.0 + d.edgeLight;
        else if (crease >= EDGE_TURN) rgb *= 1.0 - d.creaseShade;
    }
    out.write(float4(saturate(rgb), color.a), pixel);
}

// Must match `PresentUniforms` in PixelArt.swift (as `Present` in Shaders.metal does).
struct SmoothPresent {
    float2 targetSize;
    float2 artSize;      // the grid, which has a spare pixel all round
    float2 shift;        // art pixels the image is slid by, for sub-pixel camera moves
    float pixelSize;     // target pixels per art pixel, down
    float aspect;        // and how many times as wide as tall an art pixel is
};

// Per target pixel: the art pixels it lies over, each by the share of it
// that it covers. A target pixel wholly inside one art pixel takes that
// pixel's colour untouched; one that straddles a border between two takes a
// mix of both in proportion. That is all the smoothing there is, a band one
// target pixel wide along the borders, and it is what lets the picture be
// slid by any part of an art pixel without its pixels changing width as they
// go. Colours are mixed as light, not as their encoded values.
kernel void presentSmooth(uint2 pixel [[thread_position_in_grid]],
                          texture2d<float, access::read> art [[texture(0)]],
                          texture2d<float, access::write> target [[texture(1)]],
                          constant SmoothPresent &p [[buffer(0)]]) {
    if (pixel.x >= uint(p.targetSize.x) || pixel.y >= uint(p.targetSize.y)) return;
    float2 scale = p.pixelSize * float2(p.aspect, 1.0);
    // The target pixel's span on the art grid.
    float2 centre = (float2(pixel) + 0.5 - 0.5 * p.targetSize) / scale + 0.5 * p.artSize - p.shift;
    float2 low = centre - 0.5 / scale, high = centre + 0.5 / scale;
    int2 first = int2(floor(low)), second = int2(floor(high));
    // The share of the span that lies in the second art pixel, each way.
    float2 share = select(float2(0), saturate((high - float2(second)) / (high - low)), second > first);
    int2 last = int2(p.artSize) - 1;
    first = clamp(first, int2(0), last);
    second = clamp(second, int2(0), last);
    float4 a = art.read(uint2(first)), b = art.read(uint2(second.x, first.y));
    float4 c = art.read(uint2(first.x, second.y)), e = art.read(uint2(second));
    float3 top = mix(linearFromDisplay(a.rgb), linearFromDisplay(b.rgb), share.x);
    float3 bottom = mix(linearFromDisplay(c.rgb), linearFromDisplay(e.rgb), share.x);
    float alpha = mix(mix(a.a, b.a, share.x), mix(c.a, e.a, share.x), share.y);
    target.write(float4(displayFromLinear(mix(top, bottom, share.y)), alpha), pixel);
}
