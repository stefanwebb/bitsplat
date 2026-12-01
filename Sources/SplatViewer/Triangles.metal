#include "ShaderCommon.h"

// The triangle pipeline: the same picture as the deferred pipeline's, drawn
// the way a game engine draws it. Every built-in scene and every .glb file is
// a triangle mesh before it is anything else; the other pipelines cover that
// mesh in Gaussian splats and draw the splats with compute kernels. This one
// draws the mesh itself, with the GPU's own rasteriser: a vertex and a
// fragment function, a depth buffer, no splat anywhere. It is here so that
// the two ways of drawing can be put side by side.
//
//   triangleVertex, triangleFragment     the mesh onto the art grid: per pixel
//                                        the colour, depth and normal of the
//                                        one surface it shows, unlit, exactly
//                                        what the deferred pipeline's
//                                        rasteriser leaves for shadePixels
//                                        (Deferred.metal), which then lights
//                                        and outlines the pixels of either
//   takeNearer                           what is too thin for the pixels'
//                                        centres to catch, from several
//                                        samples to a pixel
//   triangleShadowVertex, ...Fragment    the mesh seen from the sun, depth only
//   triangleShadowResolve                that depth into the shadow map the
//                                        shading passes read
//   triangleLampVertex, ...Fragment      the mesh seen from each lamp, on the
//                                        six faces of a cube
//   triangleLampResolve                  the cubes into the lamps' octahedral maps
//   triangleBounce                       the light the mesh throws back, into the bounce-light probes
//   closeCracks                          hairline cracks in a surface, closed on the grid
//   joinHalves                           two pictures side by side

// Must match `TriangleCorner` in Triangles.swift: one corner of one triangle.
// Faces have attributes of their own (a texture, an opacity, a glow), so the
// mesh is drawn unindexed, three corners to a face, and each corner says
// which of the posed vertices it stands at.
struct TriangleCorner {
    uint point;      // which of the mesh's posed vertices
    uint color;        // its vertex's colour, display space, and in alpha its face's opacity
    float2 uv;
    uint face;         // the triangle's number in the mesh
    float glow;        // how much of its colour its face shows whatever the light does
    float sheen;       // how much its face shines like water
    uint bounce;       // its face's colour as a whole (its texture's included) and opacity, for the bounce-light probes
};

// Must match `TriangleFrame` in Triangles.swift.
struct TriangleFrame {
    float4x4 viewToWorld;
    float4 light;      // xyz: towards the sun in view space
    float4 background;
    float2 size;       // the grid drawn on
    float2 shift;      // and the shift it is drawn with, in its pixels
    float focal;       // its focal length in pixels
    float stretch;     // the grid's horizontal focal length over `focal`
    float ortho;       // orthographic projection: the depth points are projected as if at, 0 for perspective
    float near;        // the depths the depth buffer spans
    float far;
    float time;
    float depthNear;   // the scene's depth range, for the view of depth
    float depthFar;
    uint show;         // 0 colour, 1 depth, 2 normals
    uint flags;
};

#define TRIANGLE_SHEEN 1u       // surfaces with a sheen mirror the backdrop and glint
#define TRIANGLE_SKY 2u         // and the backdrop is the sky

// Must match `TriangleInstance` in Triangles.swift.
struct TriangleInstance {
    float4x4 modelView;    // the model to view space; in the shadow passes, to the map's space or to the world
    float4 normal0;        // columns of the matrix taking model-space normals to view space
    float4 normal1;
    float4 normal2;
    uint flags;
    uint index;            // its place among the scene's instances
    uint pad0, pad1;
};

#define TRIANGLE_SMOOTH 1u      // shade with the vertices' normals, not each face's own

// Must match `TriangleMaterial` in Triangles.swift: what a run of faces shares.
struct TriangleMaterial {
    float cutoff;      // fragments whose alpha is below this are left out
    uint textured;
    uint blended;      // the texture's alpha scales the face's opacity
    uint pad;
};

struct TriangleVaryings {
    float4 position [[position]];
    // (Taken inside the triangle even when it misses the pixel's centre, as it can with several samples to a pixel.)
    float3 view [[centroid_perspective]];      // where the fragment is in view space
    float3 normal [[centroid_perspective]];
    float4 color [[centroid_perspective]];
    float2 uv [[centroid_perspective]];
    float2 ripple [[centroid_perspective]];    // where it is in the model's horizontal plane, for a sheen's ripples
    float glow [[flat]];
    float sheen [[flat]];
    uint face [[flat]];
};

