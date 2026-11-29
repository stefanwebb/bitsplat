# 2D Gaussian Splatting (2DGS) — implementation notes for a real-time splat renderer

Paper confirmed: "2D Gaussian Splatting for Geometrically Accurate Radiance Fields", Binbin Huang, Zehao Yu, Anpei Chen, Andreas Geiger, Shenghua Gao. arXiv:2403.17888 (v1 26 Mar 2024, v3 22 Feb 2025), ACM DOI 10.1145/3641519.3657428 (SIGGRAPH 2024 conference papers). Source links used throughout:

- Paper: https://arxiv.org/abs/2403.17888 (HTML: https://arxiv.org/html/2403.17888)
- Official rasteriser: https://github.com/hbb1/diff-surfel-rasterization (`cuda_rasterizer/forward.cu`, `auxiliary.h`, `config.h`), read at `main` on 2026-11-23
- Official trainer: https://github.com/hbb1/2d-gaussian-splatting (`README.md`, `gaussian_renderer/__init__.py`, `utils/point_utils.py`, `train.py`)

Labels used below: **[RENDER]** usable at render time on any model, **[AUTHOR]** usable when building models procedurally, **[TRAIN-ONLY]** exists only as a loss or optimisation step for photo-trained models.

Where a formula is marked "code", it is transcribed from the official CUDA source, which is the ground truth; the paper and the code differ in a few places and these are called out.

---

## 1. How is a 2D Gaussian (surfel) parameterised, and how does storage compare with a 3D covariance?

### Takeaway
A surfel is a centre `p`, two orthonormal tangent vectors `t_u, t_v` and two scales `s_u, s_v`; the normal is `t_u x t_v` and there is no third scale. The Gaussian is evaluated in the splat's own (u, v) plane as `exp(-(u^2+v^2)/2)`, so the splat is an exact planar ellipse, not a thin ellipsoid. **[RENDER] [AUTHOR]**

