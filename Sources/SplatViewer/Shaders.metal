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