// The mesh onto the grid. The projection is the tile pipeline's own (a focal
// length in pixels, a stretch, a shift), written as a clip-space position, so
// a pixel shows the same point of the scene whichever pipeline drew it.
vertex TriangleVaryings triangleVertex(uint id [[vertex_id]],
                                       const device TriangleCorner *corners [[buffer(0)]],
                                       const device float4 *positions [[buffer(1)]],
                                       const device float4 *normals [[buffer(2)]],
                                       constant TriangleFrame &f [[buffer(3)]],
                                       constant TriangleInstance &instance [[buffer(4)]]) {
    TriangleCorner corner = corners[id];
    float3 p = positions[corner.point].xyz;
    float3 n;
    if (instance.flags & TRIANGLE_SMOOTH) {
        n = normals[corner.point].xyz;
    } else {
        uint first = id - id % 3;
        float3 a = positions[corners[first].point].xyz, b = positions[corners[first + 1].point].xyz, c = positions[corners[first + 2].point].xyz;
        n = cross(b - a, c - a);
    }
    float3 v = (instance.modelView * float4(p, 1)).xyz;
    float depth = -v.z;
    float2 scale = float2(f.focal * f.stretch, f.focal) / (0.5 * f.size), shift = f.shift / (0.5 * f.size);
    TriangleVaryings out;
    if (f.ortho > 0.0) {
        out.position = float4(v.xy * scale / f.ortho + shift, (depth - f.near) / (f.far - f.near), 1.0);
    } else {
        out.position = float4(v.xy * scale + shift * depth, f.far * (depth - f.near) / (f.far - f.near), depth);
    }
    out.view = v;
    out.normal = float3x3(instance.normal0.xyz, instance.normal1.xyz, instance.normal2.xyz) * n;
    out.color = unpack_unorm4x8_to_float(corner.color);
    out.uv = corner.uv;
    out.ripple = p.xz;
    out.glow = corner.glow;
    out.sheen = corner.sheen;
    out.face = corner.face;
    return out;
}

struct TrianglePixel {
    float4 color [[color(0)]];     // the surface's own colour, display space; alpha is how much of the pixel it covers
    float depth [[color(1)]];      // its depth in view space
    float4 normal [[color(2)]];    // its normal in view space; w is 1 plus its glow, and 0 where there is no surface
    uint4 id [[color(3)]];         // which face of which instance it is; instance 0 is none
};