### Cited Findings
- The splat "is characterized by its central point p_k, two principal tangential vectors t_u and t_v, and a scaling vector S = (s_u, s_v)"; the normal is `t_w = t_u x t_v`; orientation is `R = [t_u, t_v, t_w]` and scale is a 3x3 diagonal matrix "whose last entry is zero". — [Paper §4.1](https://arxiv.org/html/2403.17888)
- Plane parameterisation, Eq. 4-5: `P(u,v) = p_k + s_u t_u u + s_v t_v v = H (u,v,1,1)^T`, with `H = [[s_u t_u, s_v t_v, 0, p_k],[0,0,0,1]] = [[RS, p_k],[0,1]]` (a 4x4 homogeneous matrix whose third column is zero). — [Paper §4.1](https://arxiv.org/html/2403.17888)
- Gaussian value in local space, Eq. 6: `G(u) = exp(-(u^2+v^2)/2)`. — [Paper §4.1](https://arxiv.org/html/2403.17888)
- Each primitive also has opacity and view-dependent colour as spherical harmonics, as in 3DGS. — [Paper §4.1](https://arxiv.org/html/2403.17888)
- In the official code the learnable inputs per splat are a 3-float centre, a 2-float scale (`glm::vec2* scales`) and a 4-float quaternion (`glm::vec4* rotations`); `L = R * S` is built in `compute_transmat` and only its first two columns (the scaled tangents) and third column (the normal) are used. — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Reported model size on DTU: 2DGS 52 MB versus 3DGS 113 MB and SuGaR 1247 MB (Table 3). This is a whole-model figure from training, so it mostly reflects primitive count. — [Paper Table 3](https://arxiv.org/html/2403.17888)

### Inferences
- Geometry storage: 2DGS source form is 3 + 2 + 4 = 9 floats; 3DGS source form is 3 + 3 + 4 = 10 floats; a precomputed symmetric 3D covariance is 3 + 6 = 9 floats. So the surfel form is no smaller than position + 3D covariance, but it carries strictly more useful information: an explicit normal and explicit tangent axes.
- A renderer-friendly surfel record is `p` plus the two scaled tangents `a = s_u t_u`, `b = s_v t_v` (9 floats, no quaternion decode per view). The equivalent 3D covariance is the rank-2 matrix `a a^T + b b^T`, and the normal is `normalize(a x b)`.
- For this renderer's existing "very flat 3D Gaussian" models, the conversion is an eigen-decomposition of each 3D covariance: the smallest-eigenvalue eigenvector is the normal, the other two eigenvectors times the square roots of their eigenvalues are `a` and `b`. For procedurally authored discs the generator already knows `a`, `b` and the normal, so it should emit them directly rather than round-tripping through a covariance. **[AUTHOR]**
- Kernel convention: the renderer uses `alpha = opacity * exp(-r^2)` cut at r = 2; 2DGS uses `exp(-0.5 * rho)` with `rho = u^2 + v^2`. They match with `r^2 = rho / 2`, so the renderer's cutoff r = 2 corresponds to `rho = 8` (about 2.83 sigma) versus the 3 sigma used by 2DGS for bounding boxes. Folding a factor of sqrt(2) into `a` and `b` lets the pixel kernel keep `exp(-r^2)`.

### Gaps
- The paper gives no per-primitive byte count; the 9-float figure is derived from the code's input types, not stated by the authors.

---

## 2. What exactly is the perspective-accurate ray-splat intersection, and what must a renderer store per projected splat?

### Takeaway
Per splat per view, compute one 3x3 matrix `T` that maps the splat's local `(u, v, 1)` to homogeneous pixel coordinates `(x*w, y*w, w)`. Per pixel, form two 3-vectors `k = x*Tw - Tu`, `l = y*Tw - Tv`, take their cross product and divide by its z: that gives `(u, v)` exactly, with no matrix inverse and no affine approximation. Depth falls out as `Tw . (u, v, 1)`. **[RENDER]** — this is the direct fix for the renderer's EWA distortion on large and grazing splats.

### Cited Findings
- Motivation: the affine approximation "is only accurate at the center of the Gaussian and has increasing approximation error with increased distance to the center" (citing Zwicker et al. 2004). The classic fix projects the conic implicitly with `M = (WH)^-1`, but "the inverse transformation introduces numerical instability, especially when the splat degenerates into a line segment"; earlier surface-splatting renderers discarded such splats by threshold. — [Paper §4.2](https://arxiv.org/html/2403.17888)
- Eq. 7: `x = (xz, yz, z, z)^T = W P(u,v) = W H (u,v,1,1)^T`, where `W` is the 4x4 world-to-screen transform. — [Paper §4.2](https://arxiv.org/html/2403.17888)
- The pixel ray is the intersection of two planes, `h_x = (-1,0,0,x)^T` and `h_y = (0,-1,0,y)^T`. Planes transform by the inverse transpose, so moving them into splat space needs only `(WH)^T` (Eq. 8): `h_u = (WH)^T h_x`, `h_v = (WH)^T h_y`. — [Paper §4.2](https://arxiv.org/html/2403.17888)
- Eq. 9: `h_u . (u,v,1,1)^T = h_v . (u,v,1,1)^T = 0`. Eq. 10 (closed form): `u(x) = (h_u^2 h_v^4 - h_u^4 h_v^2) / (h_u^1 h_v^2 - h_u^2 h_v^1)`, `v(x) = (h_u^4 h_v^1 - h_u^1 h_v^4) / (h_u^1 h_v^2 - h_u^2 h_v^1)`, where superscripts index the plane's four components and the third components are always zero. — [Paper §4.2](https://arxiv.org/html/2403.17888)
- The method is credited to Sigg et al. 2006 and to Weyrich et al. 2007 ("a method originally designed for specialized hardware"). — [Paper §4.2](https://arxiv.org/html/2403.17888)
- Code, per splat per view (`compute_transmat`): `splat2world` is the 4x3 matrix with columns `(s_u t_u, 0)`, `(s_v t_v, 0)`, `(p, 1)`; `ndc2pix` is the 3x4 matrix with rows `(W/2, 0, 0, (W-1)/2)`, `(0, H/2, 0, (H-1)/2)`, `(0, 0, 0, 1)`; `T = transpose(splat2world) * world2ndc * ndc2pix`. In ordinary column-vector notation this is `M = ndc2pix * Proj * splat2world`, a 3x3 matrix, and the stored `Tu, Tv, Tw` are its three rows. The view-space normal is `L[2]` rotated by the view matrix. — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Code, per pixel per splat (`renderCUDA`), quoted:
  ```
  float3 k = pix.x * Tw - Tu;
  float3 l = pix.y * Tw - Tv;
  float3 p = cross(k, l);
  if (p.z == 0.0) continue;
  float2 s = {p.x / p.z, p.y / p.z};
  float rho3d = (s.x * s.x + s.y * s.y);
  float2 d = {xy.x - pixf.x, xy.y - pixf.y};
  float rho2d = FilterInvSquare * (d.x * d.x + d.y * d.y);
  float rho = min(rho3d, rho2d);
  float depth = (s.x * Tw.x + s.y * Tw.y) + Tw.z;
  if (depth < near_n) continue;
  float power = -0.5f * rho;
  float alpha = min(0.99f, opa * exp(power));
  if (alpha < 1.0f / 255.0f) continue;
  float test_T = T * (1 - alpha);
  if (test_T < 0.0001f) { done = true; continue; }
  ```
  — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Per-splat data the reference rasteriser fetches in the pixel loop: `collected_xy` (float2), `collected_normal_opacity` (float4: view-space normal xyz + opacity), `collected_Tu/Tv/Tw` (3 x float3), plus the RGB feature (3 floats) read by splat id. That is 2 + 4 + 9 + 3 = 18 floats = 72 bytes, all 32-bit float. — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Sorting and tiling are unchanged from 3DGS: "2D Gaussians are sorted based on the depth of their center and organized into tiles based on their bounding boxes"; the code sets `depths[idx] = p_view.z` and uses 16x16 tiles (`BLOCK_X 16`, `BLOCK_Y 16`). — [Paper §4.2](https://arxiv.org/html/2403.17888); [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu); [config.h](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/config.h)
- The paper's own ablation of exact versus affine: the affine baseline is produced by "configuring one scale of the 3D Gaussian to 1e-6" in the 3DGS rasteriser; "While affine approximation already yields promising results, integrating the proposed ray-splat intersection scheme results in more accurate depth map generation under perspective projection" (Appendix C, Fig. 7, which shows a plane tiled by 2D Gaussians distorting under the affine approximation). — [Paper Appendix C](https://arxiv.org/html/2403.17888)

### Inferences
- Why the code's formula equals Eq. 10: a point `(u,v,1)` projects to pixel `x = (Tu . (u,v,1)) / (Tw . (u,v,1))`, so `(x*Tw - Tu) . (u,v,1) = 0` and likewise for y. `(u,v,1)` is therefore perpendicular to both `k` and `l`, i.e. proportional to `k x l`. `k` and `l` are the paper's `h_u`, `h_v` with the zero component dropped (and a sign flip that cancels).
- Because the last row of the 3DGS-convention projection matrix yields view-space z as `w`, `Tw . (u,v,1)` is the view-space depth of the hit point. A renderer using a different projection convention must make sure the third row of `M` is view depth (or carry depth separately).
- Per-pixel cost versus the current conic: the conic needs 2 subtractions and about 5 multiply-adds before `exp`. The intersection needs about 6 mul + 6 sub for `k, l`, 6 mul + 3 sub for the cross product, one reciprocal and 2 mul for `(u, v)`, 2 mul + add for `rho3d`, 2 sub + 3 mul for the low-pass term, a `min`, and 2 mul-adds for depth. Roughly 3-4x the arithmetic before the `exp`, plus one divide. In a kernel that is memory-bound this arithmetic matters less than the record size.
- Record-size reduction (derived, not from the paper): `(u, v)` is invariant to scaling `M` by any constant, because `k` and `l` both scale and the cross-product ratio cancels. Dividing `M` by `Tw.z` (the view depth of the centre, `z_c`) makes `Tw.z = 1`, and then `Tu.z` and `Tv.z` are exactly the projected centre in pixels (set u = v = 0). So a compact record is: 8 floats of normalised `M` (32 bytes, which already contain the 2D centre) + `z_c` (4 bytes, only needed if depth is output) + half-float RGBA (8 bytes) + octahedral-encoded normal (2-4 bytes) = 46-48 bytes, against today's 32. Without depth/normal output it is 40 bytes.
- Half floats are probably not adequate for `M`: entries are in pixels (up to ~3000) and the cross product subtracts nearly equal products for grazing splats. Treat 32-bit as required unless tested.
- The projected centre used for the low-pass term in the reference code is the bounding-box centre, not the true projected centre (see §3 and §5); with the normalised form above the true centre is free.
- Splats that cross the camera plane (some `Tw . (u,v,1) <= 0` inside the footprint) are not handled gracefully by the reference code: it culls on centre depth `p_view.z <= 0.2` and skips individual pixels with `depth < near_n`. A game camera that walks through large ground-plane discs needs an explicit policy (cull, clamp the box to the screen, or per-pixel reject as the reference does).
- Popping is not addressed: 2DGS still sorts by centre depth. But the exact per-pixel hit depth it produces is the ingredient a per-pixel or per-tile re-sort needs.

### Gaps
- No published measurement isolates the per-pixel cost of the intersection from the rest of the pipeline (bounding boxes, auxiliary outputs); the op counts above are read off the code.
- Precision behaviour of the cross-product formulation at extreme grazing angles is not analysed in the paper beyond the low-pass fallback.

---

## 3. How are degenerate edge-on splats handled (object-space low-pass filter)? Constants?

### Takeaway
Each splat's Gaussian value is the maximum of the true surfel Gaussian and a fixed screen-space Gaussian of sigma = sqrt(2)/2 pixel centred on the splat, implemented as a `min` of the two squared distances. It guarantees a roughly 1-pixel footprint for edge-on or tiny splats. It is a floor, not a convolution: large splats are not widened. **[RENDER]**

### Cited Findings
- Eq. 11: `G_hat(x) = max{ G(u(x)), G((x - c)/sigma) }`, "where ... c is the projection of center p_k", attributed to the object-space low-pass filter of Botsch et al. 2005. "In our experiments, we set sigma = sqrt(2)/2 to ensure sufficient pixels are used during rendering." — [Paper §4.2](https://arxiv.org/html/2403.17888)
- Reason given: "When a 2D Gaussian is observed from a slanted viewpoint, it degenerates to a line in screen space. Therefore, it might be missed during rasterization." — [Paper §4.2](https://arxiv.org/html/2403.17888)
- Code constants: `FilterSize = 0.707106` ("sqrt(2) / 2") and `FilterInvSquare = 2.0f`. The pixel loop computes `rho2d = FilterInvSquare * |xy - pix|^2` and `rho = min(rho3d, rho2d)`, then `alpha = min(0.99, opa * exp(-0.5 * rho))`. — [auxiliary.h](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/auxiliary.h); [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- The filter also sets a minimum bounding radius: `radius = ceil(max(max(extent.x, extent.y), cutoff * FilterSize))` with `cutoff = 3.0`, i.e. at least ceil(2.12) = 3 pixels. — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Paper/code difference: the code's filter centre `xy` is `point_image`, which is the centre of the perspective-correct bounding box returned by `compute_aabb`, not the projection of `p_k`. The source comment says: "The center of the bounding box is used to create a low pass filter". — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Depth of filter-dominated pixels is still the ray-plane intersection depth; an alternative is left commented out: "if a point is too small, its depth is not reliable? depth = (rho3d <= rho2d) ? depth : Tw.z". — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Other thresholds in the same loop: skip if `p.z == 0.0`; skip if `depth < near_n` with `near_n = 0.2`; alpha clamp 0.99; alpha cutoff 1/255; early-out when transmittance would drop below 0.0001. — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu); [auxiliary.h](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/auxiliary.h)
- The official repo later "removed the gradient of the low-pass filter used for densification" (a training detail), confirming the filter is otherwise a pure forward-pass feature. — [2DGS README](https://github.com/hbb1/2d-gaussian-splatting/blob/main/README.md)

### Inferences
- In the renderer's `exp(-r^2)` convention the fallback is simply `r^2 = |pixel - centre|^2` in pixels (since `0.5 * 2 * d^2 = d^2`): a Gaussian of variance 0.5 px^2. Compare with the current +0.3 px^2 covariance dilation, which widens every splat by convolution.
- Consequences of max-instead-of-convolve: (a) large splats keep their exact authored shape, which suits hard-edged opaque discs; (b) minified splats (smaller than a pixel) are drawn at full opacity over about a pixel, so distant dense content will brighten and shimmer just as un-compensated 3DGS dilation does. 2DGS has no Mip-Splatting-style opacity compensation; a renderer wanting stable minification needs to add one (e.g. scale alpha by true-footprint-area / filtered-area) or LOD the model.
- For an edge-on splat the intersection `(u, v)` is huge and the hit depth is far from the splat; the reference still writes that depth into the depth accumulators. A G-buffer renderer should substitute the centre depth (`Tw.z`, the commented-out line) whenever the filter branch wins.
- The fallback costs 2 subtractions, 3 multiplies and a `min` per pixel-splat, and no extra storage if the centre is recoverable from the normalised matrix (§2).

### Gaps
- No ablation in the paper quantifies the filter's effect on image quality or aliasing; sigma = sqrt(2)/2 is given as an empirical choice only.

---

## 4. How are depth (mean vs median) and normals rendered, what do they cost, and how would a deferred renderer use them?

### Takeaway
Depth and normal are by-products of the same front-to-back loop: expected depth is the blend-weighted sum of hit depths divided by accumulated alpha, median depth is the hit depth of the last splat blended while transmittance is still above 0.5, and the normal is the blend-weighted sum of per-splat (constant) view-space normals flipped to face the camera. Cost is a handful of multiply-adds per blended splat and three or four extra output channels. **[RENDER]** — works on untrained, authored models, and is the highest-value idea for a game engine.

### Cited Findings
- Mean depth: `z_mean = sum_i w_i z_i / (sum_i w_i + eps)` with `w_i = T_i * alpha_i * G_hat_i`. "It is important to normalize the depth with the accumulated alpha ... to ensure that a 2D Gaussian can be rendered as a planar 2D disk in the depth visualization." — [Paper Appendix B](https://arxiv.org/html/2403.17888)
- Median depth: `z_median = max{ z_i | T_i > 0.5 }`, "considering T_i = 0.5 as the pivot for surface and free space". If accumulated alpha never reaches 0.5 it "selects the last Gaussian" (contrasted with Luiten et al., who use a default value of 15). — [Paper Appendix B](https://arxiv.org/html/2403.17888)
- Code for the accumulators, inside the blend loop after `w = alpha * T`: `D += depth * w;` then `if (T > 0.5) { median_depth = depth; median_contributor = contributor; }` then `for ch: N[ch] += normal[ch] * w;`. `T` here is the transmittance before this splat is applied. Outputs written per pixel: `D`, `1 - T` (alpha), `N[0..2]`, `median_depth`, `distortion` (7 auxiliary channels). — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- The normal is constant per splat: the third column of `R*S` (i.e. `t_w`) rotated into view space, then flipped toward the camera: `float cos = -sumf3(p_view * normal); if (cos == 0) return; float multiplier = cos > 0 ? 1 : -1; normal = multiplier * normal;` under `#if DUAL_VISIABLE` (splats are two-sided; exactly edge-on splats are dropped). — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Post-processing in Python: the normal map is rotated from view to world space; expected depth is `allmap[0] / render_alpha`; the "surface depth" is `expected * (1 - depth_ratio) + depth_ratio * median`; the rendered normal map is left unnormalised (it is alpha-weighted) and the depth-derived normal is multiplied by alpha to match. — [gaussian_renderer/__init__.py](https://github.com/hbb1/2d-gaussian-splatting/blob/main/gaussian_renderer/__init__.py)
- Authors' guidance on which depth: "For unbounded/large scenes, we suggest using mean depth, i.e., depth_ratio=0, for less 'disk-aliasing' artifacts"; code comment: "for bounded scene, use median depth ... for unbounded scene, use expected depth ... to reduce disk anliasing". — [2DGS README](https://github.com/hbb1/2d-gaussian-splatting/blob/main/README.md); [gaussian_renderer/__init__.py](https://github.com/hbb1/2d-gaussian-splatting/blob/main/gaussian_renderer/__init__.py)
- Median depth gives better meshes than expected depth, which "is more sensitive to outliers" (Table 5, row C vs E). — [Paper §6.3](https://arxiv.org/html/2403.17888)
- Normal-from-depth (used for the loss, Eq. 15): `N(x,y) = (grad_x p_s x grad_y p_s) / |...|`, by central finite differences of the back-projected depth points (`depth_to_normal` uses `points[2:] - points[:-2]` in each axis). — [Paper §5](https://arxiv.org/html/2403.17888); [utils/point_utils.py](https://github.com/hbb1/2d-gaussian-splatting/blob/main/utils/point_utils.py)
- The paper claims "view consistent normals and depth maps" as a benefit of the planar primitive, in contrast with 3DGS whose per-view intersection planes vary. — [Paper Fig. 1 caption and §3](https://arxiv.org/html/2403.17888)
- gsplat's 2DGS rasteriser exposes the same outputs: `render_normals`, `surf_normals` (derived from depth), `render_distort`, `render_median`, with `depth_mode` 'expected' or 'median'. — [gsplat rasterization docs](https://docs.gsplat.studio/main/apis/rasterization.html)

### Inferences
- Cost at render time: per blended splat, 1 multiply-add for depth, 3 for the normal, 1 compare-and-select for the median. Per pixel, 4-5 more output channels (depth, normal xyz or 2-channel encoded normal, optionally alpha). The larger cost is fetching the per-splat normal (3-4 extra bytes per record if octahedral-encoded) and the extra texture writes.
- For this renderer's opaque discs, transmittance collapses within one or two splats, so "median" is effectively "first opaque hit". Recommended G-buffer rule: write depth and normal of the splat that takes transmittance through 0.5 (crisp, no blending of normals across depth discontinuities), and optionally also the alpha-weighted mean for soft edges. Blended mean depth across a silhouette averages foreground and background and produces depths that lie on neither surface, which is harmful for deferred lighting and compositing; the median avoids that at the price of disc-shaped stair-steps ("disk aliasing").
- Because a surfel is planar, exact per-pixel depth does not need the full intersection. For the plane `n . X = n . p` and view ray `X = z * (x_n, y_n, 1)`, `1/z = (n . (x_n, y_n, 1)) / (n . p)`, which is affine in pixel coordinates. Three floats per splat give perspective-exact depth for a flat splat even if colour is still evaluated with the cheap EWA conic. This is the planar special case of RaDe-GS's rasterised depth (§7).
- Deferred use: (1) reconstruct view-space position from depth and pixel; (2) shade with the normal plus the splat colour as albedo (Lambert/Blinn/PBR with constant authored roughness); (3) shadow maps by running the same pipeline from the light with depth-only output; (4) SSAO, fog, depth-of-field, outlines from the depth/normal buffers; (5) composite with triangle meshes by converting splat view-z to the mesh pass's depth encoding and depth-testing, or by seeding the splat pass's transmittance from the mesh depth buffer.
- Per-splat constant normals give faceted shading at disc scale. Smooth shading needs either small discs or normals from depth gradients (Eq. 15) blended with the splat normal; authored models could instead carry a per-splat shading normal distinct from the geometric plane normal. **[AUTHOR]**
- Two-sided flipping is right for photo-trained content. For closed authored surfaces, back-face culling in the projection pass (drop splats with `cos <= 0`) is a free reduction in splat count that the reference code does not do.

### Gaps
- The paper reports no timing for the auxiliary outputs; the reference build always computes them (`RENDER_AXUTILITY 1`), so published 2DGS speeds include this overhead.
- No source evaluates 2DGS depth/normal buffers for deferred shading in a game renderer; the usage list above is engineering inference.

---

## 5. Measured rendering speed versus 3DGS, why, and the tile bounding box

### Takeaway
The paper itself reports no FPS figures (only training time and the phrase "real-time rendering"). Third-party measurements put the reference 2DGS rasteriser at roughly 40-60% of 3DGS's frame rate. The bounding box is a perspective-exact axis-aligned box of the 3-sigma ellipse computed in closed form from `T`, then loosened to a square of the larger half-extent.

### Cited Findings
- The paper's efficiency numbers are training times: DTU, 2DGS 5.5 min (15k iters) / 10.9 min (30k) versus 3DGS 11.2 min; Tanks and Temples 15.5 min versus 14.3 min for 3DGS, on a single RTX 3090. A text search of the v3 HTML finds no "FPS" figure. — [Paper Tables 1-3, §6.1](https://arxiv.org/html/2403.17888)
- EGGS (arXiv 2512.02932) Table 11, average FPS: 3DGS 323 / 158 / 145 and 2DGS 187 / 59 / 76 on LLFF / Tanks&Temples / Mip-NeRF360. Their explanation: "2DGS adopts a ray-splat-intersection rasterization pipeline, which provides improved geometric accuracy but is more computationally intensive, resulting in slower rendering", whereas affine projection "is efficient but less accurate". Their hybrid of both rasterisers reaches 268 / 125 / 104. — [EGGS, Appendix G](https://arxiv.org/html/2512.02932)
- Quadratic Gaussian Splatting's efficiency table (single A6000): 2DGS 15.34 FPS on Mip-NeRF360 and 31.66 FPS on TNT; GOF 7.61 and 13.45; QGS 7.92 and 13.27. These absolute numbers are far lower than EGGS's and the measurement conditions were not captured, so treat only the ratios as informative. — [QGS](https://arxiv.org/html/2411.16392)
- RaDe-GS's critique: 2D GS "reformulate[s] the Gaussian primitives in ways that reduce both rendering quality and computational efficiency". — [RaDe-GS](https://arxiv.org/html/2406.01467)
- An official update "Improve[d] training speed by 30%~40% through the cuda operator fusing" (2024/05/17), so speeds measured before and after differ. — [2DGS README](https://github.com/hbb1/2d-gaussian-splatting/blob/main/README.md)
- Bounding box, code (`compute_aabb`, with `T[0], T[1], T[2]` = `Tu, Tv, Tw` and `*` element-wise):
  ```
  glm::vec3 t = glm::vec3(cutoff * cutoff, cutoff * cutoff, -1.0f);
  float d = glm::dot(t, T[2] * T[2]);
  if (d == 0.0) return false;
  glm::vec3 f = (1 / d) * t;
  glm::vec2 p = glm::vec2(glm::dot(f, T[0] * T[2]), glm::dot(f, T[1] * T[2]));
  glm::vec2 h0 = p * p - glm::vec2(glm::dot(f, T[0] * T[0]), glm::dot(f, T[1] * T[1]));
  glm::vec2 h = sqrt(max(glm::vec2(1e-4, 1e-4), h0));
  point_image = {p.x, p.y};  extent = {h.x, h.y};
  ```
  with `cutoff = 3.0f`. `p` is the box centre in pixels and `h` its half-extents. — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- The box is then made square: `radius = ceil(max(max(extent.x, extent.y), cutoff * FilterSize))`, and `getRect(point_image, radius, ...)` covers `p +/- radius` in 16-pixel tiles. — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu); [auxiliary.h](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/auxiliary.h)
- An opacity-aware tighter cutoff exists but is disabled (`#define TIGHTBBOX 0`): `cutoff = sqrtf(max(9.f + 2.f * logf(opacities[idx]), 0.000001))`, commented "no use in the paper, but it indeed help speeds". — [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu); [auxiliary.h](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/auxiliary.h)
- The paper text only says "a screen space bounding box is computed for each Gaussian primitive"; the closed form above appears only in the code. — [Paper §4.2](https://arxiv.org/html/2403.17888)
- QGS reports that "introducing a tighter bounding box and optimizing global memory access on the GPU" doubled its speed, evidence that box tightness dominates for surfel-type rasterisers. — [QGS](https://arxiv.org/html/2411.16392)

### Inferences
- Plausible causes of the slowdown, in order of likely weight for a compute rasteriser: (1) a per-splat record more than twice as large (18 floats fetched per splat versus 3DGS's 2 + 4 conic/opacity + 3 colour), which hurts a memory-bound blend loop; (2) the square box of the larger half-extent, which for a thin grazing ellipse covers many tiles the splat never touches; (3) more arithmetic and a divide per pixel-splat; (4) always-on auxiliary outputs including the distortion accumulators. Only (3) is intrinsic to the method.
- The renderer can therefore expect to do better than the 0.4-0.6x ratio: use the rectangle `p +/- h` rather than the square, use the renderer's own cutoff (`cutoff^2 = 8` for r = 2) or the opacity-aware cutoff, compact the record to ~48 bytes, and skip the distortion terms entirely.
- The closed-form box is exact for the perspective projection of the ellipse and is itself a correctness upgrade over the EWA radius for large or grazing splats (which today are both mis-shaped and mis-bounded). It costs about 15 multiplies, one reciprocal and two square roots per splat per camera move, which is negligible next to the sort.
- `d` changes sign when the 3-sigma ellipse crosses the camera plane (the projected conic becomes a hyperbola); the reference only guards `d == 0`. `h0` is clamped at 1e-4, so a box is still produced but it is not a valid bound in that case. Needs an explicit guard for in-scene game cameras.
- The box centre `p` differs from the projected splat centre under strong perspective; the current pipeline's assumption that the tile rectangle is centred on the projected mean no longer holds.

### Gaps
- No primary-source FPS measurement from the 2DGS authors was found.
- EGGS's GPU model and resolution for Table 11 were not captured; QGS's FPS protocol (resolution, whether auxiliary buffers are on) was not captured. The two sources disagree by roughly 5x in absolute 2DGS FPS on Mip-NeRF360 (76 vs 15.34), so absolute figures are unreliable.
- No measurement exists for a Metal or Apple-silicon implementation of the 2DGS intersection.

---

## 6. Which parts are training-only, and are any useful for procedurally authored content?

### Takeaway
The two regularisers (depth distortion, normal consistency), the densification changes and TSDF mesh extraction exist only to recover geometry from photos. None is needed to render authored surfels. Their accumulators make useful debug views and authoring validators, and that is the extent of their value here.

### Cited Findings
- Depth distortion loss, Eq. 13: `L_d = sum_{i,j} w_i w_j |z_i - z_j|`; purpose: "concentrate the weight distribution along the rays by minimizing the distance between the ray-splat intersections", because 3DGS blending "doesn't consider the distance between intersected Gaussian primitives". **[TRAIN-ONLY]** — [Paper §5](https://arxiv.org/html/2403.17888)
- Implementation: an L2 version on NDC-mapped depth `m`, computed in one front-to-back pass with running sums `A_i = sum w_j`, `D_i = sum w_j m_j`, `D2_i = sum w_j m_j^2` and per-splat term `e_i = m_i^2 A_{i-1} + D2_{i-1} - 2 m_i D_{i-1}`. Code: `m = far_n / (far_n - near_n) * (1 - near_n / depth); distortion += (m*m*A + M2 - 2*m*M1) * w;`. — [Paper Appendix A](https://arxiv.org/html/2403.17888); [forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Paper/code discrepancy: Appendix A says near and far are "empirically set to 0.2 and 1000"; the code has `near_n = 0.2; far_n = 100.0`. gsplat notes its distortion output is an "L1 version, different from L2 version in 2DGS paper". — [Paper Appendix A](https://arxiv.org/html/2403.17888); [auxiliary.h](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/auxiliary.h); [gsplat docs](https://docs.gsplat.studio/main/apis/rasterization.html)
- Normal consistency loss, Eq. 14: `L_n = sum_i w_i (1 - n_i^T N)`, aligning each splat's camera-facing normal with the normal `N` from depth-map finite differences taken at the median intersection (accumulated opacity 0.5). **[TRAIN-ONLY]** — [Paper §5](https://arxiv.org/html/2403.17888)
- Total loss, Eq. 16: `L = L_c + alpha L_d + beta L_n`, with `alpha = 1000` (bounded), `100` (unbounded), `beta = 0.05`. In the released code the normal term is enabled after iteration 7000 and the distortion term after 3000. **[TRAIN-ONLY]** — [Paper §5](https://arxiv.org/html/2403.17888); [train.py](https://github.com/hbb1/2d-gaussian-splatting/blob/main/train.py)
- Ablation: without normal consistency, "noisy surface orientations"; without depth distortion, "a noisy surface" and "blurred surface normals". — [Paper §6.3, Fig. 6](https://arxiv.org/html/2403.17888)
- Mesh extraction: render depth maps for the training views and fuse with Open3D TSDF, voxel size 0.004 and truncation 0.02; this beat screened Poisson reconstruction from splat centres and normals because SPSR cannot "incorporate the opacity and the size of 2D Gaussian primitives". An unbounded variant contracts space into a sphere with adaptive truncation. **[TRAIN-ONLY in purpose; an offline tool]** — [Paper §6.1, §6.3](https://arxiv.org/html/2403.17888); [2DGS README](https://github.com/hbb1/2d-gaussian-splatting/blob/main/README.md)
- Densification specifics (gradient of the 3D centre projected to screen, threshold 0.0002, pruning opacity < 0.05 every 3000 steps) are optimisation details. **[TRAIN-ONLY]** — [Paper §6.1](https://arxiv.org/html/2403.17888)
- Stated limitations: assumes "surfaces with full opacity" (semi-transparent surfaces such as glass are handled poorly); densification favours texture-rich over geometry-rich areas; regularisation trades image quality for geometry and can over-smooth. — [Paper §7](https://arxiv.org/html/2403.17888)

### Inferences
- Authored discs are placed on a known surface with known normals and full opacity, which is precisely the state the two losses try to push a photo-trained model toward. The losses have nothing to fix. The paper's "full opacity" limitation is a non-issue, even a match, for opaque authored surfels.
- Authoring-time analogues worth having: **[AUTHOR]**
  - Normal-consistency as a validator: render the splat-normal buffer and the depth-gradient normal (Eq. 15) and show `1 - n . N`. High values flag discs whose orientation disagrees with the surface they tile, or gaps and overlaps between discs.
  - Distortion as a debug heat-map: the single-pass accumulator shows where several partially transparent layers at different depths contribute to one pixel, i.e. where the generator produced stacked or interpenetrating discs that cost fill-rate and will pop under centre-depth sorting.
  - Coverage check: the alpha buffer (`1 - T`) reveals holes between discs at authoring time.
- TSDF fusion is not needed when source geometry exists. Its only plausible use is baking a collision or occluder proxy mesh from a splat-only asset with no source mesh.
- None of these should run in the shipping per-frame path.

### Gaps
- No source discusses 2DGS-style regularisers for procedurally generated splats; the analogues above are inference.

---

## 7. What do related and follow-up works add that matters for rendering? Which viewers support 2DGS?

### Takeaway
The follow-ups split into three directions relevant to a renderer: cheaper depth/normal for ordinary 3D Gaussians (RaDe-GS), exact ray-based evaluation of 3D Gaussians (GOF, 3DGRT, 3DGUT), and richer surfels (Gaussian Surfels, QGS). For flat authored discs, 2DGS's exact intersection plus RaDe-style "depth is a plane" is the relevant pair; the unscented transform is an alternative fix for projection error that keeps a conic-style pipeline.

### Cited Findings
- **Gaussian Surfels** (Dai et al., arXiv 2404.17774): flattens by "directly setting the z-scale of 3D Gaussian points to 0", takes the normal as `n_i = R(r_i)[:, 2]`, and adds a depth-normal consistency loss because the photometric gradient with respect to the local z-axis vanishes; meshing is by screened Poisson after a "volumetric cutting" step that removes erroneous alpha-blended depths at surface boundaries. — [Gaussian Surfels](https://arxiv.org/html/2404.17774)
- **Gaussian Opacity Fields** (Yu et al., arXiv 2404.10772): "unlike projection-based volume rendering, our method leverages an explicit ray-Gaussian intersection to determine a Gaussian's contribution during volume rendering"; opacity of a 3D point is the minimum over training views; meshes via marching tetrahedra. It characterises 2DGS (TSDF) and SuGaR/Gaussian Surfels (Poisson) as struggling with fine geometry and backgrounds. QGS measures GOF at about half 2DGS's FPS (7.61 vs 15.34 on Mip-NeRF360). — [GOF](https://arxiv.org/html/2404.10772); [QGS](https://arxiv.org/html/2411.16392)
- **RaDe-GS** (Zhang et al., arXiv 2406.01467): defines the ray-Gaussian "intersection" as the point of maximum Gaussian value along the ray, `t* = v^T Sigma^-1 (x_c - o) / (v^T Sigma^-1 v)`; shows that under the local affine projection these points are co-planar, so per-splat depth is an affine function of pixel offset, `d = p_hat (u_c - u_o)` with `p_hat` a constant 1x3 vector per splat, and can be "computed efficiently by rasterization". Claims efficiency "on par with the original 3D Gaussian Splats". Uses median depth. Criticises 2DGS: planar splats produce "blurry novel view rendering and noisy 3D shape" and it "sacrifices novel-view synthesis capability and training stability". — [RaDe-GS](https://arxiv.org/html/2406.01467)
- **3D Gaussian Ray Tracing (3DGRT)** (arXiv 2407.07090): evaluates each particle at the point of maximum response along the ray, `tau_max = argmax_tau rho(o + tau d)`; particles need not be Gaussian (generalised Gaussians of degree 2 reduce hit counts) and it cites 2DGS as one such generalisation; about 78 FPS versus 238 FPS for rasterisation on Mip-NeRF360 ("approximately three times slower"). — [3DGRT](https://arxiv.org/html/2407.07090)
- **3DGUT** (arXiv 2412.12507): replaces the EWA Jacobian linearisation with the unscented transform: project `2N+1` sigma points (7 for a 3D Gaussian) exactly through any camera model and re-estimate the 2D Gaussian; `alpha = 1.0, beta = 2.0, kappa = 0.0`. Evaluates the particle response in 3D as 3DGRT does, with sorting similar to StopThePop (Radl et al.), so the same model can be rasterised or ray-traced (secondary rays for reflection/refraction). Reports 265 FPS versus 347 FPS for 3DGS on Mip-NeRF360 (RTX 6000 Ada), with 3DGRT at 52 FPS. — [3DGUT](https://arxiv.org/html/2412.12507)
- **Quadratic Gaussian Splatting** (arXiv 2411.16392): replaces planar discs with quadric (paraboloid) surfels using geodesic-distance density; "the disk is only a first-order approximation of the surface, which often leads to overly smooth reconstruction results in 2DGS"; includes 2DGS as a special case; claims 33% lower geometric error than 2DGS on DTU; needs a tangent-plane-based tight bounding box to be usable. — [QGS](https://arxiv.org/html/2411.16392)
- **EGGS** (arXiv 2512.02932): mixes 2DGS and 3DGS rasterisation in one renderer to trade accuracy against speed (FPS in §5). — [EGGS](https://arxiv.org/html/2512.02932)
- **gsplat** ships `rasterization_2dgs(...)` with fixed `tile_size=16`, render modes RGB / D / ED / RGB+D / RGB+ED, `depth_mode` expected or median, and returns normals, depth-derived normals, distortion and median depth. — [gsplat docs](https://docs.gsplat.studio/main/apis/rasterization.html)
- **Viewers** listed by the official repo: an SIBR viewer build ("GS Monitor", Rong Liu, 2024/06/10); a Viser-based remote viewer (HwanHeo, 2024/06/05); the WebGL/Three.js viewer GaussianSplats3D, which "also supports 2DGS" (2024/07/20). SuperSplat (PlayCanvas) is listed under community resources without an explicit statement of 2DGS support. A ray-tracing implementation on surfels, `diff-surfel-tracing`, is also listed. — [2DGS README](https://github.com/hbb1/2d-gaussian-splatting/blob/main/README.md)

### Inferences
- For exactly flat authored discs the "which intersection" debate collapses: the maximum-response point of a zero-thickness Gaussian along a ray is the ray-plane hit, so 2DGS, GOF/3DGRT-style evaluation and RaDe-GS all agree on depth. They differ only in how the footprint is evaluated (exact projective in 2DGS versus affine in RaDe-GS).
- RaDe-GS's criticisms of 2DGS (blur, training instability, degenerate representations) are about fitting photos with planar primitives and do not transfer to authored surfel models.
- 3DGUT is the main alternative for the "EWA distorts large splats" weakness. It keeps a 2D conic and the 32-byte record but is still a Gaussian approximation of a projectively distorted footprint. For surfels the 2DGS intersection is exact and needs no sigma points, so 2DGS is the better fit; UT matters if the renderer must later support volumetric (non-flat) Gaussians or non-pinhole cameras.
- QGS's curved surfels would let fewer, larger authored splats follow curved surfaces, but at about half 2DGS's measured speed; not attractive for a performance-first renderer now.
- 3DGRT/3DGUT show the route to reflections and shadows via secondary rays on the same asset; Apple-silicon ray-tracing support for this was not researched.

### Gaps
- How GaussianSplats3D and SuperSplat actually render 2DGS files (true ray-splat intersection versus treating them as flat 3D Gaussians under EWA) was not verified from their source.
- gsplat's internal constants for its 2DGS low-pass filter and bounding box were not read (the forward-kernel file path guessed was wrong); only the documentation was checked.
- Gaussian Surfels' per-pixel depth formulation was not extracted in detail.
- "Hardware-Rasterized Ray-Based Gaussian Splatting" (arXiv 2503.18682) was fetched but only skimmed; it targets GOF-style ray-based 3D Gaussians via Vulkan and does not compare against 2DGS in the text examined.

---

## 8. Concretely, which ideas could be implemented in the described renderer, how, with what benefit and risk?

### Takeaway
Three ideas transfer directly to a Metal compute pipeline for authored opaque surfels, in increasing cost: (A) per-splat plane depth + normal G-buffer on top of the existing conic; (B) the exact perspective bounding box; (C) the full ray-splat intersection replacing the EWA conic, with the screen-space low-pass floor. Everything in §6 stays out of the frame loop. This whole section is engineering inference built on the cited mechanics above.

### Cited Findings
- The mechanics being recombined are all cited above: the `T` matrix and per-pixel cross product ([forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)); the low-pass floor with sigma = sqrt(2)/2 ([Paper §4.2](https://arxiv.org/html/2403.17888)); the depth/normal accumulators ([Paper Appendix B](https://arxiv.org/html/2403.17888)); the closed-form box ([forward.cu](https://github.com/hbb1/diff-surfel-rasterization/blob/main/cuda_rasterizer/forward.cu)); the 0.4-0.6x third-party speed ratio ([EGGS](https://arxiv.org/html/2512.02932)); the hybrid-rasteriser precedent ([EGGS](https://arxiv.org/html/2512.02932)); planar rasterised depth ([RaDe-GS](https://arxiv.org/html/2406.01467)).
- The paper's own affine-vs-exact ablation says the affine version "already yields promising results" and that the gain from the exact intersection is "more accurate depth map generation under perspective projection". — [Paper Appendix C](https://arxiv.org/html/2403.17888)

### Inferences

**A. Depth + normal G-buffer without changing the footprint maths (lowest risk, highest game-engine value)**
- Stage changes: projection kernel additionally emits, per splat, the plane's inverse-depth coefficients `(A, B, C)` such that `1/z = A*x + B*y + C` in pixel coordinates, and an encoded view- or world-space normal. Blend kernel reads them and writes depth and normal for the splat that carries transmittance through 0.5 (median rule), optionally also alpha-weighted means.
- Record: 32 -> about 48 bytes (3 floats + 2-4 bytes normal), or keep the 32-byte record and put the extra 16 bytes in a parallel buffer touched only by the pixels that need them (the median splat), which keeps the hot loop's memory traffic unchanged.
- Benefit: lighting, shadows, SSAO, fog, mesh compositing. Depth is perspective-exact for flat splats even though colour footprints are still affine-approximate.
- Cost/risk: small. One extra reciprocal per pixel (not per splat). Footprint distortion and popping remain. Median depth shows disc-shaped steps at silhouettes; mean depth smears across them; pick per use (median for lighting, mean for soft effects).

**B. Exact perspective bounding box (small, independent win)**
- Stage changes: projection kernel computes `M = pix * Proj * [a b p]` and the `compute_aabb` closed form, uses the rectangle `p +/- h` (not the square) for culling and tile assignment, with `cutoff^2 = 8` to match r = 2 or the opacity-aware cutoff `9 + 2 ln(opacity)` rescaled to the renderer's convention.
- Benefit: correct, tighter tile lists for large and grazing splats; fewer wasted splat-pixel tests; prerequisite for C.
- Cost/risk: negligible per-splat cost. Must guard `d <= 0` (splat crosses the camera plane) by culling, clamping to the full screen, or clipping; this case is common for ground-plane discs near a game camera.

**C. Full ray-splat intersection replacing the EWA conic (fixes the stated distortion weakness)**
- Stage changes: projection kernel stores the normalised 3x3 `M` (8 floats, includes the 2D centre) instead of centre + 3 conic terms; blend kernel replaces the conic evaluation with `k, l, cross, divide`, then `r^2 = min(0.5*(u^2+v^2), |pixel - centre|^2)` (or fold sqrt(2) into the tangents). The +0.3 px dilation is removed and replaced by the low-pass floor. Sort and tile-split stages are untouched. Depth comes free as `z_c * (u*Tw.x + v*Tw.y + 1)`.
- Record: about 40 bytes for colour only, about 48 with depth scale and normal.
- Benefit: exact disc shapes at any size and angle, no affine skew on large foreground or grazing discs, exact depth, no thin-ellipsoid numerical issues (no 3D covariance inversion at all), and authored surfels are rendered as what they are.
- Cost/risk: the frame-time-critical blend loop gets a bigger record and roughly 3-4x pre-`exp` arithmetic plus a divide. Third-party CUDA numbers suggest 0.4-0.6x of 3DGS frame rate for the unoptimised reference, but that includes the square box, 72-byte fetches and always-on auxiliary outputs; a tuned version should lose less. On a 13-19 ms budget this is the main risk and must be measured on Apple GPUs. 32-bit floats are likely required for `M`.
- Mitigation, hybrid per-splat path (EGGS precedent): tag each projected splat as "affine is fine" (small screen radius and not grazing) or "needs exact". Most distant splats take the existing 32-byte conic path; only large or grazing ones pay for the intersection. Costs a branch and two record layouts or a flag bit.
- Behaviour change to expect: with max-instead-of-convolve filtering, sub-pixel splats get a 1-pixel floor at full opacity. Distant dense regions may brighten or shimmer relative to today's dilation; consider an area-ratio opacity compensation or authored LODs.

**D. Free extras once the above exist**
- Back-face culling of surfels on closed authored surfaces in the projection kernel (the reference instead flips normals and draws both sides).
- Substitute centre depth when the low-pass branch wins (edge-on splats), per the reference's commented-out line.
- Per-pixel hit depth enables a later per-tile or per-pixel re-sort to reduce popping; 2DGS itself does not do this.
- Debug views (§6): alpha coverage, `1 - n . N` normal-consistency map, distortion heat-map, for validating procedural generators.

**Not worth implementing in the renderer**
- Depth-distortion and normal-consistency losses, densification, TSDF fusion (training/offline only).
- Quadric surfels and ray-traced particles, until the planar pipeline is fast and lit.

**Suggested order**: B (box) -> A (G-buffer with plane depth, enables lighting) -> C behind the hybrid flag for large/grazing splats -> evaluate whether to make C universal.

### Gaps
- No measurement of any of A-C on Metal or Apple silicon exists in the sources; all cost statements are extrapolated from CUDA results and operation counts.
- The interaction of the low-pass floor with the renderer's hard `r = 2` cutoff and opaque palettes (visible disc edges, minification brightness) is untested.
- Handling of splats that straddle the camera plane has no reference solution in the 2DGS code beyond per-pixel rejection.
