# Outline and toon shaders in community recreations of the t3ssel8r 3D pixel art look

Research date: 2026-11-29. All code blocks marked "verbatim" were copied from the raw source files on that date (indentation normalised to spaces, nothing else changed). Anything marked "reconstruction" or listed under "Inferences" is my own reading or derivation, not a quote.

Source and licence table for the code quoted below:

| Source | What | Licence |
|---|---|---|
| [mrdoob/three.js `RenderPixelatedPass.js`](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js) | Kody King's pass as merged into three.js | MIT (repo licence) |
| [KodyJKing/hello-threejs `src/RenderPixelatedPass.ts`](https://github.com/KodyJKing/hello-threejs/blob/main/src/RenderPixelatedPass.ts) | Kody King's original demo | No licence file (GitHub reports `license: null`); README says "feel free to adapt and use this however you like!" |
| [leopeltola/Godot-3d-pixelart-demo `pixelart_stylizer.gdshader`](https://github.com/leopeltola/Godot-3d-pixelart-demo/blob/master/pixelart_stylizer.gdshader) | Godot 4 port of Kody King's shader | MIT; the godotshaders.com copies are CC0 per that site |
| [Robert-K/godot-3d-pixel-art `shaders/outline.gdshaderinc`](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/outline.gdshaderinc) | Port of David Holland's (denovodavid) outline shader | MIT (Robert-K's repo). Holland's own repo is on sourcehut and I could not read it (see Gaps) |
| [g012/synchre3d `shaders/post_outline.gdshader`, `shaders/include/toon.gdshaderinc`](https://github.com/g012/synchre3d) | Godot 4.7 prototype, adapted from the Robert-K port | No licence detected. Created 2026-10-19, 0 stars: an unreviewed personal prototype, useful for its code, not as an authority |
| [IvanNSBS/Unity-3DPixelRending](https://github.com/IvanNSBS/Unity-3DPixelRending) | Unity URP port of Kody King's shader plus stepped light attenuation | MIT |
| [DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo) | Dylearn's public Godot project | MIT for code |
| [CaptainProton42/FlexibleToonShaderGD](https://github.com/CaptainProton42/FlexibleToonShaderGD) | Toon shader that Holland, Robert-K and Dylearn all start from | MIT |
| [IronWarrior/UnityOutlineShader `Assets/Outline.shader`](https://github.com/IronWarrior/UnityOutlineShader/blob/master/Assets/Outline.shader) | Roystan's outline tutorial shader | Unlicense |

---

## Key question 1: Kody King's three.js "Pixel Art 3D" shader: depthEdgeIndicator, normalEdgeIndicator, neighbour pattern, the normal edge bias, defaults

### Takeaway
The shader samples the 4 edge-adjacent texels (plus/minus one texel in x and y) of a low-resolution depth and view-space-normal target, darkens a pixel by multiplying its colour by `1 - 0.4*dei` when its neighbours are *farther* than it (so the nearer surface carries the outline), and otherwise brightens it by `1 + 0.3*nei` on a normal crease. One-pixel creases come from two per-neighbour gates: a tie-break that only lets the pixel whose normal has the larger `dot(n, (1,1,1))` draw the line, and a depth gate that stops a pixel drawing a crease against a neighbour that is in front of it.

### Cited Findings

**Fragment shader, three.js version, verbatim and in full** — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js) (MIT):

```glsl
uniform sampler2D tDiffuse;
uniform sampler2D tDepth;
uniform sampler2D tNormal;
uniform vec4 resolution;
uniform float normalEdgeStrength;
uniform float depthEdgeStrength;
varying vec2 vUv;

float getDepth(int x, int y) {

    return texture2D( tDepth, vUv + vec2(x, y) * resolution.zw ).r;

}

vec3 getNormal(int x, int y) {

    return texture2D( tNormal, vUv + vec2(x, y) * resolution.zw ).rgb * 2.0 - 1.0;

}

float depthEdgeIndicator(float depth, vec3 normal) {

    float diff = 0.0;
    diff += clamp(getDepth(1, 0) - depth, 0.0, 1.0);
    diff += clamp(getDepth(-1, 0) - depth, 0.0, 1.0);
    diff += clamp(getDepth(0, 1) - depth, 0.0, 1.0);
    diff += clamp(getDepth(0, -1) - depth, 0.0, 1.0);
    return floor(smoothstep(0.01, 0.02, diff) * 2.) / 2.;

}

float neighborNormalEdgeIndicator(int x, int y, float depth, vec3 normal) {

    float depthDiff = getDepth(x, y) - depth;
    vec3 neighborNormal = getNormal(x, y);

    // Edge pixels should yield to faces who's normals are closer to the bias normal.
    vec3 normalEdgeBias = vec3(1., 1., 1.); // This should probably be a parameter.
    float normalDiff = dot(normal - neighborNormal, normalEdgeBias);
    float normalIndicator = clamp(smoothstep(-.01, .01, normalDiff), 0.0, 1.0);

    // Only the shallower pixel should detect the normal edge.
    float depthIndicator = clamp(sign(depthDiff * .25 + .0025), 0.0, 1.0);

    return (1.0 - dot(normal, neighborNormal)) * depthIndicator * normalIndicator;

}

float normalEdgeIndicator(float depth, vec3 normal) {

    float indicator = 0.0;

    indicator += neighborNormalEdgeIndicator(0, -1, depth, normal);
    indicator += neighborNormalEdgeIndicator(0, 1, depth, normal);
    indicator += neighborNormalEdgeIndicator(-1, 0, depth, normal);
    indicator += neighborNormalEdgeIndicator(1, 0, depth, normal);

    return step(0.1, indicator);

}

void main() {

    vec4 texel = texture2D( tDiffuse, vUv );

    float depth = 0.0;
    vec3 normal = vec3(0.0);

    if (depthEdgeStrength > 0.0 || normalEdgeStrength > 0.0) {

        depth = getDepth(0, 0);
        normal = getNormal(0, 0);

    }

    float dei = 0.0;
    if (depthEdgeStrength > 0.0)
        dei = depthEdgeIndicator(depth, normal);

    float nei = 0.0;
    if (normalEdgeStrength > 0.0)
        nei = normalEdgeIndicator(depth, normal);

    float Strength = dei > 0.0 ? (1.0 - depthEdgeStrength * dei) : (1.0 + normalEdgeStrength * nei);

    gl_FragColor = texel * Strength;

}
```

**Kody King's original demo, the parts that differ, verbatim** — [hello-threejs RenderPixelatedPass.ts](https://github.com/KodyJKing/hello-threejs/blob/main/src/RenderPixelatedPass.ts) (no licence file):

```glsl
float neighborNormalEdgeIndicator(int x, int y, float depth, vec3 normal) {
    float depthDiff = getDepth(x, y) - depth;
    
    // Edge pixels should yield to faces closer to the bias direction.
    vec3 normalEdgeBias = vec3(1., 1., 1.); // This should probably be a parameter.
    float normalDiff = dot(normal - getNormal(x, y), normalEdgeBias);
    float normalIndicator = clamp(smoothstep(-.01, .01, normalDiff), 0.0, 1.0);
    
    // Only the shallower pixel should detect the normal edge.
    float depthIndicator = clamp(sign(depthDiff * .25 + .0025), 0.0, 1.0);

    return distance(normal, getNormal(x, y)) * depthIndicator * normalIndicator;
}

float lum(vec4 color) {
    vec4 weights = vec4(.2126, .7152, .0722, .0);
    return dot(color, weights);
}

float smoothSign(float x, float radius) {
    return smoothstep(-radius, radius, x) * 2.0 - 1.0;
}

void main() {
    vec4 texel = texture2D( tDiffuse, vUv );

    float tLum = lum(texel);
    // float normalEdgeCoefficient = (smoothSign(tLum - .3, .1) + .7) * .25;
    // float depthEdgeCoefficient = (smoothSign(tLum - .3, .1) + .7) * .3;
    float normalEdgeCoefficient = .3;
    float depthEdgeCoefficient = .4;

    float dei = depthEdgeIndicator();
    float nei = normalEdgeIndicator();

    float coefficient = dei > 0.0 ? (1.0 - depthEdgeCoefficient * dei) : (1.0 + normalEdgeCoefficient * nei);

    gl_FragColor = texel * coefficient;
}
```

- Neighbour pattern: exactly four taps, `(1,0) (-1,0) (0,1) (0,-1)`, offset by one low-resolution texel (`resolution.zw` is `1/x, 1/y` of the low-res target). No diagonals. Both targets use `NearestFilter` for min and mag. — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js)
- The low-res target size is `(width / pixelSize) | 0` by `(height / pixelSize) | 0`; the example uses `pixelSize = 6`. — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js), [webgl_postprocessing_pixel.html](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- Inputs: the scene is rendered twice at low resolution, once normally into a half-float colour target with an attached `DepthTexture`, once with `scene.overrideMaterial = new MeshNormalMaterial()` into a second target. Normals are read back as `rgb * 2.0 - 1.0`. — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js)
- Defaults: `normalEdgeStrength = 0.3`, `depthEdgeStrength = 0.4` (class defaults, and the example's GUI values; GUI ranges are 0 to 2 and 0 to 1). The original demo hard-codes the same numbers as `normalEdgeCoefficient = .3` and `depthEdgeCoefficient = .4`. — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js), [webgl_postprocessing_pixel.html](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html), [hello-threejs RenderPixelatedPass.ts](https://github.com/KodyJKing/hello-threejs/blob/main/src/RenderPixelatedPass.ts)
- Application: one scalar multiplies the whole texel (`gl_FragColor = texel * Strength`). If the depth indicator is non-zero the factor is `1 - depthEdgeStrength * dei` (below 1, a darker line); otherwise `1 + normalEdgeStrength * nei` (above 1, a brighter line). Depth edges take priority; a pixel never gets both. — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js)
- The outline colour is therefore the surface's own lit colour scaled, not a fixed ink colour. Kody King's original has a commented-out experiment that made both coefficients depend on the texel's luminance via `smoothSign(tLum - .3, .1)`. — [hello-threejs RenderPixelatedPass.ts](https://github.com/KodyJKing/hello-threejs/blob/main/src/RenderPixelatedPass.ts)
- The crease magnitude differs between the two versions: the original uses `distance(normal, neighbourNormal)`; the three.js version uses `1.0 - dot(normal, neighborNormal)`. The Unity port by IvanNSBS keeps the three.js line commented out and uses `distance`. — [hello-threejs](https://github.com/KodyJKing/hello-threejs/blob/main/src/RenderPixelatedPass.ts), [three.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js), [IvanNSBS PixelOutlines.shader](https://github.com/IvanNSBS/Unity-3DPixelRending/blob/master/Assets/PixelRendering/PixelOutlines.shader)
- Demo scene: orthographic camera `OrthographicCamera( -aspect, aspect, 1, -1, 0.1, 10 )`, plain `MeshPhongMaterial` with shadow maps (no toon material at all), one ambient, one directional and one spot light. The original demo followed the pixelated pass with `UnrealBloomPass( screenResolution, .4, .1, .9 )` and then a second re-pixelation pass (`vec2 iuv = (floor(resolution.xy * vUv) + .5) * resolution.zw;`). — [hello-threejs index.ts](https://github.com/KodyJKing/hello-threejs/blob/main/src/index.ts), [hello-threejs PixelatePass.ts](https://github.com/KodyJKing/hello-threejs/blob/main/src/PixelatePass.ts)
- History: Kody King opened three.js PR #22322 "Added outlined-pixel pass example" on 2021-08-13; a reviewer suggested skipping depth and normal sampling when either strength is zero, which is why the three.js version has the `> 0.0` guards. A maintainer closed it "in favor of #24873" on 2022-10-30, and Kody King later thanked him "for getting it ready to merge". — [three.js PR #22322](https://github.com/mrdoob/three.js/pull/22322)
- A WebGPU/TSL version, `PixelationPassNode`, has the same maths and constants (`smoothstep( 0.01, 0.02, diff )`, bias `vec3( 1, 1, 1 )`, `.mul( .25 ).add( .0025 )`, `step( 0.1, indicator )`, defaults 6 / 0.3 / 0.4) but gets colour and `normalView` from one MRT render instead of two renders, normalises the sampled normal, and skips the normal test where `normal.length()` is 0. — [three.js PixelationPassNode.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/tsl/display/PixelationPassNode.js)
- The Unity port notes the dependence of the depth thresholds on the camera range: "Camera's FAR and NEAR properties directlly correlates to depth outlines since they define the range of the camera values. Smaller Camera FAR value results in more depth outlines". — [IvanNSBS PixelOutlines.shader](https://github.com/IvanNSBS/Unity-3DPixelRending/blob/master/Assets/PixelRendering/PixelOutlines.shader)

### Inferences
These are my derivations from the quoted code, not statements from the sources.

- **Depth edge, which side.** Each term is `clamp(neighbour - centre, 0, 1)`, so only neighbours that are *farther* than the centre contribute. The pixel on the far side of a silhouette accumulates nothing. The outline therefore sits on the nearer surface, one pixel wide, inside the object's silhouette.
- **Depth edge, thresholds.** `floor(smoothstep(0.01, 0.02, diff) * 2.) / 2.` quantises to three values: 0 for `diff < 0.015`, 0.5 for `0.015 <= diff < 0.02`, 1 for `diff >= 0.02` (smoothstep crosses 0.5 at its midpoint). With the default strength that gives colour factors 1.0, 0.8 and 0.6.
- **Depth units.** The value compared is the raw depth-buffer value. With an orthographic camera the depth buffer is linear in view distance, so with near 0.1 and far 10 (range 9.9) the summed-difference thresholds 0.015 and 0.02 are about 0.149 and 0.198 world units. The constants are tied to that camera range and to orthographic projection; with a perspective projection the raw depth is non-linear and the same constants would behave very differently with distance. A port should compare linear view-space depth and choose thresholds in world units.
- **No grazing-angle handling.** There is no scaling of the depth threshold by view angle. A flat surface seen at a grazing angle has a large depth step per pixel, and since the four differences are summed, a pixel on a steep plane (one neighbour farther by s, the opposite one nearer and clamped to 0) trips the outline once the per-pixel depth step exceeds about 0.015. The demo avoids this by using a fixed 30-degree camera pitch and a small scene.
- **Normal edge, the bias gate (one side only).** `normalDiff = dot(normal - neighbourNormal, (1,1,1))` is positive when the centre normal's component sum `nx+ny+nz` is larger than the neighbour's. `smoothstep(-.01, .01, normalDiff)` turns that into a near-binary gate. Across any crease the two pixels see opposite signs, so exactly one of them, the one whose normal points more towards the bias direction, passes. Because the normals are view-space (`MeshNormalMaterial`), `(1,1,1)` means screen-right, screen-up and towards the camera: the face that faces up-right-forward gets the highlight line and the other face yields. This is the mechanism that prevents two-pixel-wide creases. The smoothstep width of 0.01 leaves a small band where both sides get a partial value when the two normals have nearly equal component sums.
- **Normal edge, the depth gate.** `clamp(sign(depthDiff * .25 + .0025), 0, 1)` is 1 when `depthDiff > -0.01` and 0 otherwise, where `depthDiff = neighbour - centre`. So a pixel refuses to count a neighbour that is nearer than it by more than 0.01 depth units (about 0.1 world units in the demo). That stops a background surface drawing a highlight where a foreground object with a different normal overlaps it; the comment "Only the shallower pixel should detect the normal edge" says the same. Together with the depth-edge priority in `main`, an occlusion boundary gets a dark line on the near pixel and nothing on the far pixel.
- **Normal edge, sensitivity.** The four gated magnitudes are summed and thresholded with `step(0.1, indicator)`. For a single neighbour, `1 - cos(theta) >= 0.1` means a crease of about 25.8 degrees or more (three.js version); `distance = 2 sin(theta/2) >= 0.1` means about 5.7 degrees or more (original and IvanNSBS). The original is far more sensitive and will light gently curved low-poly facets; the three.js version only lights fairly sharp creases. Contributions from several neighbours add, so corners trip at smaller angles.
- **Convexity is not tested.** Nothing in the shader distinguishes convex from concave creases. A concave crease (wall meeting floor) is highlighted too, on whichever side wins the bias gate, provided the depth gate passes. The Holland-derived shaders in question 2 add an explicit convexity test.
- **Colour range.** Multiplying by 1.3 can exceed 1.0; three.js renders into a half-float target and tonemaps/clamps later in `OutputPass`. A fixed-point low-res target would clamp bright highlights.

### Gaps
- I did not find a written explanation by Kody King of why the constants `0.01`, `0.02`, `.25`, `.0025` and `0.1` were chosen; the PR description is two lines and the README says only that it "was built for a quick demo". The interpretations above are mine.
- I did not fetch PR #24873 (the merge that brought the pass into three.js in October 2022), so I cannot say who changed `distance` to `1.0 - dot` or why.

---

## Key question 2: How the Godot and Unity recreations differ (Dylearn, David Holland, ProPixelizer and others): grazing-angle depth thresholds, outline colour, which pixel carries the line

### Takeaway
There are two families. The Kody King family (Leo Peltola's Godot shader, which is what Dylearn ships, and IvanNSBS's Unity port) keeps his maths and only changes depth units and colour mixing. The David Holland family (Robert-K's port, synchre3d) reconstructs view-space depth, scales the depth threshold by view angle using Roystan's formula, tests convexity explicitly, and applies the lines to albedo before lighting or as a tinted multiply. All of them put the silhouette line on the nearer surface except one commercial pack that advertises the far side. I found no recreation that uses a plane-distance test.

### Cited Findings

**Attribution correction on "Dylearn's shader".**
- A search of godotshaders.com for "dylearn" returns "nothing matched your search terms". The "3D Pixel art outline & highlight Shader" entries on that site are by leopeltola (Leo Peltola), with derivatives by ARez, rllyy97 and BuldiDev. — [godotshaders.com search](https://godotshaders.com/?s=dylearn), [godotshaders 3D pixelart tag](https://godotshaders.com/shader-tag/3d-pixelart/)
- Dylearn's only public repository contains `Shaders/Outline.gdshader`, whose header reads "MIT License. Made by Leo Peltola / Inspired by https://threejs.org/examples/webgl_postprocessing_pixel.html". I diffed it against Leo Peltola's `pixelart_stylizer.gdshader`: identical apart from whitespace. So the "Dylearn outline shader" is Leo Peltola's port of Kody King's shader, unmodified. — [Dylearn Outline.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/main/Shaders/Outline.gdshader), [leopeltola pixelart_stylizer.gdshader](https://github.com/leopeltola/Godot-3d-pixelart-demo/blob/master/pixelart_stylizer.gdshader)

**Leo Peltola's Godot 4 shader (the one Dylearn uses), fragment stage, verbatim** — [pixelart_stylizer.gdshader](https://github.com/leopeltola/Godot-3d-pixelart-demo/blob/master/pixelart_stylizer.gdshader) (MIT):

```glsl
uniform bool shadows_enabled = true;
uniform bool highlights_enabled = true;
uniform float shadow_strength : hint_range(0.0, 1.0, 0.01) = 0.4;
uniform float highlight_strength : hint_range(0.0, 1.0, 0.01) = 0.1;
uniform vec3 highlight_color : source_color = vec3(1.);
uniform vec3 shadow_color : source_color = vec3(0.0);

float getDepth(vec2 screen_uv, sampler2D depth_texture, mat4 inv_projection_matrix){
//  Credit: https://godotshaders.com/shader/depth-modulated-pixel-outline-in-screen-space/
    float raw_depth = texture(depth_texture, screen_uv)[0];
    vec3 normalized_device_coordinates = vec3(screen_uv * 2.0 - 1.0, raw_depth);
    vec4 view_space = inv_projection_matrix * vec4(normalized_device_coordinates, 1.0);
    view_space.xyz /= view_space.w;
    return -view_space.z;
}

float normalIndicator(vec3 normalEdgeBias, vec3 baseNormal, vec3 newNormal, float depth_diff){
    // Credit: https://threejs.org/examples/webgl_postprocessing_pixel.html
    float normalDiff = dot(baseNormal - newNormal, normalEdgeBias);
    float normalIndicator = clamp(smoothstep(-.01, .01, normalDiff), 0.0, 1.0);
    float depthIndicator = clamp(sign(depth_diff * .25 + .0025), 0.0, 1.0);
    return (1.0 - dot(baseNormal, newNormal)) * depthIndicator * normalIndicator;
}

void fragment() {
    vec2 e = vec2(1./VIEWPORT_SIZE.xy);

//  Shadows
    float depth_diff = 0.0;
    float neg_depth_diff = .5;
    if (shadows_enabled) {
        float depth = getDepth(SCREEN_UV, DEPTH_TEXTURE, INV_PROJECTION_MATRIX);
        float du = getDepth(SCREEN_UV+vec2(0., -1.)*e, DEPTH_TEXTURE, INV_PROJECTION_MATRIX);
        float dr = getDepth(SCREEN_UV+vec2(1., 0.)*e, DEPTH_TEXTURE, INV_PROJECTION_MATRIX);
        float dd = getDepth(SCREEN_UV+vec2(0., 1.)*e, DEPTH_TEXTURE, INV_PROJECTION_MATRIX);
        float dl = getDepth(SCREEN_UV+vec2(-1., 0.)*e, DEPTH_TEXTURE, INV_PROJECTION_MATRIX);
        depth_diff += clamp(du - depth, 0., 1.);
        depth_diff += clamp(dd - depth, 0., 1.);
        depth_diff += clamp(dr - depth, 0., 1.);
        depth_diff += clamp(dl - depth, 0., 1.);
        neg_depth_diff += depth - du;
        neg_depth_diff += depth - dd;
        neg_depth_diff += depth - dr;
        neg_depth_diff += depth - dl;
        neg_depth_diff = clamp(neg_depth_diff, 0., 1.);
        neg_depth_diff = clamp(smoothstep(0.5, 0.5, neg_depth_diff)*10., 0., 1.);
        depth_diff = smoothstep(0.2, 0.3, depth_diff);
//      ALBEDO = vec3(neg_depth_diff);
    }

//  Highlights
    float normal_diff = 0.;
    if (highlights_enabled) {
        vec3 normal = texture(NORMAL_TEXTURE, SCREEN_UV).rgb * 2.0 - 1.0;
        vec3 nu = texture(NORMAL_TEXTURE, SCREEN_UV+vec2(0., -1.)*e).rgb * 2.0 - 1.0;
        vec3 nr = texture(NORMAL_TEXTURE, SCREEN_UV+vec2(1., 0.)*e).rgb * 2.0 - 1.0;
        vec3 nd = texture(NORMAL_TEXTURE, SCREEN_UV+vec2(0., 1.)*e).rgb * 2.0 - 1.0;
        vec3 nl = texture(NORMAL_TEXTURE, SCREEN_UV+vec2(-1., 0.)*e).rgb * 2.0 - 1.0;
        vec3 normal_edge_bias = (vec3(1., 1., 1.));
        normal_diff += normalIndicator(normal_edge_bias, normal, nu, depth_diff);
        normal_diff += normalIndicator(normal_edge_bias, normal, nr, depth_diff);
        normal_diff += normalIndicator(normal_edge_bias, normal, nd, depth_diff);
        normal_diff += normalIndicator(normal_edge_bias, normal, nl, depth_diff);
        normal_diff = smoothstep(0.2, 0.8, normal_diff);
        normal_diff = clamp(normal_diff-neg_depth_diff, 0., 1.);
//      ALBEDO = vec3(normal_diff);
    }

    vec3 original_color = texture(SCREEN_TEXTURE, SCREEN_UV).rgb;
    vec3 final_highlight_color = mix(original_color, highlight_color, highlight_strength);
    vec3 final_shadow_color = mix(original_color, shadow_color, shadow_strength);
    vec3 final = original_color;
    if (highlights_enabled) {
        final = mix(final, final_highlight_color, normal_diff);
    }
    if (shadows_enabled) {
        final = mix(final, final_shadow_color, depth_diff);
    }
    ALBEDO = final;

    float alpha_mask = depth_diff * float(shadows_enabled) + normal_diff * float(highlights_enabled);
    ALPHA = clamp((alpha_mask) * 5., 0., 1.);
}
```

- Differences from Kody King, as stated in the code: depth is view-space distance (`-view_space.z`) rebuilt through the inverse projection, the depth edge is `smoothstep(0.2, 0.3, depth_diff)` with no quantising `floor`, colour is `mix(original, shadow_color, shadow_strength)` and `mix(original, highlight_color, highlight_strength)` with defaults black at 0.4 and white at 0.1, and both colours are user parameters. — [pixelart_stylizer.gdshader](https://github.com/leopeltola/Godot-3d-pixelart-demo/blob/master/pixelart_stylizer.gdshader)
- The README says the shader "only work[s] as intended when using a low game resolution", is meant for the Forward+ renderer, and "can be used as both a post-processing and object shader". — [leopeltola README](https://github.com/leopeltola/Godot-3d-pixelart-demo/blob/master/README.md)
- A 2026 derivative makes the depth test relative: "The original depth comparison is absolute ... At far distances, even flat unbroken surfaces accumulate large absolute depth differences per pixel, causing the shader to detect false edges and shade the entire distant geometry as if it were in shadow. The fix is a one-liner: divide each depth difference by the current pixel's depth before comparing." Code: `float inv_depth = 1.0 / max(depth, 0.001); depth_diff += clamp((du - depth) * inv_depth, 0., 1.);` with the same `smoothstep(0.2, 0.3, ...)`, so an edge needs a neighbour "proportionally deeper (e.g. 20–30% further away)". This targets perspective cameras. — [godotshaders: fix for long distance, BuldiDev, 2026-05-01](https://godotshaders.com/shader/3d-pixel-art-outline-highlight-shader-fix-for-long-distance/) (CC0)

**David Holland (denovodavid), prose description** — [davidhol.land, "3D Pixel Art Rendering", 2024-09-24](https://www.davidhol.land/articles/3d-pixel-art-rendering/):
- "I wrote a standard edge detection shader, using the screen depth and normals textures. To make the outlines a single pixel thick, I used a kernel consisting of just the up, down, left, and right texels. The depth texture is mainly used to generate the object outlines, while the normals texture helps with highlighting edges. Convex edges are isolated by taking the cross product of neighbouring texels, and grading it against a number of arbitrary heuristics."
- "I'm not sure it's quite possible to create a perfect outline shader that works for all models and all camera angles at this low resolution. Low poly models with clearly defined outer edges suit best, but shader parameters still need to be tweaked to fit each scene."
- "Lighting is also integrated with the outlines and edges, so I have a bit more control over when lines are lighter or darker."
- His two stated references for outlines are t3ssel8r's "Creating a Pixel Art Scene in Realtime 3D" and Roystan's outline shader. The article itself contains no shader code.

**Holland's shader as ported by Robert-K, outline include, verbatim** (the `NOTE(david)` comment is in the source) — [Robert-K outline.gdshaderinc](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/outline.gdshaderinc) (MIT):

```glsl
group_uniforms outline;
uniform float outline_intensity : hint_range(0.0, 1.0, 0.01) = 0.1;
uniform vec3  outline_color : source_color = vec3(0.1, 0.1, 0.2);
uniform float depth_threshold : hint_range(0.0, 1.0, 0.01) = 0.25;
uniform float depth_normal_threshold : hint_range(0.0, 1.0, 0.01) = 0.75;
uniform float depth_normal_threshold_scale = 2.0;

uniform float edge_intensity : hint_range(0.0, 1.0, 0.01) = 0.6;
uniform vec3  edge_color : source_color = vec3(0.7, 0.6, 0.6);
uniform float convex_threshold = 0.1;

// a little function/macro to encapsulate getting the view position
vec3 _view_from_screen(vec2 _uv, float _depth, mat4 _inv_proj) {
    vec4 _upos = _inv_proj * vec4(_uv * 2.0 - 1.0, _depth, 1.0);
    return _upos.xyz / _upos.w;
}
#define view_from_screen(uv, depth_tex) _view_from_screen((uv), textureLod((depth_tex), (uv), 0.0).r, _inv_proj)

void _outline_frag(vec2 _screen_uv, inout vec3 _albedo, mat4 _inv_proj, vec2 _viewport_size) {
    // fragment position in view space
    vec3 vpos = view_from_screen(_screen_uv, depth_texture);
    // fragment normal in view space
    vec3 normal = texture(normal_roughness_texture, _screen_uv).xyz * 2.0 - 1.0;
    
    // directly connected neighbouring texel uv, view positions, and normals
    vec2 texel_size = 1.0 / _viewport_size;
    vec2 uv_t = _screen_uv + vec2(0.0, -texel_size.y);
    vec2 uv_b = _screen_uv + vec2(0.0,  texel_size.y);
    vec2 uv_l = _screen_uv + vec2(-texel_size.x, 0.0);
    vec2 uv_r = _screen_uv + vec2( texel_size.x, 0.0);
    vec3 vpos_t = view_from_screen(uv_t, depth_texture);
    vec3 vpos_b = view_from_screen(uv_b, depth_texture);
    vec3 vpos_l = view_from_screen(uv_l, depth_texture);
    vec3 vpos_r = view_from_screen(uv_r, depth_texture);
    vec3 normal_t = texture(normal_roughness_texture, uv_t).xyz * 2.0 - 1.0;
    vec3 normal_b = texture(normal_roughness_texture, uv_b).xyz * 2.0 - 1.0;
    vec3 normal_l = texture(normal_roughness_texture, uv_l).xyz * 2.0 - 1.0;
    vec3 normal_r = texture(normal_roughness_texture, uv_r).xyz * 2.0 - 1.0;
    
    // thresholding the view direction
    // NOTE(david): in orthogonal projections, normal.z is equivalent to dot(normal, -view_forward)
    float normal_diff = 1.0 - normal.z;
    float normal_threshold01 = clamp((normal_diff - depth_normal_threshold) / (1.0 - depth_normal_threshold), 0.0, 1.0);
    float normal_threshold = normal_threshold01 * depth_normal_threshold_scale + 1.0;
    
    // final depth threshold
    float depth_thresh = depth_threshold * normal_threshold;

    // crosses to get convexity/concavity (mostly)
    vec3 edge_t = cross(normal, normal_t);
    vec3 edge_b = cross(normal, normal_b);
    vec3 edge_l = cross(normal, normal_l);
    vec3 edge_r = cross(normal, normal_r);
    
    // ===== edge ===== //
    // top edge
    if (
        // ensure we're below the depth threshold
        abs(vpos.z - vpos_b.z) < depth_thresh &&
        // is the normal more oblique; less aligned with the camera (takes priority when even)
        normal.z <= normal_b.z &&
        // convex edge on the bottom
        edge_b.r > convex_threshold
    ) {
        _albedo = mix(_albedo, edge_color, edge_intensity);
    }
    // bottom edge
    if (
        abs(vpos.z - vpos_t.z) < depth_thresh &&
        normal.z < normal_t.z &&
        -edge_t.r > convex_threshold
    ) {
        _albedo = mix(_albedo, edge_color, edge_intensity);
    }
    // right edge
    if (
        abs(vpos.z - vpos_l.z) < depth_thresh &&
        normal.z <= normal_l.z &&
        -edge_l.g > convex_threshold
    ) {
        _albedo = mix(_albedo, edge_color, edge_intensity);
    }
    // left edge
    if (
        abs(vpos.z - vpos_r.z) < depth_thresh &&
        normal.z < normal_r.z &&
        edge_r.g  > convex_threshold
    ) {
        _albedo = mix(_albedo, edge_color, edge_intensity);
    }
    
     // ===== outline ===== //
    if (
        vpos.z - vpos_b.z > depth_thresh ||
        vpos.z - vpos_t.z > depth_thresh ||
        vpos.z - vpos_r.z > depth_thresh ||
        vpos.z - vpos_l.z > depth_thresh
    ) {
        _albedo = mix(_albedo, outline_color, outline_intensity);
    }
}
#define outline_frag _outline_frag(SCREEN_UV, ALBEDO, INV_PROJECTION_MATRIX, VIEWPORT_SIZE)
```

- This is called from each object's own `fragment()` and edits `ALBEDO` (`outline_frag; // Included from outline.gdshaderinc`), so the lines are lit and stepped by the toon `light()` function afterwards rather than composited over the lit image. — [Robert-K pixel_surface.gdshader](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/pixel_surface.gdshader)
- Defaults: `depth_threshold = 0.25`, `depth_normal_threshold = 0.75`, `depth_normal_threshold_scale = 2.0`, `convex_threshold = 0.1`, outline colour `(0.1, 0.1, 0.2)` mixed at 0.1, edge colour `(0.7, 0.6, 0.6)` mixed at 0.6. — [Robert-K outline.gdshaderinc](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/outline.gdshaderinc)

**Roystan's grazing-angle formula, which the Holland shader reuses, verbatim** — [IronWarrior/UnityOutlineShader Outline.shader](https://github.com/IronWarrior/UnityOutlineShader/blob/master/Assets/Outline.shader) (Unlicense):

```hlsl
// Transform the view normal from the 0...1 range to the -1...1 range.
float3 viewNormal = normal0 * 2 - 1;
float NdotV = 1 - dot(viewNormal, -i.viewSpaceDir);

// Return a value in the 0...1 range depending on where NdotV lies 
// between _DepthNormalThreshold and 1.
float normalThreshold01 = saturate((NdotV - _DepthNormalThreshold) / (1 - _DepthNormalThreshold));
// Scale the threshold, and add 1 so that it is in the range of 1..._NormalThresholdScale + 1.
float normalThreshold = normalThreshold01 * _DepthNormalThresholdScale + 1;

// Modulate the threshold by the existing depth value;
// pixels further from the screen will require smaller differences
// to draw an edge.
float depthThreshold = _DepthThreshold * depth0 * normalThreshold;

float depthFiniteDifference0 = depth1 - depth0;
float depthFiniteDifference1 = depth3 - depth2;
// edgeDepth is calculated using the Roberts cross operator.
// The same operation is applied to the normal below.
// https://en.wikipedia.org/wiki/Roberts_cross
float edgeDepth = sqrt(pow(depthFiniteDifference0, 2) + pow(depthFiniteDifference1, 2)) * 100;
edgeDepth = edgeDepth > depthThreshold ? 1 : 0;
```

- Roystan's tutorial defaults are `depthThreshold = 0.2` (the article later says to use 1.5 once the threshold is multiplied by depth), `normalThreshold = 0.4`, `depthNormalThreshold = 0.5`, `depthNormalThresholdScale = 7`, `scale = 1`. It uses a Roberts cross (diagonal X pattern), not the plus pattern, and draws edges with no side selection. The artefacts it names are a foreground cube's top filling white after a plain depth threshold, missing silhouettes between distant cubes, surface artefacts "at sharp angles to the camera" after depth scaling, and staircase steps that depth alone misses. — [roystan.net outline shader](https://roystan.net/articles/outline-shader/)

**synchre3d, post-process variant of the Holland approach with material IDs, core loop verbatim** — [g012/synchre3d post_outline.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/post_outline.gdshader) (no licence stated; personal prototype):

```glsl
uniform float depth_threshold = 0.18;
uniform float depth_slope_scale = 3.0;
uniform float foliage_threshold = 0.9;
uniform vec3 outline_mul : source_color = vec3(0.42, 0.36, 0.52);
uniform vec3 character_outline_mul : source_color = vec3(0.26, 0.21, 0.34);

uniform float convex_threshold = 0.5;
// Sun direction (towards the light) in view space, set by PixelCamera. Only creases whose
// surface faces the sun get a highlight, like a lit rim.
uniform vec3 light_dir_view = vec3(0.0, 0.7, 0.7);
uniform float edge_light_min = 0.25;
uniform float edge_strength = 0.38;
uniform vec3 edge_color : source_color = vec3(1.0, 0.96, 0.82);
...
        vec4 nr = texelFetch(normal_rough_tex, px, 0);
        vec3 n = normalize(nr.xyz * 2.0 - 1.0);
        float id = material_id(nr);
        float d = view_depth(px, size, INV_PROJECTION_MATRIX);

        // Grazing surfaces naturally change depth fast between pixels: raise the threshold there.
        float slope = clamp(1.0 - n.z, 0.0, 1.0);
        float thresh = depth_threshold * (1.0 + slope * depth_slope_scale);

        const ivec2 offsets[4] = ivec2[4](ivec2(0, -1), ivec2(0, 1), ivec2(-1, 0), ivec2(1, 0));
        bool outline = false;
        bool edge = false;
        for (int i = 0; i < 4; i++) {
            ivec2 q = clamp(px + offsets[i], ivec2(0), ivec2(size) - 1);
            float dq = view_depth(q, size, INV_PROJECTION_MATRIX);
            vec4 nrq = texelFetch(normal_rough_tex, q, 0);
            float idq = material_id(nrq);
            float diff = dq - d;

            if (id != ID_GRASS) {
                float t = (id == ID_FOLIAGE && idq == ID_FOLIAGE) ? foliage_threshold : thresh;
                if (diff > t) {
                    outline = true;
                }
            }

            if ((id == ID_SOLID || id == ID_CHARACTER) && abs(diff) < thresh && idq == id) {
                vec3 nq = normalize(nrq.xyz * 2.0 - 1.0);
                vec2 dir = vec2(float(offsets[i].x), -float(offsets[i].y));
                float convex = dot(nq.xy - n.xy, dir);
                bool oblique_side = n.z < nq.z - 0.02 || (abs(n.z - nq.z) <= 0.02 && (offsets[i].y > 0 || offsets[i].x > 0));
                if (convex > convex_threshold && oblique_side && dot(n, light_dir_view) > edge_light_min) {
                    edge = true;
                }
            }
        }

        if (outline) {
            color *= (id == ID_CHARACTER) ? character_outline_mul : outline_mul;
        } else if (edge) {
            color = mix(color, edge_color, edge_strength);
        }
        ALBEDO = color;
```

- Its header comment states the design: "a pixel that is in FRONT of one of its 4 neighbours by more than a slope-aware depth threshold is darkened (one pixel thick, always on the foreground side, so silhouettes never double up)" and "convex creases (normal discontinuity at similar depth) are lightened on the more oblique side". — [synchre3d post_outline.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/post_outline.gdshader)
- Its README adds: "Characters get a darker outline than the scenery" and "convex creases at similar depth are lightened on the sun-facing side. This is what gives hole rims and the island lip a readable lit edge." — [synchre3d README](https://github.com/g012/synchre3d/blob/main/README.md)

**Unity recreations.**
- IvanNSBS/Unity-3DPixelRending ("Extending URP on Unity to achieve a procedural pixel art from 3d objects. Heavily inspired by t3ssel8r work.") is a line-for-line HLSL port of the three.js shader. Changes: it flips reversed-Z (`return 1 - tex2D( _DepthTexture, ...).r;` under `UNITY_REVERSED_Z`), uses `distance(normal, neighborNormal)` for the crease magnitude, and its property defaults are swapped relative to three.js (`_depthEdgeStrength = 0.3`, `_normalEdgeStrength = 0.4`). — [IvanNSBS PixelOutlines.shader](https://github.com/IvanNSBS/Unity-3DPixelRending/blob/master/Assets/PixelRendering/PixelOutlines.shader) (MIT)
- ProPixelizer (Elliot Bentine, commercial Unity asset, closed source) uses object IDs rather than depth for silhouettes: "outlines are drawn around the silhouette of objects where the material has the same `ID`", with a depth test so that "outlines are only drawn for foreground objects". Creases come from normals: "These methods work by analysing the normals rendered to the screen to identify ridges and folds in the mesh." — [ProPixelizer docs: Edges and Outlines](https://propixelizer.github.io/docs/usage/outlines/)
- ProPixelizer render feature options: "Use Depth Testing for ID Outlines: outlines will only be drawn for edge pixels that are in front of their neighbors"; a "Depth Test Threshold"; "Use Normals For Edge Detection"; a "Normal Edge Detection Threshold" that changes "the sensitivity of the edge detection kernel"; and "Use Depth Testing for Edge Outlines" for cases such as staircases. No default values or kernel are documented. — [ProPixelizer docs: Render Feature](https://propixelizer.github.io/docs/technical/render-feature/)
- ProPixelizer line colour is per material: an `OutlineColor` "where the alpha value controls the silhouette outline strength"; an "Edge Highlight Color" where "Color values less than 0.5 will darken edges, color values above 0.5 will lighten edges" and "The alpha value can be used to control the edge highlight strength"; and a third mode, bevel edges, which "create 1 pixel wide edges where the normals are the average of the faces surrounding the edge. The result is a line which is light reactive, responding to illumination as if the edge were bevelled." "For edges on the rear side of an object, ProPixelizer will also fold the edge normals away from the camera". — [ProPixelizer docs: Edges and Outlines](https://propixelizer.github.io/docs/usage/outlines/)
- ProPixelizer says its "edge detection kernels are optimised to give you correct staircases" (2x1 pixel steps at the 30/45-degree camera). — [ProPixelizer docs: Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts/)

**A recreation that puts the line on the far side.**
- Francisco Cidade's commercial Godot pack "Pixel 3D" describes its outline pass as "one pixel silhouette on the far side of a depth jump, a light line on convex creases and a faint dark one on inner corners. Width, colors, highlight and crease angle are settings." The code is paid and I have not seen it. — [fcidade.itch.io Pixel 3D](https://fcidade.itch.io/pixel-3d-godot-shader)

### Inferences
My readings of the quoted code.

- **Which pixel carries the silhouette line.** Kody King, Leo Peltola, IvanNSBS (positive `neighbour - centre` only), Holland/Robert-K (`vpos.z - vpos_n.z > depth_thresh`; Godot view space looks down -Z, so a larger z is nearer), synchre3d (`dq - d > t`) and ProPixelizer (documented: "in front of their neighbors") all draw on the nearer surface. That keeps the line inside the object's own silhouette, so the object's colour, ID and lighting are all available for the line and the object does not grow by a pixel. Pixel 3D is the one counter-example I found; drawing on the far side makes objects read one pixel larger and takes the line's base colour from the background.
- **Outline colour.** None of the open-source recreations uses a fixed opaque black. Options seen: multiply by a scalar below 1 (Kody King, 0.6 at full strength); mix towards a parameter colour by a strength (Leo Peltola: black at 0.4; Holland/Robert-K: dark blue `(0.1,0.1,0.2)` at 0.1, applied to albedo before lighting); multiply by a tint (synchre3d: `(0.42, 0.36, 0.52)`, which darkens and pushes towards violet, with a darker `(0.26, 0.21, 0.34)` for characters); per-material colour with alpha as strength (ProPixelizer). In every case the line colour is derived from the surface colour beneath it. Highlights are either a scalar above 1 (Kody King, 1.3) or a mix towards a warm near-white (Holland `(0.7,0.6,0.6)` at 0.6 on albedo; synchre3d `(1.0, 0.96, 0.82)` at 0.38).
- **Grazing-angle handling.** Three mechanisms appear: (a) none, relying on a fixed camera pitch (Kody King, Leo Peltola); (b) Roystan's view-angle scale, where the depth threshold is multiplied by `1 + saturate((1 - N.V - a) / (1 - a)) * s`. Holland's defaults `a = 0.75, s = 2` leave the threshold at 0.25 world units until the normal is more than about 75.5 degrees from the view direction (`n.z < 0.25`), then ramp it to 0.75. synchre3d simplifies this to `0.18 * (1 + (1 - n.z) * 3)`, a linear ramp from 0.18 facing the camera to 0.72 edge-on. (c) relative depth, dividing by the centre depth (BuldiDev), which addresses perspective distance rather than surface slope. In an orthographic view `N.V` is just the view-space normal's z, as Holland's note says, so (b) costs nothing extra.
- **Plane-distance test (reconstruction, not from any source above).** None of the recreations I read uses it, but the usual alternative to (b) is to compare each neighbour's view-space position against the centre pixel's tangent plane: `float planeDist = abs(dot(N, Pneighbour - Pcentre));` and threshold that. Coplanar neighbours give 0 at any view angle, so no angle-dependent scale is needed. I am stating this as a known technique from general knowledge; I did not find it in a t3ssel8r recreation.
- **Convexity test in the Holland shader.** For the neighbour below, `cross(normal, normal_b).x > convex_threshold`; for the neighbour above the sign is negated; for left and right the y component is used with the corresponding signs. The x component of the cross product is the signed sine of the rotation between the two normals about the screen-horizontal axis, so its sign says whether the normals fan apart (convex) or together (concave) as you step vertically; likewise the y component for horizontal steps. With `convex_threshold = 0.1` that is a crease of roughly 6 degrees or more about that axis. synchre3d replaces the cross product with `dot(nq.xy - n.xy, dir) > 0.5`, i.e. the neighbour's normal leans further in the direction of the step than the centre's does, which is the same convexity idea with a much higher threshold.
- **One-sided crease rule in the Holland shader.** Instead of Kody King's `(1,1,1)` bias, the pixel must be the more oblique of the pair (`normal.z <= neighbour.z`, "less aligned with the camera"). Ties are broken by using `<=` for the bottom and left neighbours and `<` for the top and right, so when two normals have equal z exactly one of the two pixels wins. synchre3d does the same with an explicit 0.02 tolerance and a direction rule. The effect is that the highlight sits on the receding face next to the ridge rather than on the face-on face.
- **Crease only between connected pixels.** Holland and synchre3d require `abs(depth difference) < depth_thresh` for a highlight (same surface), and synchre3d also requires the same material ID. Kody King's rule is one-sided (neighbour must not be nearer by more than 0.01).
- **Light-gated highlight.** synchre3d only highlights creases where `dot(n, light_dir_view) > 0.25`, so ridges in shadow-facing directions stay unlit. Holland says lighting is "integrated with the outlines and edges"; in the Robert-K port that is achieved by writing the highlight into albedo before the toon light function, so an unlit ridge darkens with its face.
- **Leo Peltola's shader has an inert depth gate.** `normalIndicator` is passed `depth_diff`, which at that point is the already-aggregated, smoothstepped edge value in 0..1, not a per-neighbour difference. `sign(depth_diff * .25 + .0025)` is therefore always 1. The job of Kody King's per-neighbour gate is done instead by `neg_depth_diff`, which becomes 1 when the centre is on balance farther than its neighbours and is subtracted from the highlight. The practical result is similar (no highlight on the far side of an occlusion) but it is a per-pixel rather than per-neighbour test. The shader also declares the depth texture with `filter_linear_mipmap`, where the other implementations use nearest.

### Gaps
- David Holland's own repository (git.sr.ht/~denovodavid/3d-pixel-art-in-godot) is behind an anti-bot challenge and I could not read it, so I cannot confirm that Robert-K's port matches his current code or what licence his original carries. The `NOTE(david)` comment in the port and a search-result snippet of a sourcehut commit touching `outline_and_edge.gdshader` are the only links I verified. Holland's article says a video about pixel-perfect outlines "is still coming".
- ProPixelizer's kernel, buffer layout and default thresholds are not documented and its source is not public, so I can only report what its documentation states.
- I did not find Dylearn's YouTube video descriptions; whether his videos show a modified outline shader beyond what is in his repository is unknown.
- I did not open the godotshaders variants by ARez (in-editor/perspective) and rllyy97 (perspective camera), or Dasfaust/PixelEngine (the repository tree shows only a README).

---

## Key question 3: Toon lighting: band quantisation, shadows, specular and rim, stability, hue-shifted ramps

### Takeaway
The recreations that publish code quantise a single scalar "diffuse amount" with a ceil-to-N-steps formula (3 cuts by default), fold the shadow in by adding `ATTENUATION - 1` to N.L before stepping so shadow edges band the same way as the terminator, and treat specular as a hard `step(0.5)` on Blinn-Phong. Hue-shifted ramps appear only in synchre3d, which picks one of four pre-baked palette colours per band, generated in OKLCh with shadows pulled towards 275 degrees and highlights towards 95 degrees. Kody King's demo itself uses no toon lighting.

### Cited Findings
- Kody King's demo and the three.js example light the scene with ordinary `MeshPhongMaterial`, shadow maps, an ambient light, a directional light and a spot light. There is no band quantisation in the shader or materials. The only quantised lighting in the current three.js example is the crystal's emissive pulse: "Quantize the pulsing glow to a few discrete brightness levels to match the pixelated aesthetic", with `brightnessLevels = 6`. — [hello-threejs index.ts](https://github.com/KodyJKing/hello-threejs/blob/main/src/index.ts), [webgl_postprocessing_pixel.html](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- Holland: "It's toon lighting! There's nothing particularly special about the lighting setup. Though, I handle the directional light differently from other lights, smoothing out the attenuation to avoid some of the shadow flickering of a slow moving sun. Adding noise to the normals can be done as well, to help with shadow popping on flat surfaces." He points to CaptainProton42's "Flexible Toon Shader for the Godot Engine" as the starting point. — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Holland on cloud shadows: "implemented as a noise texture set up as a global shader uniform and incorporated into the lighting model", via a `get_cloud_attenuation(some_world_pos)` function. — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)

**Flexible toon shader (CaptainProton42 lineage) as carried in Robert-K's repo, `light()` verbatim** — [Robert-K flexible_toon.gdshader](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/flexible_toon.gdshader) (MIT; original at [CaptainProton42/FlexibleToonShaderGD](https://github.com/CaptainProton42/FlexibleToonShaderGD), MIT):

```glsl
uniform int cuts : hint_range(1, 8) = 3;
uniform float wrap : hint_range(-2.0f, 2.0f) = 0.0f;
uniform float steepness : hint_range(1.0f, 8.0f) = 1.0f;
uniform float specular_strength : hint_range(0.0f, 1.0f) = 1.0f;
uniform float specular_shininess : hint_range(0.0f, 32.0f) = 16.0f;
uniform float rim_width : hint_range(0.0f, 16.0f) = 8.0f;
uniform float border_width = 0.01f;

float split_specular(float specular) {
    return step(0.5f, specular);
}

void light() {
    // Attenuation.
    float attenuation = 1.0f;
    if (use_attenuation) {
        attenuation = ATTENUATION;
    }
    
    // Diffuse lighting.
    float NdotL = dot(NORMAL, LIGHT);
    float diffuse_amount = NdotL + (attenuation - 1.0) + wrap;
    //float diffuse_amount = NdotL * attenuation + wrap;
    diffuse_amount *= steepness;
    float cuts_inv = 1.0f / float(cuts);
    float diffuse_stepped = clamp(diffuse_amount + mod(1.0f - diffuse_amount, cuts_inv), 0.0f, 1.0f);

    // Calculate borders.
    float border = 0.0f;
    if (use_borders) {
        float corr_border_width = length(cross(NORMAL, LIGHT)) * border_width * steepness;
        border = step(diffuse_stepped - corr_border_width, diffuse_amount)
                 - step(1.0 - corr_border_width, diffuse_amount);
    }
    
    // Apply diffuse result to different styles.
    vec3 diffuse = ALBEDO.rgb * LIGHT_COLOR / PI;
    if (use_ramp) {
        diffuse *= texture(ramp, vec2(diffuse_stepped * (1.0f - border), 0.0f)).rgb;
    } else {
        diffuse *= diffuse_stepped * (1.0f - border);
    }
    
    if (clamp_diffuse_to_max) {
        // Clamp diffuse to max for multiple light sources.
        DIFFUSE_LIGHT = max(DIFFUSE_LIGHT, diffuse);
    } else {
        DIFFUSE_LIGHT += diffuse;
    }
    
    // Specular lighting.
    if (use_specular) {
        vec3 H = normalize(LIGHT + VIEW);
        float NdotH = dot(NORMAL, H);
        float specular_amount = max(pow(NdotH, specular_shininess*specular_shininess), 0.0f)
                                * texture(specular_map, UV).r
                                * attenuation;
        specular_amount = split_specular(specular_amount);
        SPECULAR_LIGHT += specular_strength * specular_amount * LIGHT_COLOR;
    }
    
    // Simple rim lighting.
    if (use_rim) {
        float NdotV = dot(NORMAL, VIEW);
        float rim_light = pow(1.0 - NdotV, rim_width);
        SPECULAR_LIGHT += rim_light * rim_color.rgb * rim_color.a * LIGHT_COLOR / PI; //Changed DIFFUSE_LIGHT to SPECULAR_LIGHT while migrating for similar result
    }
}
```

- Robert-K's pixel surface shader uses a cut-down version: `float diffuse_amount = NdotL + (ATTENUATION - 1.0);`, minus a cloud shadow term (`diffuse_amount -= cloud_shadow;`), then the same stepping with a global `cel_cuts` uniform defaulting to 3. No specular or rim. — [Robert-K pixel_surface.gdshader](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/pixel_surface.gdshader), [cel_shading.gdshaderinc](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/cel_shading.gdshaderinc)

**Dylearn's toon shader, `light()` verbatim** (header: "Made by Dylearn / Adapted from atzuk4451 https://godotshaders.com/shader/flexible-toon-shader-godot-4/") — [Dylearn ToonShader.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/main/Shaders/ToonShader.gdshader) (MIT):

```glsl
void light() {
    // Diffuse lighting.
    float NdotL = dot(NORMAL, LIGHT);
    float diffuse_amount = NdotL + (ATTENUATION - 1.0) + wrap;
    diffuse_amount *= steepness;

    // CLOUDS
    if (LIGHT_IS_DIRECTIONAL) {
        float light_value = get_cloud_noise(vertex_world);
        diffuse_amount = min(diffuse_amount, light_value);
    }

    // Toon Shading
    float cuts_inv = 1.0f / float(cuts);
    float cut = cuts_inv; // single cut width
    float original_index = ceil(diffuse_amount * float(cuts));   // ceil(diffuse * cuts)
    float original_stepped = clamp(original_index * cut, 0.0, 1.0);
    float diffuse_stepped = clamp(diffuse_amount + mod(1.0f - diffuse_amount, cuts_inv), 0.0f, 1.0f);

    diffuse_stepped = original_stepped;
    vec3 diffuse = ALBEDO.rgb * LIGHT_COLOR / PI;
    diffuse *= diffuse_stepped;
    DIFFUSE_LIGHT = max(DIFFUSE_LIGHT, diffuse);
}
```

- Dylearn's defaults are `cuts = 3`, `wrap = 0.0`, `steepness = 1.0`; cloud shadow enters as `min(diffuse_amount, light_value)` before stepping, and multiple lights combine with `max`, not a sum. His README lists "Hybrid toon shading", "World-space cloud simulation" and "Stepped frame rate". — [Dylearn ToonShader.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/main/Shaders/ToonShader.gdshader), [Dylearn README](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/main/README.md)

**synchre3d banded palette lighting, verbatim** — [g012/synchre3d toon.gdshaderinc](https://github.com/g012/synchre3d/blob/main/shaders/include/toon.gdshaderinc) (no licence stated):

```glsl
// Light amount in [0,1] -> discrete band. `dither` widens the band edges into a 4x4 pattern.
int toon_band(float light_amount, vec2 frag, float dither, bool allow_highlight) {
    float v = light_amount + (bayer4(frag) - 0.5) * dither;
    if (allow_highlight && v > 0.93) {
        return 3;
    }
    if (v > 0.5) {
        return 2;
    }
    return v > 0.14 ? 1 : 0;
}

// Directional-light term: N.L wrapped slightly so terminators sit a bit past 90 degrees,
// multiplied by the (hard) shadow attenuation.
float toon_light_amount(vec3 normal, vec3 light, float attenuation) {
    float ndl = dot(normal, light);
    float wrapped = clamp((ndl + 0.15) / 1.15, 0.0, 1.0);
    return wrapped * step(0.5, attenuation);
}

// Large soft cloud shadows drifting with the wind; returns a light multiplier in [0, 1].
// Their soft edges turn into ordered-dither bands through toon_band().
float cloud_light(vec3 world_pos) {
    vec2 q = world_pos.xz * 0.19 - wind_direction * wind_time * 0.06;
    float n = fbm2(q);
    return 1.0 - smoothstep(0.08, 0.3, n) * cloud_shadow_strength;
}

vec3 toon_shade(int index, vec3 normal, vec3 light, float attenuation, vec2 frag, float dither, bool allow_highlight, vec3 world_pos, float pit) {
    float amount = toon_light_amount(normal, light, attenuation) * cloud_light(world_pos);
    int band = toon_band(amount, frag, dither, allow_highlight);
    return apply_pit_darkness(palette_color(index, band), world_pos.y, pit, frag);
}
```

- In synchre3d, surfaces "never output arbitrary colors. They carry a *palette index*, and the light pass picks a band". There are "32 colors, each with shadow, half, lit and highlight bands. The bands are hue-shifted in OKLCh: shadows drift cool and violet, highlights drift warm." Materials use `render_mode ambient_light_disabled, specular_disabled;`, write `ALBEDO = vec3(1.0)` and let `DIFFUSE_LIGHT` be the final colour; the highlight band is opt-in per material (`allow_highlight = false` by default) and the default dither amplitude is 0.08. — [synchre3d README](https://github.com/g012/synchre3d/blob/main/README.md), [toon_palette.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/toon_palette.gdshader)

**synchre3d hue-shifted ramp generator, verbatim excerpt** — [g012/synchre3d tools/gen_palette.py](https://github.com/g012/synchre3d/blob/main/tools/gen_palette.py):

```python
SHADOW_HUE = 275.0   # cool violet-blue
HIGHLIGHT_HUE = 95.0  # warm yellow

def shift_hue(h, target, amount):
    d = (target - h + 540.0) % 360.0 - 180.0
    return h + d * amount

def ramp_color(rgb, light_mul, hue_target, hue_amount, chroma_mul):
    L, a, b = to_oklab(rgb)
    C = math.hypot(a, b)
    H = math.degrees(math.atan2(b, a)) % 360.0
    if C > 0.02:
        H = shift_hue(H, hue_target, hue_amount)
    else:  # near-greys still get a faint tint so shadows never read as dead grey
        C = 0.025
        H = hue_target
    L *= light_mul
    C *= chroma_mul
    return from_oklch(L, C, H)

def build_ramp(rgb):
    return [
        ramp_color(rgb, 0.70, SHADOW_HUE, 0.16, 0.62),
        ramp_color(rgb, 0.85, SHADOW_HUE, 0.07, 0.85),
        rgb,
        ramp_color(rgb, 1.10, HIGHLIGHT_HUE, 0.12, 0.92),
    ]
```

- The generator's docstring: "Shading ramps are hue-shifted in OKLCh (shadows drift toward cool blue/violet, highlights toward warm yellow), the way pixel artists build ramps by hand." Out-of-gamut results are fixed by reducing chroma (`C *= 0.92` up to 40 times) rather than clipping RGB. — [gen_palette.py](https://github.com/g012/synchre3d/blob/main/tools/gen_palette.py)

**Unity recreation (IvanNSBS).**
- Main light: `main_light.shadowAttenuation = clamp(main_light.shadowAttenuation, 0.3, 1);` and `cos = clamp(cos, 0.2, 1);`, then `col * cos * lightColor`. The main-light diffuse is clamped but not stepped. — [IvanNSBS UnlitToonShader.shader](https://github.com/IvanNSBS/Unity-3DPixelRending/blob/master/Assets/PixelRendering/UnlitToonShader.shader)
- Point and spot lights are what get stepped: distance falloff `att = (light_range - dst) / light_range; att = smoothstep(0, 1, att);` is remapped to `[0.1, 1]`, then to `[1, n+1]` with `int n = 5`, `floor`ed, and remapped back, with `float min_att = 0.1`. That yields concentric rings of constant brightness. The additional-light term ignores N.L (`float3 color = _Color * radiance; //* diffuse;`). — [IvanNSBS ToonLighting.hlsl](https://github.com/IvanNSBS/Unity-3DPixelRending/blob/master/Assets/PixelRendering/ToonLighting.hlsl)

**Stability under camera motion.**
- Holland: "Snap the camera to a view-aligned, texel-sized grid. This removes pixel creep, but movement is no longer smooth. Take the render output and shift it back in screen space by the snap error, regaining smooth movement." — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- synchre3d: the camera's "position is snapped to whole texels in its own view plane, so static geometry rasterizes identically every frame. The snapped-away remainder (`texel_error`) shifts the upscaled image by sub-pixels"; "Characters' visual roots are snapped to the same grid with `snap_point()`, so they don't shimmer while moving. The viewport has a hidden 1-pixel border to absorb that offset." — [synchre3d README](https://github.com/g012/synchre3d/blob/main/README.md)
- The current three.js example adds pixel-aligned panning, pixel-aligned objects ("Snap the moving objects to the screen-space pixel grid so they don't shimmer when pixelated"), and rotation, camera-rotation and zoom snapping (defaults 15 degrees, 9 degrees, 0.1). — [webgl_postprocessing_pixel.html](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)

### Inferences
- **What the stepping formula does.** `clamp(d + mod(1 - d, 1/cuts), 0, 1)` rounds `d` *up* to the next multiple of `1/cuts` (Dylearn's rewrite `ceil(d * cuts) / cuts` is the same function written plainly). With 3 cuts the output levels are 0, 1/3, 2/3 and 1: anything with `d <= 0` is black before ambient, `0 < d <= 1/3` gives 1/3, and so on. `steepness` multiplies `d` before stepping, which squeezes the bands towards the terminator; `wrap` shifts the terminator past 90 degrees.
- **How shadows are folded in.** `d = NdotL + (ATTENUATION - 1) + wrap`: a fully shadowed fragment (`ATTENUATION = 0`) has 1 subtracted, which pushes any N.L at or below 1 to the bottom band; a partially shadowed fragment in a soft shadow penumbra loses a fraction and drops through the same bands as the terminator does. So filtered shadow-map edges come out as stepped contours instead of gradients, and shadow never creates a colour that is not already a diffuse band. The commented-out alternative `NdotL * attenuation` would make penumbra bands thinner on surfaces facing away from the light. synchre3d takes the opposite approach: `step(0.5, attenuation)` makes the shadow binary before banding, and only the cloud term is allowed to be soft.
- **Specular and rim.** In the flexible toon shader specular is Blinn-Phong with exponent `shininess^2` (256 by default) thresholded at 0.5 to a hard-edged blob, and rim is the unquantised `pow(1 - NdotV, 8)`. Neither is enabled in the t3ssel8r-style scenes I read: Robert-K's `pixel_surface`, Dylearn's `ToonShader` and synchre3d (`specular_disabled`) all drop specular and rim entirely. The convex edge highlight from the outline pass does the job a rim light would otherwise do, and synchre3d's optional fourth "highlight" band (light amount above 0.93) stands in for specular.
- **Multiple lights.** Two of the shaders combine lights with `max` rather than a sum (`clamp_diffuse_to_max`, and Dylearn's unconditional `DIFFUSE_LIGHT = max(DIFFUSE_LIGHT, diffuse)`), which keeps the result on the same set of band levels instead of creating sums of bands.
- **Band stability.** Banding is evaluated per low-res pixel from N.L, so for static geometry under a static light it is stable as long as the same surface point lands on the same pixel each frame, which is exactly what texel-snapping the camera provides. The remaining instabilities the authors mention are light-driven, not camera-driven: Holland smooths the directional light's attenuation "to avoid some of the shadow flickering of a slow moving sun" and adds noise to normals to hide "shadow popping on flat surfaces" (a large flat face otherwise changes band all at once as the sun moves).
- **Hue shift magnitudes in synchre3d.** Shadow band: lightness x0.70, hue moved 16% of the way to 275 degrees, chroma x0.62. Half band: lightness x0.85, 7% towards 275, chroma x0.85. Highlight: lightness x1.10, 12% towards 95 degrees, chroma x0.92. Greys (chroma under 0.02) are given chroma 0.025 at the target hue. These are one author's choices in a prototype, not a community standard.

### Gaps
- Holland's actual lighting code (smoothed directional attenuation, normal noise) is not in the article and I could not read his repository, so I have no formula or constants for either.
- I found no public recreation that uses a hand-painted ramp texture for the t3ssel8r look specifically; the flexible toon shader offers a `ramp` sampler option but the t3ssel8r-style scenes above do not enable it.
- ProPixelizer's lighting model is not described in the documentation pages I read.
- I did not read CaptainProton42's original file directly; the quoted `light()` is from Robert-K's copy, which carries a Godot 4 migration comment.

---

## Key question 4: Colour: palette quantisation, ordered dithering, dither anchoring

### Takeaway
Most open-source recreations leave colour unquantised: Kody King, Leo Peltola/Dylearn, Robert-K and IvanNSBS output full-range lit colour and get the pixel-art read from low resolution, banded light and outlines alone. Palette restriction appears in ProPixelizer (per-material LUT that bakes palette and a 4x4 dither pattern together), synchre3d (palette index plus four-band ramp, 4x4 Bayer on band edges) and the commercial Pixel 3D pack (up to 64 colours). Dither is anchored either to the low-res pixel grid with a texel-snapped camera, or to the world.

### Cited Findings
- Kody King's shader and the three.js pass output `texel * Strength` with no palette step and no dither; the colour target is half-float. — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js)
- Leo Peltola's shader (and so Dylearn's) outputs a mix of the screen colour with the shadow and highlight colours; no palette or dither. Robert-K's surface shader multiplies albedo by stepped light; no palette or dither. — [pixelart_stylizer.gdshader](https://github.com/leopeltola/Godot-3d-pixelart-demo/blob/master/pixelart_stylizer.gdshader), [Robert-K pixel_surface.gdshader](https://github.com/Robert-K/godot-3d-pixel-art/blob/main/shaders/pixel_surface.gdshader)
- ProPixelizer: "ProPixelizer gives you a set of tools to create reduced color palettes and dither patterns. Both are combined into a texture Look-Up Table (LUT) which is sampled when rendering the object to color grade with minimal overhead." "ProPixelizer supports 4x4 dither patterns ... Each 'value' in the grid ranges from 0 to 16, and shows the 'threshold' at which this pixel in the 4x4 pattern will be enabled." Palette matching can be done "in RGB-space, HSV-space, or just using the 'value' of the HSV space". — [ProPixelizer docs: Dither patterns and color palettes](https://propixelizer.github.io/docs/usage/palette-tools/)
- Elliot Bentine in September 2021 described upcoming "edge detection and outlines that respect dither and color palette settings if you want them to. All controlled through ShaderGraph and per object." (from a search snippet of the post; I did not open it) — [x.com/drbentine](https://x.com/drbentine/status/1443149562378694659)
- synchre3d 4x4 Bayer, verbatim, indexed by the low-res fragment coordinate:

```glsl
// 4x4 ordered dither threshold in [0, 1).
float bayer4(vec2 frag) {
    ivec2 p = ivec2(mod(floor(frag), 4.0));
    int i = p.x + p.y * 4;
    const float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
                                  3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
    return (m[i] + 0.5) / 16.0;
}
```
  It is applied as `light_amount + (bayer4(frag) - 0.5) * dither` before band selection, where `frag` is `FRAGCOORD.xy` captured in the surface's fragment stage; the README calls it "an optional, screen-stable 4×4 Bayer dither" on band edges. The same matrix dithers the sky gradient: `t = floor(t * sky_steps + bayer4(FRAGCOORD.xy)) / sky_steps;` with `sky_steps = 7.0`, and stepped fades: `floor(d * 4.0 + bayer4(frag) * 0.999) / 4.0`. — [synchre3d toon.gdshaderinc](https://github.com/g012/synchre3d/blob/main/shaders/include/toon.gdshaderinc), [post_outline.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/post_outline.gdshader), [README](https://github.com/g012/synchre3d/blob/main/README.md)
- synchre3d's outline pass runs after palette lookup and multiplies or mixes the palette colour, so outlined and highlighted pixels leave the 32x4 palette. — [synchre3d post_outline.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/post_outline.gdshader)
- Pixel 3D (commercial, description only): "flat light steps with a Bayer dither glued to the world, so the pattern stays on the surface when the camera moves. Optional color patches from noise (patchy ground, worn stone) and a palette of up to 64 colors with its own dither." Its water has "ripples that stay on the world grid". — [fcidade.itch.io Pixel 3D](https://fcidade.itch.io/pixel-3d-godot-shader)
- ProPixelizer on dither and scaling: "A Moiré pattern can occur when dithered objects are drawn one on texture, which is then scaled and displayed on the screen at non-integer zoom ... Movement of the objects or camera can cause these patterns to shimmer in a very distracting manner." Fixes: make pixels large, or "Make sure your pixels are an integer number of screen pixels. This approach completely eradicates the Moiré pattern". — [ProPixelizer docs: Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts/)
- Holland uses film grain at night ("most importantly a film grain shader") but does not describe palette quantisation or ordered dithering. — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)

### Inferences
- **Anchoring trade-off.** A dither indexed by the low-res fragment coordinate (synchre3d) is fixed to the pixel grid. With a texel-snapped camera the world moves under it in whole-pixel steps, so the pattern on a surface changes phase as the camera pans (a fixed "screen door") but never crawls at sub-pixel rates. A world-anchored dither (Pixel 3D's description) keeps the pattern stuck to the surface, at the cost of needing the dither cell to map to whole pixels, which again requires an orthographic camera snapped to the texel grid and a world-space pixel size. Neither approach works with a free perspective camera without swimming; all the sources that discuss stability assume the snapped orthographic camera.
- **Where dither is applied.** In synchre3d the dither perturbs the *light amount* before picking a band, so it only appears in a thin zone around each band threshold (amplitude 0.08 total, i.e. plus or minus 0.04), never across flat areas. ProPixelizer bakes the dither into the colour LUT, so it acts on the colour match instead.
- **Outline versus palette.** If strict palette adherence matters, the outline has to be applied before palette lookup, or choose its colour from the palette (for example, step one band darker in the ramp). ProPixelizer's 2021 note about outlines that "respect dither and color palette settings" indicates it took that route; synchre3d does not.

### Gaps
- I found no published code for a world-anchored Bayer dither in a t3ssel8r recreation; Pixel 3D's is paid and I only have its product description.
- ProPixelizer's documentation does not say how its dither pattern is positioned (screen, object or world), and the "Shimmer" section of its artefacts page was empty of text when I fetched it.
- No source I read states how t3ssel8r himself handles palette or dither; that was outside this assignment and I did not research his own posts.

---

## Key question 5: Artefacts implementers report, and the fixes they give

### Takeaway
The reported problems cluster into four groups: depth thresholds that fail at grazing angles or with distance (fixed by view-angle scaling or relative depth), double or misplaced lines (fixed by one-sided rules), foliage and transparent surfaces polluting the depth and normal buffers (fixed by material or object ID buffers, or by excluding them from the prepass), and temporal instability of the whole low-res image, most visible in outlines (fixed by snapping camera and objects to the texel grid). Several authors say outright that the outline shader needs per-scene tuning.

### Cited Findings

**Thresholds, grazing angles and distance.**
- Roystan lists the classic depth-threshold failures: a foreground surface filling solid, missing silhouettes between distant objects, and artefacts on "surfaces at sharp angles to the camera", and gives the view-angle threshold scale quoted in question 2 as the fix; normals are added because depth alone misses staircase steps. — [roystan.net outline shader](https://roystan.net/articles/outline-shader/)
- synchre3d states the reason for its slope term in a comment: "Grazing surfaces naturally change depth fast between pixels: raise the threshold there." — [synchre3d post_outline.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/post_outline.gdshader)
- BuldiDev on Leo Peltola's shader with a perspective camera: absolute depth differences cause "false edges" that "shade the entire distant geometry as if it were in shadow"; fix is to divide by the centre depth. — [godotshaders: fix for long distance](https://godotshaders.com/shader/3d-pixel-art-outline-highlight-shader-fix-for-long-distance/)
- IvanNSBS: depth outlines depend on the camera's near and far planes because raw depth is compared ("Smaller Camera FAR value results in more depth outlines"). — [IvanNSBS PixelOutlines.shader](https://github.com/IvanNSBS/Unity-3DPixelRending/blob/master/Assets/PixelRendering/PixelOutlines.shader)
- Holland: "I'm not sure it's quite possible to create a perfect outline shader that works for all models and all camera angles at this low resolution. Low poly models with clearly defined outer edges suit best, but shader parameters still need to be tweaked to fit each scene. Were I to model more objects, I would be testing them in the scene regularly to see what the shader makes." — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)

**Double lines.**
- Kody King's fixes are in the code comments: "Edge pixels should yield to faces who's normals are closer to the bias normal" and "Only the shallower pixel should detect the normal edge." He flags the bias as unfinished: "This should probably be a parameter." — [three.js RenderPixelatedPass.js](https://github.com/mrdoob/three.js/blob/dev/examples/jsm/postprocessing/RenderPixelatedPass.js)
- synchre3d: outlines are "one pixel thick, always on the foreground side, so silhouettes never double up". — [synchre3d post_outline.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/post_outline.gdshader)
- ProPixelizer: with depth testing on, "outlines will only be drawn for edge pixels that are in front of their neighbors". — [ProPixelizer docs: Render Feature](https://propixelizer.github.io/docs/technical/render-feature/)

**Missing lines between touching or same-depth objects, and ID buffers.**
- ProPixelizer makes object ID the primary silhouette signal, so two objects at the same depth still separate, and lets related meshes share an ID so no line is drawn between them (from the user guide, via search summary: distinct IDs for things that should outline against each other, a shared root ID for a character and its equipment; IDs are limited to 256 values by the 8-bit metadata buffer). — [ProPixelizer user guide](https://sites.google.com/view/propixelizer/user-guide), [ProPixelizer docs: Edges and Outlines](https://propixelizer.github.io/docs/usage/outlines/)
- synchre3d writes a material class ID into the roughness channel of the normal buffer and uses it in the outline pass: "*Material IDs* are written to `ROUGHNESS` (solid, character, foliage, grass), so grass never gets outlined and foliage only outlines against non-foliage. In Godot 4.7, roughness is stored unpacked in the normal-roughness buffer's alpha channel." Encoding: `MAT_SOLID = 1.0`, `MAT_CHARACTER = 0.75`, `MAT_FOLIAGE = 0.5`, `MAT_GRASS = 0.25`, decoded with `round(nr.a * 4.0)`. Edge highlights additionally require `idq == id`. — [synchre3d README](https://github.com/g012/synchre3d/blob/main/README.md), [toon.gdshaderinc](https://github.com/g012/synchre3d/blob/main/shaders/include/toon.gdshaderinc)
- A Hacker News thread on "How to draw an outline in a video game" has a commenter suggesting a flat single-colour pass of the model with edge detection run on that buffer, and links the Mars First Logistics developer's r/Unity3D post on improved edge detection (from a search summary; I did not open the thread). — [news.ycombinator.com item 42593614](https://news.ycombinator.com/item?id=42593614)

**Foliage, grass, alpha-tested and transparent surfaces.**
- Holland, on depth-based effects and grass: a depth fade "harshly outline[d] individual tufts of grass, as they also appear in the depth buffer. Without a fully custom render pipeline, I couldn't find a good way to remove the grass from the depth texture without it ending up in the transparent pass or drawing in the wrong order." His workaround for the god rays was to "box blur the depth texture to soften out small changes in depth", needing "a blur radius of ~7 pixels". — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Holland, on pass ordering: "all objects with the outline shader ended up in the transparent pass, so the outlines didn't appear in the shader screen texture. This meant that any screen reading or post-processing effects, such as the water's refraction, didn't have outlines on objects." In Godot 4 "any shader that samples these textures is forced into the transparent pipeline"; he patched the engine: "I removed some shader language checks for depth/normal texture access, and then had to shift a couple of back-buffer copies around to ensure the textures were up to date with the current frame." — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- synchre3d handles foliage with thresholds rather than exclusion: grass is skipped entirely (`if (id != ID_GRASS)`), and foliage against foliage uses a much larger depth threshold (`foliage_threshold = 0.9` versus `depth_threshold = 0.18`), so leaf cards outline against the background but not against each other. — [synchre3d post_outline.gdshader](https://github.com/g012/synchre3d/blob/main/shaders/post_outline.gdshader)
- Holland and synchre3d both light grass and leaf billboards from their base or from a proxy normal rather than per fragment, so cards carry no internal shading edges: Holland's grass is "evenly lit to blend in with the terrain" by writing the base position for lighting (Godot's `LIGHT_VERTEX`); synchre3d: "each card is lit with the blob normal". — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/), [synchre3d README](https://github.com/g012/synchre3d/blob/main/README.md)
- Leo Peltola's README warns the shader "may cause bugs with transparency" and recommends "using it on specific objects for finer control"; the linked issue #4, "Shader bug on transparent objects", is still open. — [leopeltola README](https://github.com/leopeltola/Godot-3d-pixelart-demo/blob/master/README.md), [issue #4](https://github.com/leopeltola/Godot-3d-pixelart-demo/issues/4)
- Other open issues on that repo: the stroke colour ("blue is always used"), no pixel-size control, UI being pixelated with the scene (#5), the full-screen quad tinting the background (#2, closed), and failure on Godot's Mobile renderer (#3). — [leopeltola issues](https://github.com/leopeltola/Godot-3d-pixelart-demo/issues)

**Temporal artefacts (creep, shimmer, jaggies).**
- ProPixelizer: "Creep is the most well-known 3D pixel art artefact. Visually, the object appears to change shape and form as it moves relative to the camera ... The underlying cause is because the object is rasterized differently to the screen each time, resulting in an inconsistent set of pixels being drawn, which is most commonly due to sub-pixel motion of the object. The result is a visually distracting artefact, which is particularly noticeable in outlines." Fix: snapping of relative object motion. — [ProPixelizer docs: Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts/)
- ProPixelizer on jaggies: "A hallmark of pixel art is clean edges ... creating perfect 'staircases' of 2x1 pixels. An interrupted staircase is usually called a jaggie." Fix: camera "first rotated 45 degrees about the vertical, and then tilted 30 degrees below horizontal", and integer upscaling or a pixel-art antialiasing filter, since a non-integer upscale causes "rows and columns of pixels to be of different sizes". — [ProPixelizer docs: Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts/)
- ProPixelizer on the cost of snapping: "objects must be snapped to the pixels of the low-resolution target. When the target is more pixelated, the object motion becomes more constrained." Its answer is "Pixel Expansion", drawing objects "as a dithered pattern, and then expanding these dots into larger pixels through a post process", which also allows per-object pixel sizes. — [ProPixelizer docs: Pixelisation Controls](https://propixelizer.github.io/docs/usage/pixelization/)
- Holland: "There are many temporal artefacts; swimming and creeping and jittering of pixels on screen"; fix is camera snap plus sub-pixel shift of the output. — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- three.js example: object position snapping "so they don't shimmer when pixelated", plus rotation snapping in 15-degree steps. — [webgl_postprocessing_pixel.html](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- Holland on light-driven flicker: directional light attenuation is smoothed "to avoid some of the shadow flickering of a slow moving sun", and noise added to normals "to help with shadow popping on flat surfaces". — [davidhol.land](https://www.davidhol.land/articles/3d-pixel-art-rendering/)

### Inferences
- **Thin geometry.** No source I read gives a specific fix for outline flicker on geometry thinner than a pixel. It follows from the algorithms that a sub-pixel-thin object either rasterises (and then every one of its pixels is nearer than a neighbour, so the whole object becomes outline colour) or does not (and vanishes), frame to frame, unless both camera and object are snapped. The sources' general answer is to snap, to model "low poly models with clearly defined outer edges" (Holland), and to tune per scene.
- **Coplanar, same-depth neighbours.** Depth and normal tests cannot separate two objects that meet flush on the same plane (a rug on a floor, two crates side by side with aligned faces). Kody King's and Holland's shaders will draw nothing there. Only the ID-based designs (ProPixelizer's object IDs, synchre3d's material classes) address it, and synchre3d's four classes only separate categories, not individual objects.
- **Why ID in the normal target is convenient.** synchre3d packs the class ID into the spare alpha channel of the normal target, so the outline pass still needs only colour, depth and one normal+ID texture. For a custom renderer with free choice of attachments, an 8-bit or 16-bit ID attachment alongside view-space normals gives the same information without stealing a material channel.
- **Alpha-tested foliage.** The common thread is that anything written to depth and normals gets edge-detected. The fixes seen are: tag it with an ID and skip or relax the test (synchre3d), keep it out of the prepass (which in Godot pushes it into the transparent pass and breaks ordering, per Holland), or blur depth for effects that do not need sharp edges (Holland's god rays). A renderer that controls its own passes can simply write a "no outline" or "outline only against other classes" flag.
- **Transparent surfaces.** A post-process outline sees only what is in the opaque depth and normal targets. Transparent objects either get no outline or, if the outline pass runs after them, have the lines of the objects behind drawn over them. Holland's engine patch amounts to running outlines before the transparent pass so that water refraction sees outlined objects.

### Gaps
- I searched for Reddit and forum threads with posted code about thin-geometry flicker and ID buffers in t3ssel8r recreations and did not find any I could open; Holland mentions answering "many questions on my r/godot posts", which I did not locate.
- I did not open the Hacker News thread or the Mars First Logistics r/Unity3D post, so their content above is from search summaries only.
- Alexander Ameye's edge-detection article was checked: it uses a Roberts cross on depth, normals and luminance with hard-coded thresholds (`1 / 200.0f` for depth, `1 / 4.0f` for normals) and defers to Roystan for grazing-angle artefacts; it does not discuss ID buffers or thin geometry, so it added nothing specific to this question. — [ameye.dev edge detection outlines](https://ameye.dev/notes/edge-detection-outlines/)
- I did not review Daniel Ilett's tutorials or the paid kits by Brunich, OrdinaryCicada and PixelageGames beyond search summaries.