fragment TrianglePixel triangleFragment(TriangleVaryings in [[stage_in]],
                                        constant TriangleFrame &f [[buffer(3)]],
                                        constant TriangleInstance &instance [[buffer(4)]],
                                        constant TriangleMaterial &material [[buffer(5)]],
                                        constant Sky &sky [[buffer(6)]],
                                        texture2d<float> image [[texture(0)]],
                                        sampler imageSampler [[sampler(0)]]) {
    float3 rgb = saturate(in.color.rgb);
    float alpha = in.color.a;
    if (material.textured != 0) {
        // The texture's colour times the vertices' own, as light.
        float4 texel = image.sample(imageSampler, in.uv);
        if (material.blended != 0) alpha *= texel.a;
        else if (texel.a < material.cutoff) discard_fragment();
        rgb = displayFromLinear(linearFromDisplay(rgb) * texel.rgb);
    }
    // The normal for shading is turned to face the camera, as a splat's is.
    float3 toward = f.ortho > 0.0 ? float3(0, 0, -1) : normalize(in.view);
    float3 n = normalize(in.normal);
    bool turned = dot(n, toward) > 0.0;
    if (turned) n = -n;
    float depth = -in.view.z;
    if ((f.flags & TRIANGLE_SHEEN) && in.sheen > 0.0) {
        // A surface with a sheen, like water: the cull pass's treatment of
        // such a splat (see projectSplat in Shaders.metal), here per pixel.
        // Ripples too fine for the mesh bend the normal the colour is worked
        // out with; where the surface leans towards the light it is paler,
        // at a glancing view it mirrors the sky, and it glints where it
        // throws the light at the camera.
        float3 toEye = -toward;
        const float4 trains[5] = { float4(0.20, 0.98, 9.0, 0.10), float4(-0.50, 0.87, 14.0, 0.10), float4(0.71, 0.71, 21.0, 0.09),
                                   float4(-0.90, 0.44, 6.0, 0.09), float4(0.95, -0.31, 31.0, 0.06) };   // direction, radians per unit, slope
        float2 slope = float2(0);
        for (uint i = 0; i < 5; i++) {
            float2 heading = trains[i].xy, at = in.ripple;
            float bend = 1.3 * sin(0.31 * trains[i].z * dot(at, float2(-heading.y, heading.x)) + float(i) * 2.1 + 0.4 * f.time);
            slope += trains[i].w * heading * cos(trains[i].z * dot(at, heading) + 1.2 * sqrt(trains[i].z) * f.time + bend);
        }
        slope *= in.sheen / (1.0 + 0.03 * depth);
        float3 push = float3x3(instance.normal0.xyz, instance.normal1.xyz, instance.normal2.xyz) * float3(slope.x, 0, slope.y) * (turned ? 1.0 : -1.0);
        float3 rippled = normalize(n + push - n * dot(push, n));
        float lean = clamp((dot(rippled, f.light.xyz) - 0.8) / 0.14, -1.0, 1.0);
        rgb = max(rgb + in.sheen * lean * (lean > 0.0 ? float3(0.07, 0.25, 0.22) : float3(0.05, 0.11, 0.05)), 0.0);
        float mirror = 0.02 + 0.98 * pow(1.0 - saturate(dot(rippled, toEye)), 5.0);
        float3 mirroredSky = f.background.rgb;
        if (f.flags & TRIANGLE_SKY) mirroredSky = skyColor(normalize((f.viewToWorld * float4(reflect(-toEye, rippled), 0)).xyz), sky);
        rgb = mix(rgb, mirroredSky, in.sheen * mirror);
        float glint = pow(saturate(dot(rippled, normalize(f.light.xyz + toEye))), 160.0);
        rgb = min(rgb + in.sheen * glint * float3(1.0, 0.96, 0.84), 1.0);
    }
    if (f.show == 1) rgb = float3(1.0 - 0.9 * saturate((depth - f.depthNear) / (f.depthFar - f.depthNear)));
    else if (f.show == 2) rgb = n * 0.5 + 0.5;
    TrianglePixel out;
    out.color = float4(rgb, alpha);
    out.depth = depth;
    out.normal = float4(n, 1.0 + saturate(in.glow));
    out.id = uint4(in.face, instance.index + 1, as_type<uint>(depth), 0);
    return out;
}

// MARK: Samples
//
// A triangle is drawn on the pixels whose centres it covers, so anything
// thinner than a pixel (a rope, an oar, a blade of grass) is drawn on some of
// the pixels along it and missed on the rest: a dotted line. A splat cannot
// be thinner than a pixel, which is one of the things the two ways of drawing
// differ in. With `--triangle-samples` above 1 the mesh is drawn a second
// time with that many samples to a pixel, spread over it, and this pass looks
// among them: where one of a pixel's samples hit something that stands
// clearly in front of what its centre shows, the pixel takes that instead.
// What is thin is then drawn wherever it crosses a sample; every other pixel
// is left exactly as its centre found it, and each is still one whole
// surface, never a blend of two.

