# Mip-Splatting: Alias-free 3D Gaussian Splatting (arXiv 2311.16493) — implementation notes for a real-time renderer of procedurally authored splats

Paper identity (confirmed): arXiv 2311.16493 is "Mip-Splatting: Alias-free 3D Gaussian Splatting" by Zehao Yu, Anpei Chen, Binbin Huang, Torsten Sattler, Andreas Geiger; single arXiv version v1, 27 Nov 2023 — [arXiv abs](https://arxiv.org/abs/2311.16493). The arXiv page lists no venue; the official repo states "CVPR 2024 Best Student Paper" and the BibTeX gives CVPR 2024, pp. 19447-19456 — [official README](https://github.com/autonomousvision/mip-splatting/blob/main/README.md).

Source labels used below: "paper" = [arXiv HTML](https://arxiv.org/html/2311.16493); "official code" = [autonomousvision/mip-splatting](https://github.com/autonomousvision/mip-splatting), read directly from the `main` branch on 2026-11-23.

Notation: Σ is a 3D covariance, Σ2D the projected 2x2 screen covariance in pixel² units, f focal length in pixels, d (or z) camera-space depth, T = d/f the world-space size of one pixel at that depth, ν = 1/T = f/d the sampling rate.

---

## 1. What exactly are the 3D smoothing filter and the 2D Mip filter (formulas, constants, difference from the 3DGS 0.3 px dilation, opacity compensation)?

### Takeaway
Both filters are "convolve the Gaussian with an isotropic Gaussian, then rescale the amplitude by sqrt(det(old)/det(new))" so that the integral is preserved; the 3D one adds a per-splat world-space variance of 0.2·(d_min/f)² (baked into the model), the 2D one adds 0.1 px² to the screen covariance at projection time. The only difference between the 2D Mip filter and the classic 3DGS dilation is (a) 0.1 instead of 0.3 and (b) the opacity multiplier sqrt(det Σ2D / det(Σ2D + sI)); the user's renderer currently does the classic uncompensated 0.3 dilation.

### Cited Findings

Original 3DGS dilation (what the user's renderer does today)
- Paper Eq. 5: G2D_k(x) = exp(−½ (x−p_k)ᵀ (Σ2D_k + sI)⁻¹ (x−p_k)), where s is "a scalar dilation hyperparameter", applied "To avoid degenerate cases where the projected 2D Gaussians are too small in screen space". No amplitude change. — [paper, Sec. 3.2](https://arxiv.org/html/2311.16493)
- Reference Inria rasteriser `main`: `cov[0][0] += 0.3f; cov[1][1] += 0.3f;` with no compensation. — [diff-gaussian-rasterization main forward.cu](https://github.com/graphdeco-inria/diff-gaussian-rasterization/blob/main/cuda_rasterizer/forward.cu)
- Paper's diagnosis: "dilation spreads radiance in a physically incorrect way across pixels"; "This leads to increased brightness and dilation artifacts" when zooming out; "zooming in causes erosion artifacts since the projected 2D Gaussians expand, yet dilation remains constant". — [paper, Sec. 3.2/4](https://arxiv.org/html/2311.16493)

2D Mip filter (render-time, per splat, in the projection step)
- Paper Eq. 10: G2D_k(x)_mip = sqrt(|Σ2D_k| / |Σ2D_k + sI|) · exp(−½ (x−p_k)ᵀ (Σ2D_k + sI)⁻¹ (x−p_k)), "where s is chosen to cover a single pixel in screen space." It "approximates the box filter of the physical imaging process, approximating a single pixel". — [paper, Sec. 5.2](https://arxiv.org/html/2311.16493)
- Constant: "We choose the variance of our 2D Mip filter as 0.1, approximating a single pixel" and "the variance of our 3D smoothing filter as 0.2, totaling 0.3 for a fair comparison with 3DGS". — [paper, Sec. 6.1](https://arxiv.org/html/2311.16493)
- Official code default: `self._kernel_size = 0.1`. — [arguments/__init__.py](https://github.com/autonomousvision/mip-splatting/blob/main/arguments/__init__.py)
- Official code, `computeCov2D` (exact, load-bearing):
  ```
  const float det_0 = max(1e-6, cov[0][0] * cov[1][1] - cov[0][1] * cov[0][1]);
  const float det_1 = max(1e-6, (cov[0][0] + kernel_size) * (cov[1][1] + kernel_size) - cov[0][1] * cov[0][1]);
  float coef = sqrt(det_0 / (det_1+1e-6) + 1e-6);
  if (det_0 <= 1e-6 || det_1 <= 1e-6){ coef = 0.0f; }
  cov[0][0] += kernel_size;
  cov[1][1] += kernel_size;
  ```
  and in `preprocessCUDA`: `conic_opacity[idx] = { conic.x, conic.y, conic.z, opacities[idx] * cov.w };` (cov.w is `coef`). So the compensation is folded into per-splat opacity once, at projection. — [mip-splatting forward.cu](https://github.com/autonomousvision/mip-splatting/blob/main/submodules/diff-gaussian-rasterization/cuda_rasterizer/forward.cu)
- The per-pixel blend loop is unchanged from 3DGS: `float alpha = min(0.99f, con_o.w * exp(power)); if (alpha < 1.0f / 255.0f) continue;` and stop when `test_T < 0.0001f`. Radius is still `ceil(3.f * sqrt(max(lambda1, lambda2)))` on the filtered covariance. — [mip-splatting forward.cu](https://github.com/autonomousvision/mip-splatting/blob/main/submodules/diff-gaussian-rasterization/cuda_rasterizer/forward.cu)

3D smoothing filter (computed in training, baked into the model afterwards)
- Paper Eq. 8-9: G_k(x)_reg = (G_k ⊗ G_low)(x) = sqrt(|Σ_k| / |Σ_k + (s/ν̂_k)·I|) · exp(−½ (x−p_k)ᵀ (Σ_k + (s/ν̂_k)·I)⁻¹ (x−p_k)); "s is a scalar hyperparameter to control the size of the filter". Motivation: "the highest frequency of a reconstructed 3D scene is limited by the sampling rate defined by the training views". — [paper, Sec. 5.1](https://arxiv.org/html/2311.16493)
- Official code: per-splat filter standard deviation in world units is `filter_3D = distance / focal_length * (0.2 ** 0.5)` (comments: `#TODO remove hard coded value`, `#TODO box to gaussian transform`). — [scene/gaussian_model.py, compute_3D_filter](https://github.com/autonomousvision/mip-splatting/blob/main/scene/gaussian_model.py)
- Applied to scales per axis (works because the added covariance is isotropic, so it commutes with the splat's rotation): `scales = sqrt(square(scales) + square(filter_3D))`. — [gaussian_model.py, get_scaling_with_3D_filter](https://github.com/autonomousvision/mip-splatting/blob/main/scene/gaussian_model.py)
- Applied to opacity: `det1 = prod(scales²)`, `det2 = prod(scales² + filter_3D²)`, `coef = sqrt(det1 / det2)`, `opacity * coef`. — [gaussian_model.py, get_opacity_with_3D_filter](https://github.com/autonomousvision/mip-splatting/blob/main/scene/gaussian_model.py)
- After training it "becomes an intrinsic part of the 3D representation, remaining constant post-training"; "the 3D smoothing filter can be fused with the Gaussian primitives per Eq. 9, thereby eliminating any additional overhead during rendering." The repo ships `create_fused_ply.py` / `save_fused_ply`, which writes the filtered scale and filtered opacity into an ordinary 3DGS PLY. — [paper, Sec. 5.1/6.4](https://arxiv.org/html/2311.16493); [README](https://github.com/autonomousvision/mip-splatting/blob/main/README.md); [gaussian_model.py](https://github.com/autonomousvision/mip-splatting/blob/main/scene/gaussian_model.py)

Relation to the classic EWA filter
- "The EWA paper even advocates for an identity covariance matrix, effectively occupying a 3x3 pixel region on the screen"; EWA's filter size "is chosen empirically"; "the EWA filter's role is to limit the frequency signal's bandwidth", but "this approach leads to overly smooth results when zooming out". The Mip filter instead targets "an exact approximation of a single pixel". — [paper, Sec. 5.2](https://arxiv.org/html/2311.16493)
- The paper's "3DGS + EWA" baseline is, as far as the formula goes, the same normalised convolution with a bigger kernel; the Inria codebase later added this exact thing as `--antialiasing`, with `h_var = 0.3f` and `h_convolution_scaling = sqrt(max(0.000025f, det_cov / det_cov_plus_h_cov))` multiplied into opacity, and its README calls it "the EWA Filter from Mip Splatting ... disabled by default". — [Inria rasteriser dr_aa branch forward.cu](https://github.com/graphdeco-inria/diff-gaussian-rasterization/blob/dr_aa/cuda_rasterizer/forward.cu); [Inria gaussian-splatting README](https://github.com/graphdeco-inria/gaussian-splatting/blob/main/README.md)

### Inferences
- Why sqrt(det ratio) is the right factor: a 2D Gaussian with peak amplitude o and covariance Σ integrates to o·2π·sqrt(det Σ). Dilating Σ to Σ+sI without touching o multiplies the integrated opacity by sqrt(det(Σ+sI)/det Σ); multiplying o by sqrt(det Σ/det(Σ+sI)) restores it. For an isotropic splat with screen variance σ² the factor is σ²/(σ²+s): 0.97 at σ=3 px (s=0.1), 0.5 at σ²=s, and it falls as σ² for sub-pixel splats. Without compensation (the user's current path) a splat with σ²=0.01 px² dilated by 0.3 carries 31x too much integrated alpha, which is the zoom-out brightening/fattening the user describes.
- The variance of a unit-width box (one pixel) is 1/12 ≈ 0.083 px², so 0.1 is close to the moment-matched Gaussian for a pixel box; 0.3 corresponds to a filter about 1.9 px wide in the box-equivalent sense. This is my own arithmetic, not a statement in the paper; the code comment `#TODO box to gaussian transform` suggests the authors did not derive the constants rigorously.
- Paper Eq. 9 writes the added covariance as (s/ν̂_k)·I, but the code adds a variance of 0.2·(d/f)² = 0.2/ν̂². The code is the dimensionally consistent version (variance scales with the square of the pixel footprint); treat the code as authoritative.
- Projected to the nearest training camera, the 3D filter contributes about 0.2 px² and the 2D filter 0.1 px², summing to the classic 0.3 px² — but only at the closest training distance. At any other distance the 3D part scales with (d_min/d)², while the 2D part stays 0.1 px². That is the whole trick: the "world-anchored" part of the blur zooms with the scene, the "pixel-anchored" part does not.
- Expressed in the user's kernel form (alpha = opacity · exp(−r²) with the conic built from the dilated covariance), the change is a single multiply of opacity by `sqrt(max(det0,eps)/det1)` in the projection kernel, plus changing the constant 0.3 to a tunable value.

### Gaps
- The paper does not give a numeric value for the 3DGS dilation s (0.3 comes from the Inria code), and neither paper nor code derives 0.1/0.2; they are empirical and chosen to sum to 0.3.
- I did not read the backward pass; irrelevant for a renderer.

---

## 2. How is the per-Gaussian maximal sampling rate computed in training, and what is the equivalent for procedurally authored splats with no training cameras?

### Takeaway
In training it is simply "the smallest camera-space depth at which any training camera sees the splat, divided by the largest focal length": T_k = z_min,k / f_max, recomputed every 100 iterations. For authored models there is no shrinkage bias to correct, so the direct analogue is an authoring-time minimum splat size derived from the closest intended viewing distance; computing it per frame from the live camera collapses into an ordinary screen-space filter and gives nothing beyond the 2D filter (inference).

### Cited Findings
- Paper Eq. 6: sampling interval T̂ = 1/ν̂ = d/f. Eq. 7: ν̂_k = max over cameras n=1..N of 1_n(p_k) · f_n / d_n, where 1_n is true if the Gaussian centre falls inside camera n's frustum. "a primitive smaller than 2T̂ may result in aliasing artifacts during the splatting process". The filter guarantees a Gaussian's frequency "does not exceed half of its maximal sampling rate for at least one camera". — [paper, Sec. 3.1/5.1](https://arxiv.org/html/2311.16493)
- Official code, `compute_3D_filter` (`@torch.no_grad()`): for each training camera, transform centres to camera space; valid if `z > 0.2` and the projected pixel lies within the image extended by 15% on each side (`x >= -0.15 * image_width`, `x <= image_width * 1.15`, same for y); `distance[valid] = min(distance[valid], z[valid])` (camera-space z, not Euclidean distance — the Euclidean line is commented out); `focal_length` = the maximum `focal_x` over all cameras ("we should use the focal length of the highest resolution camera"); splats seen by no camera get `distance[valid_points].max()`; finally `filter_3D = distance / focal_length * (0.2 ** 0.5)`. — [scene/gaussian_model.py](https://github.com/autonomousvision/mip-splatting/blob/main/scene/gaussian_model.py)
- Recompute schedule: "For efficiency, we recompute the sampling rate of each 3D Gaussian every m=100 iterations." In code: once at start, after each densification, and `if iteration % 100 == 0 and iteration > opt.densify_until_iter`. — [paper, Sec. 6.1](https://arxiv.org/html/2311.16493); [train.py](https://github.com/autonomousvision/mip-splatting/blob/main/train.py)
- Why it exists at all: in 3DGS "the scale of the 3D Gaussian is not properly constrained"; "due to its implicit shrinkage bias, 3DGS indeed systematically underestimates the scale parameter" (the optimiser relies on the 0.3 px dilation to fill space, so the stored Gaussians are thinner than the surface they represent); on zoom-in "the rendered image exhibits high-frequency artifacts, rendering object structures thinner than they actually appear". — [paper, Sec. 4](https://arxiv.org/html/2311.16493)
- The paper stresses the 3D filter size is "fully determined by the training images not the images to be rendered", and that the rate "depends solely on the camera poses and intrinsics" (a precomputed data structure for it is named as future work). — [paper, Sec. 5.2/6.4](https://arxiv.org/html/2311.16493)

### Inferences (training-only vs usable for authored models)
- TRAINING-ONLY as published: the sampling-rate computation needs training cameras, and the problem it solves (optimiser-induced shrinkage that the dilation hid) does not exist for programmatically authored splats — the author chose the scales deliberately, and they are already "true" sizes.
- Authoring-time analogue (cheap, plausible): pick the closest intended viewing distance d_min and the largest focal length in pixels f_max (for the user's 3024-px-wide target, f_max = 1512 / tan(hfov/2)). Then T = d_min / f_max is the world size of a pixel at closest approach, and the Mip-Splatting floor is: add variance 0.2·T² to every axis and scale opacity by sqrt(∏s_i² / ∏(s_i² + 0.2T²)). In practice this is just a lint rule, "no splat detail finer than about half a pixel at the closest view", applied per object (d_min can differ per asset or per splat, e.g. distance from a walkable region). It band-limits the asset; it does not do anything a competent generator cannot do directly by choosing splat sizes.
- Hazard for surface-aligned disc splats: the 3D opacity factor uses all three scales. A flat disc has s_3 ≈ 0, so det1 ≈ 0 and the compensated opacity collapses to ~0 (and the disc gains thickness sqrt(0.2)·T). The paper's models are volumetric blobs, so it never addresses this. If an authoring-time floor is wanted for discs, apply it in the disc plane only (2 in-plane scales, 2D determinant ratio) and leave the normal axis alone. This is my own analysis, not from any source.
- Per-frame analogue (not useful): setting filter_3D = sqrt(0.2)·z/f from the current camera makes the projected extra variance ≈ 0.2 px² for every splat regardless of depth, i.e. it is the same as raising the 2D kernel from 0.1 to 0.3 with compensation (gsplat's "antialiased" mode / the paper's "3DGS + EWA" baseline). The paper's own position is that the 3D filter must be independent of the render camera. So: do the 2D filter per frame; do the 3D floor at authoring time or not at all.
- What authored models need instead for the zoom-out end is the opposite of the 3D filter: a maximum useful sampling rate, i.e. LOD (see section 5). Mip-Splatting has no mechanism that reduces splat count.

### Gaps
- No source discusses Mip-Splatting for procedurally generated or surface-aligned (2D/disc) splats; the disc-opacity collapse above is unverified by experiment.
- The official code comment `#TODO consider focal length and image width` indicates the per-camera focal handling is approximate (single global max focal).

---

## 3. What does it cost at render time? Does it change the rasteriser or only projection?

### Takeaway
Only the projection step changes: one extra 2x2 determinant, a divide, a sqrt and a multiply per visible splat, plus a different dilation constant. The 3D filter is baked into scale/opacity so costs nothing. The per-pixel blend loop, sort and tile binning are untouched; smaller dilation (0.1 vs 0.3) slightly shrinks footprints.

### Cited Findings
- "the sampling rate computation is the only prerequisite during training"; the 3D filter "can be fused with the Gaussian primitives per Eq. 9, thereby eliminating any additional overhead during rendering." Training has "a slight increase in training overhead" (the PyTorch sampling-rate pass). — [paper, Sec. 6.4](https://arxiv.org/html/2311.16493)
- In the official rasteriser the 2D filter lives entirely in `computeCov2D`/`preprocessCUDA` (per splat); the render loop differs from 3DGS only by a training-time sub-pixel offset option. — [mip-splatting forward.cu](https://github.com/autonomousvision/mip-splatting/blob/main/submodules/diff-gaussian-rasterization/cuda_rasterizer/forward.cu)
- gsplat implements it the same way: `add_blur(eps2d, covar, compensation)` computes `compensation = sqrtf(max(MIN_COMPENSATION * MIN_COMPENSATION, det_orig / det_blur))` during projection, with `MIN_COMPENSATION 0.005f`; `calc_compensations=(rasterize_mode == "antialiased")`. — [gsplat Utils.cuh](https://github.com/nerfstudio-project/gsplat/blob/main/gsplat/cuda/include/Utils.cuh); [gsplat Common.h](https://github.com/nerfstudio-project/gsplat/blob/main/gsplat/cuda/include/Common.h); [gsplat rendering.py](https://github.com/nerfstudio-project/gsplat/blob/main/gsplat/rendering.py)
- PlayCanvas measured the cost of carrying a per-splat "antialiased or not" flag in mixed scenes at about +1.7% GPU frame time with GPU sorting; scenes of one kind use the same shaders as before. — [playcanvas/engine PR #9921](https://github.com/playcanvas/engine/pull/9921)
- The paper reports no render FPS numbers for Mip-Splatting vs 3DGS (none found in the main text or supplement sections I read). — [paper](https://arxiv.org/html/2311.16493)

### Inferences
- For the user's pipeline (projection in a compute kernel per camera move), expected added cost is negligible against 13-19 ms: a handful of ALU ops per splat in a pass that already does a 3x3 matrix product.
- Possible speed gain when zoomed out: after compensation, many sub-pixel splats have peak alpha below the 1/255 blend threshold and could be culled at projection, shortening tile lists exactly where the renderer is slowest. Risk: thousands of individually sub-threshold splats can still sum to visible coverage, so culling them darkens/thins distant surfaces; gsplat instead clamps the factor from below (0.005). Treat any such cull as a tunable, not a free win.
- With the user's cut-off at r = 2 (assuming r² = ½·dᵀΣ⁻¹d, i.e. about 2.83σ), a minimum variance of 0.1 px² gives a minimum footprint radius of about 0.89 px, still larger than a pixel's half-diagonal (0.707 px), so every splat still touches at least one pixel centre. If the convention is instead r = 2σ, the radius is 0.63 px and tiny splats can fall between pixel centres and flicker; in that case keep the kernel at ≥ 0.13 px² or widen the cut-off for small splats. (Arithmetic of mine; depends on the renderer's exact convention.)

### Gaps
- No published GPU timing isolates the compensation cost; "negligible" is inferred from the code.

---

## 4. What artefacts does it fix, and what are its documented limitations?

### Takeaway
The 2D Mip filter fixes zoom-out brightening/dilation and most (not all) aliasing; the 3D filter fixes zoom-in erosion and high-frequency "thin structure" artefacts that come from trained models being too small. It is a prefilter, not supersampling: the paper itself admits the Gaussian-for-box approximation is worst for sub-pixel Gaussians, and follow-ups criticise it for over-smoothing and for not removing aliasing from very small splats. It does nothing for popping or for splat count.

### Cited Findings
- Abstract: 3DGS shows "strong artifacts ... when changing the sampling rate" (focal length or camera distance), attributed to missing 3D frequency constraints and the 2D dilation filter. — [arXiv abs](https://arxiv.org/abs/2311.16493)
- Ablation, zoom-in (trained at 1x, tested 1x-8x, Mip-NeRF 360, PSNR avg): Mip-Splatting 27.37; without 3D smoothing 26.93; without 2D Mip 27.23; 3DGS 23.25; 3DGS + EWA 25.43. "Omitting the 3D smoothing filter results in high-frequency artifacts when rendering higher resolution image". — [paper supplement, Table 5](https://arxiv.org/html/2311.16493)
- Ablation, zoom-out (Blender, PSNR avg): Mip-Splatting 31.97; without 3D smoothing 31.90; without 2D Mip 30.76; 3DGS 24.84; 3DGS − Dilation 30.58; 3DGS + EWA 29.40. "Removing the 2D Mip filter results in a notable decline in performance, validating its critical role in anti-aliasing." "Without the 3D smoothing filter, it still produces alias-free rendering as the 3D filter aims at addressing the high-frequency artifacts when zooming in." Removing dilation entirely: "the dilation effects are eliminated ... However, it also results in aliasing artifacts due to a lack of anti-aliasing." — [paper supplement, Table 6 / Sec. 8.2](https://arxiv.org/html/2311.16493)
- EWA with a big kernel: "resulting in oversmoothed images, which becomes particularly apparent at lower resolutions"; Figure 9 notes "high-frequency artifacts of 3DGS + EWA" on zoom-in. — [paper, Sec. 6.2 / Fig. 9](https://arxiv.org/html/2311.16493)
- Without either filter, training produced "an excessive generation of small Gaussian primitives" and an "out of memory error even on an A100 GPU with 40GB memory" (training-side effect). — [paper supplement, Sec. 8.1](https://arxiv.org/html/2311.16493)
- Documented limitations: "Our method employs a Gaussian filter as an approximation to a box filter for efficiency. However, this approximation introduces errors, particularly when the Gaussian is small in screen space." Plus the training overhead. — [paper, Sec. 6.4](https://arxiv.org/html/2311.16493)
- External critique (Analytic-Splatting): Mip-Splatting "is limited in capturing details and synthesizes over-smoothing results"; prefiltering "will introduce a large gap when the Gaussian signal g mainly consists of high-frequency components". — [Analytic-Splatting, arXiv 2403.11056v2](https://arxiv.org/html/2403.11056v2)
- Mismatch hazard documented by engine maintainers: applying the compensation to models trained without it loses coverage. godotGS: "Sub-pixel splats keep about 1/30 of the energy a vanilla-trained scan expects", and on classic-trained Mip-NeRF 360 scans the unconditional rescale "explains about 85–100 % of the coverage loss" (visible holes). GaussianSplats3D: the option "will only work correctly for models that were trained using a process that utilizes this compensation calculation". PlayCanvas: splats "trained without it must not get it". — [godotGS issue #1173](https://github.com/klausi3D/godotGS/issues/1173); [GaussianSplats3D README](https://github.com/mkkellogg/GaussianSplats3D/blob/main/README.md); [PlayCanvas PR #9921](https://github.com/playcanvas/engine/pull/9921)

### Inferences
- Mapping onto the user's known weaknesses:
  - "Too fat / too bright when zoomed out" — directly fixed by the opacity compensation (and reduced further by 0.3 → 0.1).
  - "Shimmer when zoomed out" — partly fixed: sub-pixel splats now contribute proportionally to their area instead of at full opacity, so pixel-to-pixel variance drops a lot. It is still one point sample per pixel of a ≥0.1 px² Gaussian, so residual shimmer remains with a 0.1 kernel; a 0.3 compensated kernel (gsplat convention) is blurrier but more temporally stable.
  - "Too thin when zoomed in" — in trained models this is the shrinkage bias, fixed by the 3D filter. In authored models the splats have their intended size; any "thin" look is an authoring issue (gaps between splats that the 0.3 px dilation used to paper over at normal distance). The 3D filter is not the right tool; correct splat spacing/size at authoring time is.
  - Popping and LOD — untouched by this paper.
- The "trained-with vs trained-without" hazard does not apply literally to authored models (nothing was trained), but its cause does: compensated sub-pixel splats are semi-transparent, and alpha-blending N uncorrelated fragments each covering a small fraction gives 1 − ∏(1 − a_i) ≈ 1 − exp(−Σa_i), not min(1, Σa_i). A single-layer surface of just-touching opaque discs therefore becomes noticeably see-through when minified (about 63% opaque at unit total coverage); trained models compensate by learning redundancy, authored models will not. Expect distant authored surfaces to go translucent and show what is behind them unless the generator overlaps splats generously or a LOD scheme replaces many small splats with fewer large opaque ones. This is my own analysis; it is consistent with the godotGS hole reports but no source states it for authored models.
- The current uncompensated +0.3 dilation is, perversely, what keeps distant thin-layer surfaces opaque today; switching to compensation will trade brightening/fattening for possible translucency. This should be A/B tested on the pixel-art and disc models rather than assumed to be an improvement.

### Gaps
- No quantitative study of temporal stability (shimmer under camera motion) for Mip-Splatting was found; the paper's metrics are per-image PSNR/SSIM/LPIPS.
- The translucency-of-minified-surfaces effect is inferred, not measured.

---

## 5. Follow-up and related work; what real-time viewers and engines actually implement

### Takeaway
In practice the whole ecosystem has adopted only the cheap half: a per-splat opacity compensation at projection time, usually with the 0.3 kernel (gsplat/Inria convention) rather than Mip-Splatting's 0.1, gated by a per-asset flag because it only looks right on models made for it. Better antialiasing (analytic pixel integration) costs per-pixel work; removing sub-pixel splats altogether needs LOD structures (Multi-Scale 3DGS, Hierarchical 3DGS, Octree-GS), which is the family that actually addresses the user's "millions of sub-pixel splats" problem.

### Cited Findings

Renderers / libraries
- gsplat: `rasterize_mode` ∈ {"classic", "antialiased"}, default "classic"; `eps2d` default 0.3. Docs: antialiased mode applies "a view-dependent compensation factor ρ = sqrt(Det(Σ)/Det(Σ + εI)) to Gaussian opacities ... as proposed in the paper Mip-Splatting". No 3D filter. — [gsplat rendering.py](https://github.com/nerfstudio-project/gsplat/blob/main/gsplat/rendering.py)
- Inria 3DGS: `--antialiasing` flag for train/render, off by default, `h_var = 0.3f` with opacity scaling; SIBR viewer has a toggle that "you should enable ... when viewing a scene trained using --antialiasing". — [Inria README](https://github.com/graphdeco-inria/gaussian-splatting/blob/main/README.md); [dr_aa forward.cu](https://github.com/graphdeco-inria/diff-gaussian-rasterization/blob/dr_aa/cuda_rasterizer/forward.cu)
- Convention split: Mip-Splatting reference uses 2D variance 0.1, gsplat keeps 0.3; godotGS concluded "the epsilon therefore needs to be configurable per convention". — [godotGS issue #1173](https://github.com/klausi3D/godotGS/issues/1173)
- GaussianSplats3D (three.js): `antialiased` option (default false) and `kernel2DSize` ("A constant added to the size of the 2D screen-space gaussian kernel ... Default value is 0.3"). The Mip-Splatting authors' own online viewer is a fork of this viewer and loads fused PLYs. — [GaussianSplats3D README](https://github.com/mkkellogg/GaussianSplats3D/blob/main/README.md); [Mip-Splatting viewer](https://niujinshuchong.github.io/mip-splatting-demo/)
- PlayCanvas engine (PR #9921, opened and merged 3 Nov 2026): compensation is now applied per resource, auto-detected from file metadata — PLY header comment `antialiased 1` (Postshot) or `SplatRenderMode: mip` (Brush, splat-transform), SOG `meta.json` model field, SPZ anti-aliased header flag; mixed scenes store a per-splat flag. — [playcanvas/engine PR #9921](https://github.com/playcanvas/engine/pull/9921)
- SPZ file format carries an antialiased flag (`SPZ_FLAG_ANTIALIASED = 0x01`), which godotGS now honours with default "classic". — [godotGS issue #1173](https://github.com/klausi3D/godotGS/issues/1173)

Analytic pixel integration
- Analytic-Splatting (Liang et al., ECCV 2024) replaces the point sample exp(−½ũᵀΛ⁻¹ũ) by an approximate integral over the pixel box. Gaussian CDF approximated by a conditioned logistic S(x) = 1 / (1 + exp(−1.6·x − 0.07·x³)), S_σ(x) = S(x/σ); 1D window integral ≈ S(u + ½) − S(u − ½). 2D: eigendecompose Σ2D (σ_i = sqrt(λ_i)), rotate the pixel offset into the eigenbasis ũ, and use I(u) ≈ 2π σ1σ2 · [S_σ1(ũx + ½) − S_σ1(ũx − ½)] · [S_σ2(ũy + ½) − S_σ2(ũy − ½)]; I replaces the Gaussian value in both colour and transmittance. — [Analytic-Splatting, arXiv 2403.11056v2](https://arxiv.org/html/2403.11056v2)
- Its cost/limits: it "introduces more root and exponential operations, which inevitably increases the computational burden"; frame rate about 10% lower than Mip-Splatting; rotating the integration window to the eigen-axes "inevitably introduces additional errors". Search-summary figure (benchmark not identified): avg PSNR 29.51 vs Mip-Splatting 29.12. — [Analytic-Splatting, arXiv 2403.11056v2](https://arxiv.org/html/2403.11056v2); [project page](https://lzhnb.github.io/project-pages/analytic-splatting/)

Multi-scale / LOD
- Multi-Scale 3DGS (Yan et al., CVPR 2024): keeps Gaussians at several scales; small Gaussians are pooled per voxel into enlarged ones ("Algorithm 1 Aggregate Small Gaussians") and at render time Gaussians whose pixel coverage is too small for the current resolution are filtered out; reports 13%–66% PSNR and 160%–2400% rendering-speed improvement at 4x–128x downscales on Mip-NeRF 360. — [arXiv 2311.17089](https://arxiv.org/pdf/2311.17089); [CVPR page](https://openaccess.thecvf.com/content/CVPR2024/html/Yan_Multi-Scale_3D_Gaussian_Splatting_for_Anti-Aliased_Rendering_CVPR_2024_paper.html); [code](https://github.com/JokerYan/MS-GS)
- Hierarchical 3D Gaussians (Kerbl et al., TOG 2024): a tree whose interior nodes are merged Gaussians; a cut is chosen by projected size ("granularity", e.g. 1 px target; evaluated at 3, 6, 15 px), with child attributes interpolated from the parent's for smooth transitions; BigCity at 6 px averages 56 FPS with 8.21 M Gaussians per frame, about 8% of leaves. — [arXiv 2406.12080](https://arxiv.org/html/2406.12080)
- Octree-GS (Ren et al., 2024): anchors on octree levels, LOD chosen per anchor from observation distance, cumulative across levels; built on Scaffold-GS neural anchors. A later paper criticises the distance-only level choice. — [Octree-GS project page](https://city-super.github.io/octree-gs/); [arXiv 2508.04965](https://arxiv.org/html/2508.04965v1)

### Inferences
- Render-time usability on never-trained models:
  - gsplat-style compensation: fully usable, projection-only.
  - Analytic-Splatting's integral: the forward formula is training-independent and usable on authored splats (it box-filters the true signal, which is exactly what authored content wants), but it moves work into the per-pixel loop: 4 exp + 4 divides per splat-pixel instead of 1 exp, and the splat record must carry eigenvectors and σ1, σ2 instead of a conic (the eigendecomposition can be done once per splat at projection). For a renderer whose frame time is dominated by the blend loop, a 10% hit quoted on CUDA could be larger on Metal; unmeasured.
  - Multi-Scale 3DGS's render-time filter ("skip splats whose coverage is too small, draw their pre-aggregated parent instead") and Hierarchical 3DGS's projected-size cut are both training-light in principle: for authored models the coarse levels can be generated analytically (moment-matched merge of children: weighted mean, covariance = weighted sum of child covariances plus spread of means) or regenerated procedurally at lower resolution — an authored model usually has a natural coarser version (lower-res pixel art, fewer discs per surface). Octree-GS depends on neural anchors/MLPs and is the least transferable.
- For the user's stated problems, LOD is the larger lever: Mip filtering makes 3 M sub-pixel splats look correct; LOD makes them not exist (speed and stability). The two compose: LOD picks splats that are ≥ ~1 px, the compensated filter handles the remainder.

### Gaps
- Unity (aras-p/UnityGaussianSplatting) and Unreal plugin behaviour could not be verified: the Unity shader path I tried returned 404 and the search surfaced no documentation of a compensation option there. Spark (sparkjsdev) README showed no matching keywords. Treat "Unity/Unreal" as unknown.
- Exact Multi-Scale 3DGS level counts/thresholds, Hierarchical 3DGS merge formulas and Octree-GS's level formula were not retrieved (search summaries only); read arXiv 2311.17089, 2406.12080, 2403.17898 before implementing.
- The Analytic-Splatting PSNR pair comes from a search summary and its benchmark was not identified.
- Not researched here: popping fixes (per-pixel/per-tile sorting such as StopThePop); Mip-Splatting does not address popping.

---

## 6. Concretely, which ideas could go into the described Metal compute renderer, how, benefit, cost/risk?

### Takeaway
One change is clearly worth doing now: compensated low-pass in the projection kernel with a tunable kernel variance (start at 0.3 compensated, try 0.1). Everything else from this paper is either training-only (sampling-rate estimation) or reduces to an authoring rule; the remaining zoom-out problems (shimmer, cost, translucency of minified surfaces) point to LOD and possibly analytic/box integration rather than to more of Mip-Splatting.

### Cited Findings
- The compensation is a per-splat scalar computed at projection and multiplied into opacity; rasteriser unchanged. — [mip-splatting forward.cu](https://github.com/autonomousvision/mip-splatting/blob/main/submodules/diff-gaussian-rasterization/cuda_rasterizer/forward.cu); [gsplat Utils.cuh](https://github.com/nerfstudio-project/gsplat/blob/main/gsplat/cuda/include/Utils.cuh)
- Numerical guards used in the wild: Mip-Splatting `max(1e-6, det)` and coef = 0 if either det ≤ 1e-6; Inria `sqrt(max(0.000025f, ratio))` (floor 0.005); gsplat `MIN_COMPENSATION 0.005f`. — same sources; [Inria dr_aa forward.cu](https://github.com/graphdeco-inria/diff-gaussian-rasterization/blob/dr_aa/cuda_rasterizer/forward.cu)
- Engines converged on making it a per-asset switch with a configurable epsilon. — [PlayCanvas PR #9921](https://github.com/playcanvas/engine/pull/9921); [godotGS issue #1173](https://github.com/klausi3D/godotGS/issues/1173)
- The 3D filter is fused into scale and opacity offline, so a renderer needs no code to consume it. — [README](https://github.com/autonomousvision/mip-splatting/blob/main/README.md)

### Inferences (recommendations; all are my synthesis)

| Idea | Training-only? | Stage that changes | Expected benefit | Cost / risk |
|---|---|---|---|---|
| A. Opacity compensation `opacity *= sqrt(max(det0, eps) / det1)` after dilation | No — pure render-time | Projection/cull kernel only (already runs per camera move); splat record unchanged | Removes zoom-out brightening/fattening; large cut in sub-pixel shimmer; correct energy for thin lines in pixel-art models | ~5 ALU ops per splat, effectively free. Risk: distant single-layer surfaces turn translucent (see section 4); needs A/B on real assets. Flat disc viewed edge-on has det0 → 0 → opacity → 0, which is physically right (zero projected area) but makes silhouettes of thin sheets fade; clamp with a floor like 0.005 as gsplat/Inria do |
| B. Make the kernel variance a uniform (0.1 Mip-Splatting, 0.3 gsplat/Inria) | No | Projection kernel constant | 0.1: crisper, less "fat" up close; 0.3: more stable in motion. With compensation, larger kernels no longer brighten, so the choice becomes purely blur vs shimmer | 0.1 leaves more residual aliasing (single point sample per pixel) and smaller footprints may miss pixel centres depending on the cut-off convention (section 3) |
| C. Cull at projection when compensated peak alpha < 1/255 | No | Cull step | Shorter tile lists in zoomed-out views, where the renderer is slowest | Aggregate energy loss from many faint splats → darkening/holes; only safe alongside LOD or with a lower threshold |
| D. 3D smoothing filter from training cameras | YES, training-only | — | None for authored models (no shrinkage bias exists) | — |
| E. Authoring-time size floor from intended closest view (variance 0.2·(d_min/f_max)², in-plane only for discs, with matching opacity factor) | Authoring-time analogue | Model generator / asset validation, not the renderer | Guarantees no sub-pixel detail at the closest intended view; mild benefit, mostly a sanity rule | Blurs deliberately sharp pixel-art edges if applied blindly; the 3-axis opacity formula zeroes flat discs (use the 2D in-plane form) |
| F. Per-frame "3D filter" from the live camera | Not in paper | — | None beyond B (it is algebraically a 0.3 screen-space kernel) | — |
| G. Analytic pixel-box integration (Analytic-Splatting forward formula) | Trained in the paper, but the forward maths is render-time | Projection (emit eigenvectors + σ1, σ2) and the per-pixel blend loop (4 logistic evaluations instead of 1 exp) | True box-filtered edges for hard-edged pixel-art splats; better than any Gaussian kernel for sub-pixel splats | Per-pixel cost in the hottest loop (paper: ~10% lower FPS than Mip-Splatting on CUDA; unmeasured on Metal); larger splat record; extra approximation error for rotated ellipses; the user's r = 2 cut-off and exp(−r²) form would need reworking |
| H. LOD: projected-size cut over pre-merged coarse splats (Hierarchical 3DGS / Multi-Scale 3DGS style) | Papers train the coarse levels; for authored models coarse levels can be generated procedurally or by moment-matched merging | New authoring-time hierarchy build; cull/projection kernel selects the cut; sort and blend unchanged | Addresses the actual root of zoom-out shimmer and cost (millions of sub-pixel splats), and restores opacity of minified surfaces that idea A makes translucent | Largest engineering effort; LOD-switch popping unless transitions are interpolated; outside this paper's scope |

- Suggested order: A + B together (an afternoon, projection kernel only, toggleable for A/B) → evaluate translucency and residual shimmer on the disc and pixel-art models → if shimmer/translucency/cost at distance remain the main complaints, invest in H rather than G; consider G only if hard pixel-art edges still alias at near-1:1 scale.
- Implementation detail for A in an EWA kernel that currently does `cov.xx += 0.3; cov.yy += 0.3`: compute `det0 = a*c − b*b` before the add and `det1` after; `comp = sqrt(max(det0, 0) / det1)`, clamp to [0.005, 1]; store `opacity * comp` in the per-splat record the blend kernel already reads. Because the renderer does not saturate-clamp per splat differently, no blend-kernel change is needed. Keep the bounding radius computed from the dilated covariance.
- Asset semantics to decide up front (lesson from PlayCanvas/godotGS/SPZ): with compensation on, an authored opacity means "opacity of the true, undilated Gaussian"; assets tuned by eye under the old uncompensated 0.3 dilation will look thinner/dimmer at distance. Make it a per-asset or global flag with a recorded kernel size rather than a silent behaviour change.

### Gaps
- No measurements exist for any of these on the user's renderer; benefit/cost entries are reasoned from the cited code and papers, not benchmarked.
- No source evaluates Mip-Splatting-style filtering on non-photographic, hard-edged (pixel-art) splat content; whether a Gaussian prefilter or a box integral looks better there is an open, testable question.