// How far in front, in art pixels' widths: twice the step that makes an
// outline. (At that step itself, a ledge that stands a pixel and a half
// proud of a wall would be taken on some pixels along its edge and not on
// others, as the two depths' difference wavered about the step.)
#define NEARER_STEP 3.0
kernel void takeNearer(uint2 pixel [[thread_position_in_grid]],
                       texture2d<float, access::read> color [[texture(0)]],
                       texture2d<float, access::read> depth [[texture(1)]],
                       texture2d<float, access::read> normal [[texture(2)]],
                       texture2d<float, access::write> outColor [[texture(3)]],
                       texture2d<float, access::write> outDepth [[texture(4)]],
                       texture2d<float, access::write> outNormal [[texture(5)]],
                       texture2d_ms<float, access::read> colors [[texture(6)]],
                       texture2d_ms<float, access::read> depths [[texture(7)]],
                       texture2d_ms<float, access::read> normals [[texture(8)]],
                       constant float4 &grid [[buffer(0)]]) {       // its size; its focal length; the orthographic depth, or 0
    if (pixel.x >= uint(grid.x) || pixel.y >= uint(grid.y)) return;
    float4 c = color.read(pixel), n = normal.read(pixel);
    float d = n.w > 0.0 ? depth.read(pixel).r : INFINITY;
    float nearest = d;
    int best = -1;
    for (uint s = 0; s < colors.get_num_samples(); s++) {
        if (normals.read(pixel, s).w == 0.0) continue;
        float there = depths.read(pixel, s).r;
        float pixelWorld = (grid.w > 0.0 ? grid.w : there) / grid.z;
        if (there < nearest && there < d - NEARER_STEP * pixelWorld) {
            nearest = there;
            best = int(s);
        }
    }
    if (best >= 0) {
        c = colors.read(pixel, uint(best));
        n = normals.read(pixel, uint(best));
        d = nearest;
    }
    outColor.write(c, pixel);
    outDepth.write(float4(n.w > 0.0 ? d : depth.read(pixel).r), pixel);
    outNormal.write(n, pixel);
}

// MARK: Cracks
//
// Per art pixel, before it is lit: closes hairline cracks. Splats overlap, so
// a surface modelled as faces that do not quite meet (rings of a ground whose
// corners fall at different places along the edge they share, say) is whole
// when it is drawn as splats. Drawn as triangles it has cracks narrower than
// a pixel, which show as a dotted line of whatever is behind. A pixel that
// shows nothing, or something behind the plane that two opposite neighbours
// both lie on, facing the same way, is such a crack; it takes the colour and
// normal of the nearer of the two, and the depth between them.
kernel void closeCracks(uint2 pixel [[thread_position_in_grid]],
                        texture2d<float, access::read> color [[texture(0)]],
                        texture2d<float, access::read> depth [[texture(1)]],
                        texture2d<float, access::read> normal [[texture(2)]],
                        texture2d<float, access::write> outColor [[texture(3)]],
                        texture2d<float, access::write> outDepth [[texture(4)]],
                        texture2d<float, access::write> outNormal [[texture(5)]],
                        constant float4 &grid [[buffer(0)]]) {      // its size; its focal length; the orthographic depth, or 0
    if (pixel.x >= uint(grid.x) || pixel.y >= uint(grid.y)) return;
    float4 c = color.read(pixel), n = normal.read(pixel);
    float d = depth.read(pixel).r;
    const int2 pairs[4] = { int2(1, 0), int2(0, 1), int2(1, 1), int2(1, -1) };
    float nearest = INFINITY;
    for (uint i = 0; i < 4; i++) {
        int2 a = int2(pixel) + pairs[i], b = int2(pixel) - pairs[i];
        if (any(a < 0) || any(b < 0) || any(a >= int2(grid.xy)) || any(b >= int2(grid.xy))) continue;
        float4 na = normal.read(uint2(a)), nb = normal.read(uint2(b));
        if (na.w == 0.0 || nb.w == 0.0 || dot(na.xyz, nb.xyz) < 0.98) continue;
        float da = depth.read(uint2(a)).r, db = depth.read(uint2(b)).r;
        // On one plane the pixel between the two would lie midway in depth.
        float between = 0.5 * (da + db);
        float pixelWorld = (grid.w > 0.0 ? grid.w : between) / grid.z;
        if (n.w > 0.0 && d < between + 0.5 * abs(da - db) + 1.5 * pixelWorld) continue;
        if (between < nearest) {
            nearest = between;
            uint2 from = uint2(da <= db ? a : b);
            c = color.read(from);
            n = normal.read(from);
            d = between;
        }
    }
    outColor.write(c, pixel);
    outDepth.write(float4(d), pixel);
    outNormal.write(n, pixel);
}

// MARK: The sun's shadow map
//
// The mesh seen from the sun, straight down the light: an orthographic view
// with nothing but a depth buffer. `modelView` takes the model to the map's
// space (x and y in texels, z the distance from the sunward side of the
// scene's bounding sphere), as the splats' own shadow pass has it.

struct ShadowVaryings {
    float4 position [[position]];
    float2 uv;
    float alpha;
};

vertex ShadowVaryings triangleShadowVertex(uint id [[vertex_id]],
                                           const device TriangleCorner *corners [[buffer(0)]],
                                           const device float4 *positions [[buffer(1)]],
                                           constant TriangleInstance &instance [[buffer(4)]],
                                           constant float2 &map [[buffer(3)]]) {     // its side in texels; the depth it spans
    TriangleCorner corner = corners[id];
    float3 at = (instance.modelView * float4(positions[corner.point].xyz, 1)).xyz;
    ShadowVaryings out;
    out.position = float4(at.x / map.x * 2.0 - 1.0, 1.0 - at.y / map.x * 2.0, at.z / map.y, 1.0);
    out.uv = corner.uv;
    out.alpha = unpack_unorm4x8_to_float(corner.color).a;
    return out;
}

// Only for faces with holes in them: a cut-out texture, or one whose alpha
// thins the face. The rest are drawn with no fragment function at all.
fragment void triangleShadowFragment(ShadowVaryings in [[stage_in]],
                                     constant TriangleMaterial &material [[buffer(5)]],
                                     texture2d<float> image [[texture(0)]],
                                     sampler imageSampler [[sampler(0)]]) {
    float alpha = material.blended != 0 ? in.alpha : 1.0;
    if (material.textured != 0) alpha *= image.sample(imageSampler, in.uv).a;
    if (alpha < material.cutoff) discard_fragment();
}

// The depth buffer into the buffer of distances the shading passes look
// shadows up in (see sunReaches in Deferred.metal): infinite where the sun
// sees nothing.
kernel void triangleShadowResolve(uint2 texel [[thread_position_in_grid]],
                                  depth2d<float, access::read> map [[texture(0)]],
                                  device uint *shadow [[buffer(0)]],
                                  constant float2 &frame [[buffer(1)]]) {       // the map's side; the depth it spans
    uint side = uint(frame.x);
    if (texel.x >= side || texel.y >= side) return;
    float depth = map.read(texel);
    shadow[texel.y * side + texel.x] = as_type<uint>(depth >= 1.0 ? INFINITY : depth * frame.y);
}

// MARK: Lamp shadow maps
//
// The mesh seen from each lamp, all round it: the six faces of a cube, each a
// square view 90 degrees wide, every lamp's six in one pass (an instance of
// the draw per face, each sent to its own layer of the target). A fragment
// keeps its distance from the lamp. The cubes are then read into the
// octahedral maps the shading passes use, which lampShadowBlur (Shaders.metal)
// blurs as it does those the splats are stamped into.

// A face's forward, right and up, in the world.
constant float3 lampForward[6] = { float3(1, 0, 0), float3(-1, 0, 0), float3(0, 1, 0), float3(0, -1, 0), float3(0, 0, 1), float3(0, 0, -1) };
constant float3 lampRight[6] = { float3(0, 0, -1), float3(0, 0, 1), float3(1, 0, 0), float3(1, 0, 0), float3(1, 0, 0), float3(-1, 0, 0) };
constant float3 lampUp[6] = { float3(0, 1, 0), float3(0, 1, 0), float3(0, 0, -1), float3(0, 0, 1), float3(0, 1, 0), float3(0, 1, 0) };

struct LampVaryings {
    float4 position [[position]];
    float3 off;            // from the lamp, in the world
    float2 uv;
    float alpha;
    uint layer [[render_target_array_index]];
};

vertex LampVaryings triangleLampVertex(uint id [[vertex_id]],
                                       uint layer [[instance_id]],
                                       const device TriangleCorner *corners [[buffer(0)]],
                                       const device float4 *positions [[buffer(1)]],
                                       constant TriangleInstance &instance [[buffer(4)]],
                                       const device float4 *lampPlaces [[buffer(3)]]) {    // world position; w: range
    TriangleCorner corner = corners[id];
    LampVaryings out;
    out.layer = layer;
    out.uv = corner.uv;
    out.alpha = unpack_unorm4x8_to_float(corner.color).a;
    // What glows is the light itself, a flame or a lantern's panes, and
    // would shut its own lamp in.
    if (corner.glow > 0.03) {
        out.position = float4(2, 2, 2, 1);
        out.off = float3(0);
        return out;
    }
    float4 place = lampPlaces[layer / 6];
    uint face = layer % 6;
    float3 off = (instance.modelView * float4(positions[corner.point].xyz, 1)).xyz - place.xyz;
    float depth = dot(off, lampForward[face]);
    float near = 1e-3 * place.w, far = 1.01 * place.w;
    out.position = float4(dot(off, lampRight[face]), dot(off, lampUp[face]), far * (depth - near) / (far - near), depth);
    out.off = off;
    return out;
}

fragment float4 triangleLampFragment(LampVaryings in [[stage_in]],
                                     constant TriangleMaterial &material [[buffer(5)]],
                                     texture2d<float> image [[texture(0)]],
                                     sampler imageSampler [[sampler(0)]]) {
    float alpha = material.blended != 0 ? in.alpha : 1.0;
    if (material.textured != 0) alpha *= image.sample(imageSampler, in.uv).a;
    if (alpha < material.cutoff) discard_fragment();
    return float4(length(in.off));
}

// Per texel of each lamp's octahedral map: the distance to the nearest
// surface in its direction, from the face of the cube that looks that way
// (the least of the four texels round the direction, so that something thin
// is not missed between them).
kernel void triangleLampResolve(uint id [[thread_position_in_grid]],
                                texture2d_array<float, access::read> faces [[texture(0)]],
                                device uint *maps [[buffer(0)]],
                                constant uint3 &frame [[buffer(1)]]) {      // lamps; the maps' side; the faces' side
    uint side = frame.y, area = side * side;
    if (id >= frame.x * area) return;
    uint lamp = id / area;
    float2 texel = float2(float((id % area) % side), float((id % area) / side));
    float3 d = octahedralDirection((texel + 0.5) / float(side));
    float3 a = abs(d);
    uint face = a.x >= a.y && a.x >= a.z ? (d.x > 0.0 ? 0u : 1u) : a.y >= a.z ? (d.y > 0.0 ? 2u : 3u) : (d.z > 0.0 ? 4u : 5u);
    float2 on = float2(dot(d, lampRight[face]), -dot(d, lampUp[face])) / dot(d, lampForward[face]);
    float2 at = (on * 0.5 + 0.5) * float(frame.z) - 0.5;
    int2 corner = int2(floor(at)), last = int2(frame.z) - 1;
    float nearest = INFINITY;
    for (int y = 0; y <= 1; y++) {
        for (int x = 0; x <= 1; x++) {
            int2 t = clamp(corner + int2(x, y), int2(0), last);
            nearest = min(nearest, faces.read(uint2(t), lamp * 6 + face).r);
        }
    }
    maps[id] = as_type<uint>(nearest);
}

// MARK: Bounce light
//
// The grid of probes the shading pass takes its fill light from (see
// gatherBounce in Shaders.metal, which fills them from splats): each gathers
// the light arriving from every direction as second-order spherical
// harmonics. Here what gives off light is the mesh's faces. One thread group
// per probe walks them: each is a patch giving off its colour (lit by the sun
// from its side), seen from the probe at the solid angle it subtends; a face
// that is large beside the grid's cells is taken as several patches, so that
// a floor of two triangles lights the probes over it as evenly as one of
// many. Nothing blocks the light, so it leaks through walls; it is soft fill
// light, not exact. A dispatch per instance: all but the first add to what
// the probes hold.

// The splats' pass counts each splat as a disc of area pi s1 s2 / 3, s1 and
// s2 its standard deviations. A splat laid on a face of area A with the
// usual coverage of 2 has s1 s2 = 4 sqrt(3) A / 18, so to that pass a face is
// worth this share of its true area. A face counts for the same here, so
// that `--bounce` is the same strength whichever pipeline draws the scene.
#define BOUNCE_AREA 0.403

// Must match `TriangleBounce` in Triangles.swift.
struct TriangleBounce {
    float4x4 toWorld;      // the instance's model to the world
    float4 origin;         // the corner of the probe grid in the world; w: a cell's size
    float4 sun;            // towards the sun, in the world
    uint side;             // probes along each edge of the grid
    uint triangles;        // faces in the mesh
    uint step;             // every how many of them is taken
    uint add;              // non-zero to add to what the probes hold
};

kernel void triangleBounce(uint probe [[threadgroup_position_in_grid]],
                           uint local [[thread_index_in_threadgroup]],
                           const device TriangleCorner *corners [[buffer(0)]],
                           const device float4 *positions [[buffer(1)]],
                           device float4 *probes [[buffer(2)]],
                           constant TriangleBounce &b [[buffer(3)]]) {
    uint side = b.side;
    float3 at = b.origin.xyz + (float3(probe % side, (probe / side) % side, probe / (side * side)) + 0.5) * b.origin.w;
    float3 sum[9];
    for (uint k = 0; k < 9; k++) sum[k] = float3(0);
    for (uint face = local * b.step; face < b.triangles; face += 256 * b.step) {
        float3 p0 = (b.toWorld * float4(positions[corners[3 * face].point].xyz, 1)).xyz;
        float3 e1 = (b.toWorld * float4(positions[corners[3 * face + 1].point].xyz, 1)).xyz - p0;
        float3 e2 = (b.toWorld * float4(positions[corners[3 * face + 2].point].xyz, 1)).xyz - p0;
        float3 normal = cross(e1, e2);
        float twice = length(normal);
        if (twice < 1e-12) continue;
        normal /= twice;
        float4 color = unpack_unorm4x8_to_float(corners[3 * face].bounce);
        float3 radiance = color.rgb * color.a * (0.35 + 0.65 * abs(dot(normal, b.sun.xyz)));
        // As many patches along each side as make them half a cell or less.
        float longest = max(length(e1), max(length(e2), length(e2 - e1)));
        uint n = clamp(uint(ceil(longest / (0.5 * b.origin.w))), 1u, 8u);
        float area = BOUNCE_AREA * 0.5 * twice / float(n * n);
        for (uint i = 0; i < n; i++) {
            for (uint j = 0; j < 2 * (n - i) - 1; j++) {
                // The small triangles of row i: upright ones, and between them inverted ones.
                float third = (j & 1u) ? 2.0 / 3.0 : 1.0 / 3.0;
                float u = (float(i) + third) / float(n), v = (float(j / 2) + third) / float(n);
                float3 off = p0 + u * e1 + v * e2 - at;
                float distance2 = max(dot(off, off), 1e-8);
                float3 d = off * rsqrt(distance2);
                float solid = min(area * abs(dot(normal, d)) / distance2, 0.5) * float(b.step);
                float y[9];
                shBasis(d, y);
                for (uint k = 0; k < 9; k++) sum[k] += radiance * y[k] * solid;
            }
        }
    }
    threadgroup float3 shared[256];
    for (uint k = 0; k < 9; k++) {
        shared[local] = sum[k];
        threadgroup_barrier(mem_flags::mem_threadgroup);
        for (uint stride = 128; stride > 0; stride >>= 1) {
            if (local < stride) shared[local] += shared[local + stride];
            threadgroup_barrier(mem_flags::mem_threadgroup);
        }
        if (local == 0) probes[probe * 9 + k] = float4(shared[0] + (b.add != 0 ? probes[probe * 9 + k].xyz : float3(0)), 0);
        threadgroup_barrier(mem_flags::mem_threadgroup);
    }
}

// MARK: Side by side
//
// Two pictures of the same view, each half the target's width, put next to
// one another with a line between them (`--compare`).
kernel void joinHalves(uint2 pixel [[thread_position_in_grid]],
                       texture2d<float, access::read> left [[texture(0)]],
                       texture2d<float, access::read> right [[texture(1)]],
                       texture2d<float, access::write> target [[texture(2)]]) {
    uint width = target.get_width(), across = left.get_width();
    if (pixel.x >= width || pixel.y >= target.get_height()) return;
    uint from = width - across;     // where the right half begins
    float4 color = pixel.x < across ? left.read(pixel) : right.read(uint2(pixel.x - from, pixel.y));
    // (Dark beside light, so that the line shows against either.)
    if (pixel.x + 1 >= across && pixel.x <= from) color = pixel.x < from ? float4(0.06, 0.06, 0.07, 1.0) : float4(0.55, 0.55, 0.56, 1.0);
    target.write(color, pixel);
}
