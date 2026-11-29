# StopThePop (arXiv 2402.00525): implementation notes for a real-time splat renderer

Paper confirmed: "StopThePop: Sorted Gaussian Splatting for View-Consistent Real-time Rendering", Radl, Steiner, Parger, Weinrauch, Kerbl, Steinberger; SIGGRAPH 2024 / ACM TOG 43(4), DOI 10.1145/3658187; arXiv v3 of 9 Oct 2024. — [arXiv abs](https://arxiv.org/abs/2402.00525)

Source shorthand used below:
- PAPER = [arXiv HTML v3](https://arxiv.org/html/2402.00525v3) (read in full, including appendices A–E).
- CODE = official rasteriser [r4dl/StopThePop-Rasterization](https://github.com/r4dl/StopThePop-Rasterization), commit d8cad09 (24 May 2024), read directly. Files: `cuda_rasterizer/forward.cu`, `cuda_rasterizer/auxiliary.h`, `cuda_rasterizer/stopthepop/stopthepop_common.cuh`, `cuda_rasterizer/stopthepop/hierarchical_render.cuh`.
- All paper timings: Full HD (1920x1080), NVIDIA RTX 4090, CUDA 11.8, camera paths interpolated between all COLMAP poses (30 frames per pose), averaged over 4 runs. — PAPER §4.3

Everything in the first five sections is render-time and works without retraining unless labelled TRAINING.

---

## 1. How is per-ray depth defined, and what must be stored per splat?

### Takeaway
Depth is the ray parameter `t_opt` at which the 3D Gaussian is maximal along the pixel's ray: `t_opt = d^T Σ^-1 (μ − o) / (d^T Σ^-1 d)`. It needs, per splat, the 6 unique coefficients of the world-space inverse 3D covariance plus the per-camera vector `Σ^-1(μ − o)` (9 floats; the code packs them into 3 × float4 = 48 bytes), and one normalised ray direction per evaluation point.

### Cited Findings
- 3DGS sorts by `t_i = μ_i^T v` (projection of the mean onto the view direction), which is independent of the ray. This places splats on shells whose relative order changes under camera rotation (not under translation) — that is the cause of popping. — [PAPER §2.1, §3.1, Fig. 2](https://arxiv.org/html/2402.00525v3)
- Definition (Eq. 4 / Eq. 11): for ray `r(t) = o + t d`, `t_opt = argmax_t G(r(t)) = d^T Σ^-1 (μ − o) / (d^T Σ^-1 d)`, derived by setting `dG/dt = 0`. — [PAPER §3.2, Appendix A](https://arxiv.org/html/2402.00525v3)
- `Σ^-1 = R S^-1 S^-1 R^T = R diag(s_x^-2, s_y^-2, s_z^-2) R^T`, so no matrix inversion is needed. — [PAPER Appendix A](https://arxiv.org/html/2402.00525v3)
- Stability: very flat Gaussians make `Σ^-1` huge. The paper bounds the entries of `S^-1` to `10^3`, "effectively thickening very thin Gaussians, with minimal impact on the computed depth". — [PAPER §3.2](https://arxiv.org/html/2402.00525v3)
- In the code this is `S = 1 / (scale_modifier * max(1e-3f, scale))`, i.e. a minimum scale of 1e-3 in scene units (so it is scene-unit dependent). — [CODE `computeInvCov3D`, stopthepop_common.cuh L13–41](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- `t_opt` is not a plane or any simple rasterisable primitive: for an isotropic Gaussian at `(0, μ_y)` seen from the origin, `t = cos(θ) μ_y`. It is a curved surface that changes with camera position, so it is evaluated per ray. — [PAPER §3.2, Fig. 3](https://arxiv.org/html/2402.00525v3)
- Per-splat data prepared in Preprocess: the 2D splat (`μ_2`, conic, opacity), SH colour evaluated with the camera-to-centre direction, `Σ^-1`, and the precomputed `Σ^-1(μ − o)` for the current camera, "packing the 6 unique coefficients of Σ^-1 with the precomputed vector for efficient loading". — [PAPER Appendix B.4](https://arxiv.org/html/2402.00525v3)
- Exact packing in code: `cov3D_invs[3*idx] = {inv00, inv01, inv02, 0}`, `[3*idx+1] = {inv11, inv12, inv22, 0}`, `[3*idx+2] = -inv * (cam_pos − mean3D)` (three float4, three floats unused). — [CODE forward.cu L208–220](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/forward.cu)
- Exact evaluation in code (`depthAlongRay`): `w = Σ^-1 d` (9 multiplies), `num = third · d`, `den = w · d`, `depth = num * rcp(max(0.00001f, den))`. About 12 multiplies, 8 adds and one reciprocal per evaluation. — [CODE stopthepop_common.cuh L44–55](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- The ray direction is built by unprojecting the pixel with the inverse view-projection matrix and normalising (`computeViewRay`). Constructing and normalising rays "can become a bottleneck"; the renderer stores the needed directions in shared memory (per 16x16 tile: one per 4x4 sub-tile and one per 2x2 sub-tile) and fetches them on demand. — [PAPER Appendix B.4](https://arxiv.org/html/2402.00525v3); [CODE `tail_and_mid_viewdir[4][4][5]`, hierarchical_render.cuh L290](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/hierarchical_render.cuh)
- Sort key for the tile pre-sort: when per-tile depth is used, the code stores `depth = max(0.0f, t_opt + 8.0f)` because a negative float would break the combined integer tile/float depth key (code comment: "depth may be negative depending on how the camera is positioned, which will destroy our sorting"). Keys are 64-bit (`uint64_t`): tile id in the high bits, 32-bit float depth in the low bits. — [CODE `duplicateWithKeys_extended`, stopthepop_common.cuh L324–445](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- The method still treats each Gaussian as a Dirac impulse at `t_opt`; overlap between Gaussians along the ray is ignored, and only the blend order changes — the 2D EWA splat shape is untouched. — [PAPER §3.1, §3.4, §5](https://arxiv.org/html/2402.00525v3)
- Benefit for depth output: using `t_opt` as per-splat depth lowered their COLMAP-point depth error from 0.552 to 0.388 on average (M360 outdoor 0.764 → 0.387; M360 indoor got slightly worse, 0.219 → 0.242). Note this compares separately trained models. — [PAPER Table 4](https://arxiv.org/html/2402.00525v3)

### Inferences
- For the target renderer, `Σ^-1` is camera-independent and can be computed once at model build time (24 bytes as 6 floats; could be half-float or folded into existing data). Only `Σ^-1(μ − o)` (3 floats) changes per camera move and can be produced in the existing project/cull pass. Alternatively store nothing extra per camera and compute `Σ^-1 μ` once (3 more static floats) plus a per-frame `Σ^-1 o` — but that is a per-splat product anyway, so computing `Σ^-1(μ − o)` in the cull pass is the simplest.
- The 1e-3 minimum scale is a scene-unit constant chosen for photo-reconstructed scenes. A programmatically built model with deliberately flat (surfel-like) splats should choose its own floor relative to model scale; for a truly flat splat `t_opt` degenerates to the ray/plane intersection, which is exactly the desired depth.
- The denominator clamp (1e-5) and the `+8` key bias are implementation patches, not part of the maths; a renderer with its own key format should handle negative `t_opt` (splat centre behind the ray origin's plane but still visible) explicitly.

### Gaps
- The paper does not report how often the `S^-1` clamp triggers, nor the numeric precision needed for `Σ^-1` (whether 16-bit floats would suffice was not tested).

---

## 2. How does hierarchical resorting work, what does each level buy, and what do the cheaper variants cost?

### Takeaway
A global tile/depth sort using a per-tile `t_opt` gives a nearly-sorted list per 16x16 tile; one render kernel then pushes splats through three cooperative sorted queues — 64 entries per 4x4-pixel sub-tile, 8 per 2x2, 4 per pixel — re-evaluating `t_opt` and culling at each level, giving an effective sort window of 25–72. A plain per-pixel k-buffer needs a window of 16–24 to hide most popping and costs 2.7–6.9x the 3DGS frame time; a full per-pixel sort costs 142–180x; the hierarchy gets closer to the full sort than window 24 at 0.92–1.47x.

### Cited Findings

**Level 0 — tile-wise global sort with per-tile depth**
- Replace the global depth in the combined tile/depth key with a per-tile `t_opt`. Using only this (no per-pixel resort) reduces sort error (`δ_max` 5.43 → 4.01, `δ_avg` 0.898 → 0.284 in the Fig. 5 view) but "clearly leads to artifacts along the tile borders". — [PAPER §3.3, Fig. 5](https://arxiv.org/html/2402.00525v3)
- Tile-depth adjustment: instead of the tile-centre ray, evaluate `t_opt` on the ray through `x̂`, the point inside the tile where the 2D Gaussian is maximal (already computed by tile culling, section 3). It is a one-sample approximation of `∫_X G_2(x) t_opt(x) dx`. Measured: `(δ_max, δ_avg)` improves from (1.553, 0.006) to (0.575, 0.003) on the Train view and from (3.917, 0.014) to (3.098, 0.006) on the Bonsai view. — [PAPER §3.4 "Tile-depth Adjustment"](https://arxiv.org/html/2402.00525v3)
- Cost of per-tile depth: Duplicate stage 0.283 ms → 0.437 ms; total 4.841 → 4.986 ms (config B vs A). — [PAPER Table 5](https://arxiv.org/html/2402.00525v3)
- The code exposes three global sort orders: view-space z, world-space distance to camera, and per-tile depth at either tile centre or max-contribution position (`PER_TILE_DEPTH_CENTER`, `PER_TILE_DEPTH_MAXPOS`). — [CODE `getPerTileDepthTargetPos`, stopthepop_common.cuh L309–322](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh); [repo README options](https://github.com/r4dl/StopThePop)

**Sort error metric**
- `δ`: per ray, whenever two consecutively blended Gaussians are out of order, accumulate their difference in `t_opt`; report max over pixels and average. — [PAPER §3.3](https://arxiv.org/html/2402.00525v3)

**Cheaper variant A — per-pixel k-buffer ("resorting window")**
- Algorithm: walk the tile list; for each loaded splat compute its per-pixel `t_opt` and insertion-sort it into a small window held in registers; when the window overflows, blend the entry with the smallest depth. This is a k-buffer without fragment merging and requires a nearly-sorted input. A window of "about 16 to 24" removes "the majority of visible popping artifacts"; with window 4 tile artefacts are still visible. — [PAPER §3.3, Fig. 4](https://arxiv.org/html/2402.00525v3)
- Table 1 (two views; the "time" row is normalised so 3DGS = 1.00, although labelled ms):

| | 3DGS | Full sort | Win 4 | Win 8 | Win 16 | Win 24 | Hierarchical |
|---|---|---|---|---|---|---|---|
| Train δ_max | 28.445 | 0 | 5.867 | 3.882 | 3.544 | 4.580 | 0.575 |
| Train δ_avg | 3.688 | 0 | 0.124 | 0.045 | 0.014 | 0.007 | 0.003 |
| Train time | 1.00 | 142.03 | 1.21 | 1.66 | 2.70 | 4.22 | 0.92 |
| Bonsai δ_max | 33.543 | 0 | 12.786 | 8.954 | 6.391 | 5.595 | 3.098 |
| Bonsai δ_avg | 3.786 | 0 | 0.265 | 0.110 | 0.039 | 0.019 | 0.006 |
| Bonsai time | 1.00 | 179.70 | 1.76 | 2.58 | 4.33 | 6.88 | 1.47 |

  — [PAPER Table 1](https://arxiv.org/html/2402.00525v3)
- `δ_max` can rise with a larger window because more Gaussians are fetched before termination. — [PAPER Table 1 caption](https://arxiv.org/html/2402.00525v3)
- The released code keeps this as sort mode "Per-Pixel K-Buffer" with window sizes {1,2,4,8,12,16,20,24}; the README states the hierarchical rasteriser "is both faster and more view-consistent compared to the naïve KBuffer method". The paper's per-scene quality tables include "Head 8"/"Head 16" k-buffer variants with and without per-tile depth. — [repo README](https://github.com/r4dl/StopThePop); [PAPER Appendix F](https://arxiv.org/html/2402.00525v3)

**Cheaper variant B — full per-pixel sort**
- Sort all Gaussians per ray by `t_opt`: removes all popping, but early ray termination cannot run before sorting, and even an optimised parallel per-ray sort on the 3DGS tile rasteriser is "more than 100x" slower (142x and 180x in Table 1). — [PAPER §3.2, Table 1](https://arxiv.org/html/2402.00525v3)

**The hierarchy (one render kernel, 16x16-pixel tile, 256 threads)**
- Three queues: a 4x4-pixel "tile-queue" of 64 entries managed by 16 threads (a half-warp); it feeds four 2x2-pixel queues of 8 entries (4 threads each); each of those feeds four per-pixel queues of 4 entries (1 thread, in registers). Per 16x16 tile: 16 4x4-queues and 64 2x2-queues in shared memory. Each queue entry is only (Gaussian id, `t_opt` at that level). — [PAPER §3.4 "Hierarchically Sorted Rendering", Fig. 7](https://arxiv.org/html/2402.00525v3)
- Shared-memory declarations in code: `tail_depths[4][4][64]`, `tail_ids[4][4][64]` (4x4 level, floats + ints), `mid_depths[4][4][4][MidSortWindow]`, `mid_ids[...]` (2x2 level), per-thread `head_depths[HEAD_WINDOW]` in registers. With defaults that is about 8 KB (4x4) + 4 KB (2x2) of shared memory per 16x16 tile, plus view directions. — [CODE hierarchical_render.cuh L266–290](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/hierarchical_render.cuh)
- Why one kernel: one kernel per level would need communication through slow global memory and would prevent early ray termination. — [PAPER §3.4](https://arxiv.org/html/2402.00525v3)
- 4x4 level, step by step: a full warp (32 threads = two adjacent 4x4 sub-tiles) loads a batch of 32 entries from the tile's list; each thread culls its entry against each of the two 4x4 sub-tiles (the tile-culling test of section 3 on a 4x4 rectangle) and computes `t_opt` on the sub-tile's ray; culled entries get `t_opt = ∞`; each half-warp sorts its 32 new entries with a Batcher merge sort and appends them to the back of its queue; the queue then holds two sorted runs (≤32 old, ≤32 new) which are merged; culled entries end up at the back and are dropped. — [PAPER §3.4](https://arxiv.org/html/2402.00525v3)
- Code details of that step: only conic/opacity and 2D mean are loaded for the cull; the three `Σ^-1` float4 are loaded only if at least one of the two halves survives; the 4x4 cull rectangle is `[min, min+3]` in pixel-centre coordinates and the test is `min(0.99, opacity * exp(−power)) < 1/255`. — [CODE hierarchical_render.cuh L690–775](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/hierarchical_render.cuh)
- 2x2 level: while the 4x4 queue holds more than 32 entries, batches of 16 are popped; each half-warp thread re-fetches the depth data for one Gaussian; each group of four threads pushes sub-batches of four into its 2x2 queue, using shuffles to broadcast data and recompute `t_opt` for the 2x2 ray; the four new entries are sorted by "three circular shuffles" plus counting smaller elements, then merged into the existing queue. — [PAPER §3.4, Appendix B.4](https://arxiv.org/html/2402.00525v3)
- Per-pixel level: once the 2x2 queue is filled, four entries are drawn; the four threads batch-load `μ_2`, conic, opacity and share them by shuffle; each thread evaluates its own `t_opt` and alpha; entries with alpha < 1/255 are discarded; survivors are insertion-sorted into the 4-entry per-pixel queue; only when that queue is full is its front element blended. — [PAPER §3.4](https://arxiv.org/html/2402.00525v3)
- Queues are push-driven to stay as full as possible; the pipeline has an initialise phase (fill to a minimum level, no merge, no blending), a steady state, and a drain phase. Queues can only be retired when all threads of the associated sub-tile are done. — [PAPER §3.4, Appendix B.4](https://arxiv.org/html/2402.00525v3)
- Effective sort window: 25 (4x4 queue drained to 17, plus 4 + 4) up to 72 (64 + 4 + 4). Because upper queues are shared between pixels, it can occasionally sort worse than a private window of 25. — [PAPER §3.4](https://arxiv.org/html/2402.00525v3)
- Size constraints: 4x4 queue must be `32n + 32`; 2x2 queue `4m + 4`; per-pixel arbitrary. Released code supports only 64 for 4x4, {8, 12, 20} for 2x2 and {4, 8, 16} for per-pixel. Chosen (64 / 8 / 4). — [PAPER §3.4](https://arxiv.org/html/2402.00525v3); [repo README](https://github.com/r4dl/StopThePop)
- Queue-size ablation, Render stage ms, same model (2x2 size / per-pixel size): 8/4 = 3.646; 8/8 = 4.000; 12/4 = 4.052; 12/8 = 4.364; 20/8 = 4.470; 20/16 = 8.549. Large per-pixel queues spill registers to local memory. — [PAPER Table 11](https://arxiv.org/html/2402.00525v3)
- Merge implementation: each thread holds one new element in a register, binary-searches the existing sorted array, and adds its own rank to get the final position; then the roles of the two arrays are swapped and the same search is run with non-strict comparison to place the old elements. All sorts are stable (needed so forward and backward passes agree). — [PAPER §3.5, Appendix B.4](https://arxiv.org/html/2402.00525v3)
- Code-size lesson: heavy specialisation and unrolling caused instruction-fetch stalls; less specialised code was faster despite "up to 15% more instructions". — [PAPER Appendix B.4](https://arxiv.org/html/2402.00525v3)
- Early termination in the released kernel is the 3DGS rule (`test_T < 0.0001f`), and alpha is clamped to 0.99. — [CODE hierarchical_render.cuh L500, L995](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/hierarchical_render.cuh)

**What the levels cost and buy**
- Render stage is 1.71x 3DGS on average of per-scene ratios (range 1.36x DrJohnson to 2.06x Bonsai); in absolute scene-average terms 2.134 ms → 3.599 ms. — [PAPER Table 5, Table 10](https://arxiv.org/html/2402.00525v3)
- Culling inside the kernel (4x4 sub-tile cull) is essential: without it Render is 5.967 ms instead of 3.599 ms (total 7.364 vs 4.986 ms). — [PAPER Table 5, config E](https://arxiv.org/html/2402.00525v3)
- Quality: the hierarchy "hardly diverges from fully sorted rendering" while running about 100x faster than the full sort and about 5x faster than a window-24 k-buffer. — [PAPER Fig. 4 caption](https://arxiv.org/html/2402.00525v3)
- Residual limitation: "resorting does not guarantee the right blend order, and thus could still lead to popping or flickering for very complex geometric relationships." — [PAPER §5](https://arxiv.org/html/2402.00525v3)

### Inferences
- The paper gives no per-level popping ablation (e.g. 4x4 only, or 4x4 + 2x2). The only quantified steps are: global depth → per-tile depth (δ_avg roughly 3x lower in Fig. 5), tile centre → max-contribution point (δ_avg about 2x lower), and k-buffer window sizes. The hierarchy's benefit over a private k-buffer is mostly cost sharing: 16 pixels share one 64-entry sort, so each pixel does only a 4-entry insertion sort.
- In the k-buffer rows of Table 1 the input list is presumably already per-tile-depth sorted (the text introduces the window right after per-tile depth), so a k-buffer on top of a plain global centre-depth sort would need a larger window than these rows suggest. The paper does not state this explicitly for Table 1.

### Gaps
- No isolated measurement of each hierarchy level's contribution to `δ` or to the flow-based popping metric.
- No timings on non-NVIDIA hardware; the design leans on 32-wide warps, `ballot`, `shfl` and per-block shared memory.

---

## 3. Tile-based culling and tighter bounds: algorithm and measured effect

### Takeaway
For each candidate (splat, tile) pair, find the point of the tile rectangle where the 2D Gaussian is largest — the centre if inside, otherwise a clamped 1D optimum on one of the two edges facing the centre — and drop the pair if `opacity * G_2(x̂) < 1/255`. Combined with an opacity-aware extent, this cut tiles-per-splat by 2.5–3.5x and sort entries by 2.5–3.6x on the two scenes reported, and removes about a third of total frame time relative to running their renderer without it.

### Cited Findings

**Tighter bounding (candidate rectangle)**
- 3DGS bounds each splat with a circle of 3 standard deviations along the major axis (the paper writes `r = 3·λ_max`; the code uses `extent * sqrt(λ_max)`), i.e. clips at a fixed fraction of the peak regardless of opacity. — [PAPER Appendix B.2](https://arxiv.org/html/2402.00525v3); [CODE forward.cu L156–161](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/forward.cu)
- Exact opacity-aware extent: `t_O = sqrt(2 ln(α / ε_O))` standard deviations with `ε_O = 1/255`; maximum (α = 1) is about 3.3290. Hence 3DGS's constant 3 is actually too small for opaque splats (it clips visible contribution) and too large for faint ones. — [PAPER Appendix B.2](https://arxiv.org/html/2402.00525v3)
- Code: `opacity_power_threshold = log(opacity / (1/255))`; `extent = tight_opacity_bounding ? min(3.33, sqrt(2 * opacity_power_threshold)) : 3.33`; `λ = mid + sqrt(max(0.01, mid² − det))`; `radius = extent * sqrt(λ)`. Splats with opacity < 1/255 are dropped outright. — [CODE forward.cu L148–165](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/forward.cu)
- Rectangular (not square) bound, option `rect_bounding`: `extent_x = min(extent * sqrt(Σ_2.xx), radius)`, `extent_y = min(extent * sqrt(Σ_2.yy), radius)` — the exact axis-aligned box of the ellipse. Tile rectangle = floor/ceil of `(μ_2 ± extent) / 16`, clamped to the grid. — [CODE forward.cu L171–178](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/forward.cu); [CODE `getRect`, auxiliary.h L91–101](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/auxiliary.h)

**Exact tile test (Algorithm 1)**
- Goal: `x̂ = argmax_{x∈X} G_2(x) = argmin_{x∈X} (x − μ_2)^T Σ_2^-1 (x − μ_2)` for tile rectangle `X`. If `μ_2 ∈ X` then `x̂ = μ_2`. Otherwise `x̂` lies on one of the two edges that start at the tile corner `p̂` closest to `μ_2`, because a Gaussian is monotonic along rays leaving its centre. — [PAPER §3.4 "Tile-based culling", Appendix B.1](https://arxiv.org/html/2402.00525v3)
- Algorithm 1 as published: `p̂` = corner closest to `μ_2`; `d_x`, `d_y` = vectors from `p̂` to the adjacent corners along x and y; `t_x = t_y = 0`; if `μ_2.x` is outside `[x_min, x_max]` then `t_y = clamp(d_y^T Σ_2^-1 (μ_2 − p̂) / (d_y^T Σ_2^-1 d_y), 0, 1)`; if `μ_2.y` is outside `[y_min, y_max]` then `t_x = clamp(d_x^T Σ_2^-1 (μ_2 − p̂) / (d_x^T Σ_2^-1 d_x), 0, 1)`; `x̂ = p̂ + t_x d_x + t_y d_y`. — [PAPER Appendix B.1, Algorithm 1](https://arxiv.org/html/2402.00525v3)
- Simplified form in code, with conic `(a, b, c)` meaning power `= 0.5 (a dx² + c dy²) + b dx dy`, rectangle `[rect_min, rect_max]`, width `W`, height `H`:
  - `x_left = μ.x < rect_min.x`; `out_x = x_left || μ.x > rect_max.x`; same for `y_above`, `out_y`.
  - if neither out: power = 0, `x̂ = μ`.
  - else `p = (x_left ? rect_min.x : rect_max.x, y_above ? rect_min.y : rect_max.y)`; `d = (x_left ? +W : −W, y_above ? +H : −H)`; `diff = μ − p`;
  - `t_x = out_y ? saturate((d.x·a·diff.x + d.x·b·diff.y) / (d.x²·a)) : 0`;
  - `t_y = out_x ? saturate((d.y·b·diff.x + d.y·c·diff.y) / (d.y²·c)) : 0`;
  - `x̂ = p + (t_x d.x, t_y d.y)`; `power = 0.5 (a Δx² + c Δy²) + b Δx Δy` with `Δ = μ − x̂`.
  - Keep the pair iff `power <= ln(opacity · 255)`.
  — [CODE `max_contrib_power_rect_gaussian(_float)`, stopthepop_common.cuh L86–174](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- The rectangle used is the span of pixel coordinates, not the tile's full area: `tile_min = (x·16, y·16)`, `tile_max = ((x+1)·16 − 1, (y+1)·16 − 1)`, template width/height 15. So the test is exact with respect to the sample positions actually shaded. — [CODE stopthepop_common.cuh L195–199](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- A branch-free float variant (`..._float`) uses `copysign` and 0/1 float masks; reciprocals `1/(W² a)` and `1/(H² c)` are per-splat constants. — [CODE stopthepop_common.cuh L130–174](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- The test runs twice: in Preprocess to count tiles per splat (for allocation) and in Duplication to emit keys. Because fast-math reordering could make the two counts disagree, Preprocess is meant to use a slightly lower threshold, and Duplication pads any shortfall with a dummy entry (higher tile id, depth ∞). In the released code, however, `ALPHA_THRESHOLD_PADDED` is defined equal to `1/255`. — [PAPER Appendix B.4](https://arxiv.org/html/2402.00525v3); [CODE auxiliary.h L21–22](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/auxiliary.h)
- The same function is reused at 4x4-pixel granularity inside the render kernel (section 2), and `x̂` is reused as the tile-depth sample position. — [PAPER §3.4](https://arxiv.org/html/2402.00525v3)

**Measured effect**
- Garden scene: average Gaussians per tile reduced by about 44% (Fig. 6). — [PAPER Fig. 6](https://arxiv.org/html/2402.00525v3)
- Average 16x16 tiles per visible splat (3DGS → theirs): Bonsai 10.801 → 4.198 (std 52.2 → 15.3), about 2.5x; Train 17.282 → 5.004 (std 89.9 → 20.1), about 3.5x. Sort entries: Bonsai 4.36M → 1.72M; Train 10.2M → 2.85M. Bicycle 6.24 → 2.7 and Garden 4.45 → 2.41. Larger/more anisotropic splats give more culling. — [PAPER Table 7, §4.3, Appendix E](https://arxiv.org/html/2402.00525v3)
- Sort stage relative to 3DGS: 0.19x on average (0.11x Train to 0.29x Garden); absolute scene average 1.645 ms → 0.301 ms. — [PAPER Table 5, Table 10](https://arxiv.org/html/2402.00525v3)
- Ablation within their renderer (scene average): without tile culling Preprocess 0.610 (vs 0.649 with), Duplicate 0.479 (0.437), Sort 1.180 (0.301), Render 5.346 (3.599), Total 7.614 ms (4.986 ms) — culling saves about 35% of the frame. Per scene: Bonsai 4.846 → 3.399 ms, Train 7.469 → 4.225 ms. — [PAPER Table 5 config D, Table 6](https://arxiv.org/html/2402.00525v3)
- Cost side: Preprocess is 1.47x 3DGS on average (0.451 → 0.649 ms) because of the extra test and `Σ^-1`. — [PAPER Table 5, Table 10](https://arxiv.org/html/2402.00525v3)
- Independent re-measurement (Speedy-Splat, appendix A.4): StopThePop's tile culling ported onto the stock 3DGS rasteriser gave 1.841x overall (4.051 ms) versus 2.038x (3.660 ms) for their AccuTile; the render kernel was about equal (2.027 vs 2.042 ms) but StopThePop's preprocess and duplicate were slower (0.811 vs 0.659 ms and 0.450 vs 0.194 ms) because every candidate tile in the rectangle is visited. — [Speedy-Splat](https://arxiv.org/html/2412.00578)

### Inferences
- The published 2.5–3.5x pair reductions are measured against the 3DGS square bound (3σ of the major axis). A renderer that already uses the ellipse's axis-aligned box starts from a tighter baseline; Speedy-Splat's breakdown suggests the box accounts for most of the gain (1.82x overall) and the exact test adds a further step (to 1.99x; render kernel 2.344 → 2.062 ms, about 12%). Expect a smaller but real reduction, largest for elongated diagonal splats.
- Cost per test is small (one or two divisions that can be precomputed per splat, roughly 20 arithmetic operations) and needs no data beyond centre, conic and opacity.

### Gaps
- The paper does not separate the gain of opacity-aware extent, rectangular bounds, and the exact test from one another (only the combined "tile-based culling" ablation is given).

---

## 4. Other renderer optimisations (load balancing, pre-processing, sort structure)

### Takeaway
A two-phase, warp-cooperative load balancer for the per-splat stages (threshold 32 tiles) makes the Duplicate stage about 5x faster; a per-tile partitioned sort was tried and rejected because atomic allocation ate the saving.

### Cited Findings
- Problem: Preprocess and Duplication run one thread per Gaussian; a splat covering much of the screen makes one thread loop over thousands of tiles, and tile culling plus per-tile depth increase the per-tile work. — [PAPER §3.4 "Load Balancing"](https://arxiv.org/html/2402.00525v3)
- Scheme: phase 1, each thread handles its own splat for up to 32 tiles; phase 2, splats with more tiles are processed cooperatively by the whole warp — `ballot` finds lanes with remaining work, `shfl` broadcasts that lane's already-loaded registers (rect, centre, conic, opacity threshold), each lane takes tile index `it*32 + lane + 32`, and within each iteration another `ballot` + `popc` over lower-ranked lanes gives each surviving lane its compacted write offset. — [PAPER §3.4, Appendix B.4](https://arxiv.org/html/2402.00525v3); [CODE `computeTilebasedCullingTileCount`, stopthepop_common.cuh L176–262](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- Effect: without load balancing Duplicate is 2.059 ms vs 0.437 ms, Preprocess 0.847 vs 0.649 ms, total 6.827 vs 4.986 ms (scene average). "Up to 10x" for Preprocess + Duplication in close-ups and high resolution. — [PAPER Table 5 config C, §3.4](https://arxiv.org/html/2402.00525v3)
- Threshold ablation (Preprocess / Duplicate ms): 1 → 0.644 / 0.607; 4 → 0.643 / 0.541; 16 → 0.648 / 0.437; 32 → 0.648 / 0.435; 64 → 0.649 / 0.447; 256 → 0.652 / 0.515; ∞ → 0.847 / 2.059. — [PAPER Table 11](https://arxiv.org/html/2402.00525v3)
- With load balancing, Duplicate is 0.79x 3DGS on average despite doing more work per tile (only Flowers is slower, 1.21x). — [PAPER Table 10](https://arxiv.org/html/2402.00525v3)
- Rejected: per-tile partitioned sort. Counting entries per tile with an atomic counter in Preprocess, prefix-summing tile ranges, and claiming slots with a second atomic in Duplication cut sorting cost "to less than half", but the atomic allocation overhead was "about equal to the time saved", so the single global sort over combined keys was kept. — [PAPER Appendix B.3](https://arxiv.org/html/2402.00525v3)
- Fast-math is suggested for rendering (not training). — [PAPER Appendix B.4](https://arxiv.org/html/2402.00525v3)
- Front-to-back gradient computation (TRAINING only): the backward pass re-runs the same sorted front-to-back traversal and obtains the "everything behind" terms by subtraction and division (`C − C_i`, `T_N / T_i`). Not relevant to a render-only engine. — [PAPER §3.5](https://arxiv.org/html/2402.00525v3)

### Inferences
- The load balancer solves a problem specific to "one thread per splat loops over its tile rectangle". A renderer whose tile lists are built by top-down splitting of a sorted list does not have that hazard in the same form; the transferable idea is only "never let one thread own an unbounded loop".
- The rejected partitioned sort is a useful negative result for the question of sorting (tile, splat) entries per tile: on a 4090 the atomics cost as much as the sort saved.

### Gaps
- No memory figures for the additional `Σ^-1` buffer or for the render kernel's shared memory are given in the paper.

---

## 5. Measured frame times versus 3DGS, effect on Gaussian count, and popping reduction

### Takeaway
Full method: 4.986 ms vs 4.797 ms for 3DGS on the 13-scene average (about 4% slower), ranging from 0.76x (Train) to 1.32x (Bonsai) per scene. Long-range flow-warped FLIP error (`FLIP_7`) drops by roughly 18–60% depending on dataset. The "1.6x faster with half the Gaussians" claim compares their opacity-decay-trained model with standard 3DGS and depends on retraining.

### Cited Findings
- Stage timings, scene average (about 2.98M Gaussians), ms:

| Config | Preprocess | Duplicate | Sort | Render | Total |
|---|---|---|---|---|---|
| 3DGS | 0.451 | 0.567 | 1.645 | 2.134 | 4.797 |
| (A) Ours | 0.649 | 0.437 | 0.301 | 3.599 | 4.986 |
| (B) w/o per-tile depth | 0.658 | 0.283 | 0.301 | 3.599 | 4.841 |
| (C) w/o load balancing | 0.847 | 2.059 | 0.415 | 3.505 | 6.827 |
| (D) w/o tile-based culling | 0.610 | 0.479 | 1.180 | 5.346 | 7.614 |
| (E) w/o hierarchical culling | 0.649 | 0.437 | 0.301 | 5.967 | 7.364 |

  — [PAPER Table 5](https://arxiv.org/html/2402.00525v3)
- Per-stage ratio to 3DGS, mean of per-scene ratios: Preprocess 1.47, Duplicate 0.79, Sort 0.19, Render 1.71, Total 1.07. Per-scene totals: Bicycle 0.92, Flowers 1.23, Garden 1.20, Stump 1.27, Treehill 1.12, Bonsai 1.32, Counter 1.09, Kitchen 1.19, Room 0.95, DrJohnson 0.83, Playroom 1.06, Train 0.76, Truck 0.93. — [PAPER Table 10](https://arxiv.org/html/2402.00525v3)
- Per-scene totals in ms (ours / 3DGS): Bicycle 6.829 / 7.438; Flowers 4.921 / 4.002; Garden 7.247 / 6.034; Stump 4.693 / 3.708; Treehill 5.012 / 4.492; Bonsai 3.399 / 2.574; Counter 4.390 / 4.043; Kitchen 5.695 / 4.783; Room 3.990 / 4.180; DrJohnson 4.763 / 5.752; Playroom 4.549 / 4.303; Train 4.225 / 5.548; Truck 5.100 / 5.506. — [PAPER Table 9](https://arxiv.org/html/2402.00525v3)
- Where it wins or loses: faster than 3DGS when Gaussians are large and/or anisotropic (culling and load balancing pay off); slower when Gaussians are small and uniform, because the cost is then dominated by the sorting render kernel. — [PAPER Appendix E](https://arxiv.org/html/2402.00525v3)
- TRAINING-dependent: "Opacity Decay" (multiply every opacity by 0.9995 every 50 iterations instead of opacity reset) yields about 50% fewer, larger Gaussians (1.54M vs 2.98M average). Timings with decay: 3DGS 2.276 ms; ours 2.976 ms. The headline "1.6x faster than 3DGS" is 4.797 / 2.976 — their decay model against undecayed 3DGS. Against 3DGS trained with the same decay, their renderer is about 1.31x slower, but 3DGS then pops more. — [PAPER §4 "Opacity Decay", Table 5](https://arxiv.org/html/2402.00525v3)
- Popping metric: render videos on three camera paths per scene; warp frame `F_i` to `F_{i+t}` with RAFT optical flow (SINTEL weights, flow computed per method); `E = FLIP(warped, rendered)`; average over the video; mask occlusions (Ruder et al.), ignore the outer 20 pixels, subtract the per-pixel minimum. `t = 1` short-range, `t = 7` long-range. MSE was found ineffective at detecting pops. — [PAPER §4.1, Appendix C](https://arxiv.org/html/2402.00525v3)
- Results (`FLIP_1` / `FLIP_7`, lower is better), without opacity decay: Deep Blending 3DGS 0.0061 / 0.0114, ours 0.0053 / 0.0059; M360 indoor 0.0069 / 0.0134 vs 0.0060 / 0.0077; M360 outdoor 0.0083 / 0.0148 vs 0.0085 / 0.0122; Tanks & Temples 0.0102 / 0.0286 vs 0.0076 / 0.0113. With decay: 3DGS gets worse (T&T `FLIP_7` 0.0315), ours stays the same (0.0114). — [PAPER Table 3](https://arxiv.org/html/2402.00525v3)
- Garden scene by horizon: 3DGS 0.0080, 0.0109, 0.0134, 0.0157, 0.0180 for t = 1, 3, 5, 7, 9; ours 0.0075, 0.0080, 0.0082, 0.0085, 0.0087 — 3DGS error grows almost linearly with `t`, theirs stays nearly flat. — [PAPER Table 8](https://arxiv.org/html/2402.00525v3)
- User study: 18 participants, 13 scenes; theirs judged more consistent in 54.3% of cases, equal 33.3%, 3DGS 12.4%; mean score 0.42, p < .0001. Largest preference in scenes with large Gaussians (Room, Train, Truck); small in Bonsai/Kitchen. — [PAPER §4.2.1, Appendix D](https://arxiv.org/html/2402.00525v3)
- Image metrics are comparable to 3DGS (e.g. M360 outdoor PSNR 24.60 vs 24.59; T&T 23.21 vs 23.71). The authors attribute the small losses to 3DGS "cheating" view-dependent effects with popping; they show that rotating a test camera by up to 0.5° changes 3DGS's image noticeably. These are separately trained models. — [PAPER Table 2, Appendix C](https://arxiv.org/html/2402.00525v3)
- Third-party timings on an RTX 4090 (HTGS paper): Mip-NeRF360 3DGS 3.2 ms, StopThePop 4.7 ms; Bicycle at 1080p StopThePop 7.838 ms total of which 5.116 ms blending. — [HTGS](https://arxiv.org/html/2410.08129)
- Third-party (HiGS, RTX PRO 6000 Blackwell): StopThePop about 3.4x (1080p) and 4.1x (4K) slower than HiGS; 3DGS 6.8x and 11.9x slower — i.e. StopThePop's renderer is roughly 2–3x faster than stock 3DGS there. — [HiGS](https://arxiv.org/html/2606.00352v1)

### Inferences
- The 4% figure is a ratio of averages (4.986 / 4.797 = 1.039); the mean of per-scene ratios is 1.07. Both are net of a large saving (sort 5x cheaper, fewer entries) offsetting a 1.7x more expensive render kernel. In a pipeline whose sort is already cheap, the render-kernel overhead will not be offset in the same way.
- The flow-warped FLIP numbers compare two separately trained models, so they show the system-level effect, not purely the renderer's effect on a fixed model. Fig. 4 (3DGS-trained model rendered with each sort) is the only fixed-model evidence, and it is a sort-error visualisation rather than a FLIP score.

### Gaps
- No timings at resolutions above Full HD and no numbers on non-NVIDIA GPUs.
- No popping metric for a single fixed model rendered with global sort versus hierarchical sort.

---

## 6. Later work that builds on or competes with it

### Takeaway
Follow-ups split into (a) pair-reduction work that makes the candidate set exact more cheaply than StopThePop's per-tile test (FlashGS, Speedy-Splat's SnugBox/AccuTile — now in gsplat — AdR-Gaussian, HiGS), all render-only and image-preserving, and (b) alternative ordering schemes (hybrid transparency, stochastic transparency, weighted sums, 3DGUT), most of which change the image and were evaluated only on models trained or fine-tuned with the new renderer.

### Cited Findings

**Pair reduction / culling (render-only unless noted)**
- Speedy-Splat (Hanson et al.): SnugBox = exact axis-aligned box of the opacity-aware ellipse at level `t = 2 ln(255 σ)`. AccuTile = walk the box's tile rows (or columns, whichever side is shorter), computing only the ellipse's min/max extent per row from box extrema and row-boundary intersections (reused between adjacent rows), and emit the tile run between them — work proportional to the shorter side for counting. Measured on stock 3DGS: overall 7.478 ms → 4.102 ms with SnugBox (1.82x) → 3.748 ms with AccuTile (1.99x); render kernel 4.483 → 2.344 → 2.062 ms; duplicateWithKeys 0.570 → 0.208 → 0.221 ms. Described as plug-and-play and not changing the rendered image. Its pruning stages (soft/hard pruning, to 6.71x and a 10.6x smaller model) are TRAINING. — [Speedy-Splat](https://arxiv.org/html/2412.00578)
- Speedy-Splat versus StopThePop's culling on the same rasteriser: 2.038x vs 1.841x overall; AccuTile faster on every scene, mainly in preprocess/duplicate. They also note StopThePop needs a padded alpha threshold to count pairs accurately. — [Speedy-Splat appendix A.4](https://arxiv.org/html/2412.00578)
- gsplat (current main): projection uses the opacity-aware extent `min(3.33, sqrt(2 ln(opacity / (1/255))))` with separate x/y radii; tile intersection implements SnugBox + AccuTile on the conic with isocontour `t = min(3.33², 2 ln(opacity·255))` (code comments name both), with an AABB fallback when conics/opacities are unavailable. gsplat does not implement StopThePop's per-pixel sorting in the files inspected. — [gsplat ProjectionEWA3DGSFused.cu](https://github.com/nerfstudio-project/gsplat/blob/main/gsplat/cuda/csrc/ProjectionEWA3DGSFused.cu); [gsplat IntersectTile.cu](https://github.com/nerfstudio-project/gsplat/blob/main/gsplat/cuda/csrc/IntersectTile.cu)
- FlashGS (Feng et al.): opacity-aware radius `r = sqrt(2 ln(α_0/τ) λ)`, τ = 1/255 (applied when α_0 ≤ 0.35, otherwise 3σ); box tangent to the ellipse; exact ellipse/tile test — keep if the centre is in the tile, else for each tile edge check whether the ellipse's chord on that edge's line overlaps the edge segment, done with sign tests and squared comparisons against the discriminant instead of square roots/divisions; intersection fused with key generation; large splats spread across a warp; two-level software prefetch in the render loop; opacity check moved to preprocess; base-2 exponent. Measured on RTX 3090: key-value pairs down 68–96%; average 7.2x over 3DGS across 11 scenes (2.29x–30.53x per frame; larger at 4K); >100 FPS in all tests; on one MatrixCity frame 56.1M pairs (3DGS) vs 3.44M. Image unchanged (only false-positive tiles removed). — [FlashGS](https://arxiv.org/html/2408.07967)
- AdR-Gaussian (Wang et al., SIGGRAPH Asia 2024): adaptive radius `r = min(sqrt(2 λ_max ln(σ/α_low)), r_3σ)` and axis-aligned box `x_max = sqrt(2 Σ_xx ln(σ/α_low))`, `y_max = sqrt(2 Σ_yy ln(σ/α_low))`, α_low = 1/255 — the same as StopThePop's tight + rect bounding. Render-only "AABB" variant: 185.85 → 336.15 FPS on Mip-NeRF360 (RTX 3090) with identical quality. Its "load balancing" is a TRAINING loss (std of per-pixel Gaussian counts, weight 0.45), giving 589.61 FPS but lower quality (PSNR 27.49 → 26.90). — [AdR-Gaussian](https://arxiv.org/html/2409.08669)
- HiGS (2026): binning and depth sort on coarse macro-tiles (64x32 px = 8x4 render tiles of 8x8 px), rasterisation on the 8x8 tiles, batches of up to 1,024 Gaussians per macro-tile, segmented depth sort with 32-bit keys, fp16 conics as Cholesky factors, ellipse-refined test at macro-tile level. Renders pretrained 3DGS models without retraining. Tile–Gaussian pairs reduced 85% (1080p) / 92% (4K) versus gsplat; 1,937 / 1,214 mean FPS at 1080p / 4K on an RTX PRO 6000 Blackwell; faster than FlashGS by 2.2x / 1.8x. Explicitly does not do per-pixel ordering and says it is "not directly composable" with their scheme. — [HiGS](https://arxiv.org/html/2606.00352v1)
- TC-GS (Liao et al., 2025; "TC" = Tensor Cores, not tile compaction): moves the conditional alpha-blending evaluation onto NVIDIA Tensor Cores as a plug-in module; reported an additional 2.18x over existing accelerators, up to 5.6x total. NVIDIA-specific. — [TC-GS](https://arxiv.org/pdf/2505.24796)
- SeeLe (Huang et al., 2025): hybrid preprocessing (view-dependent scene representation + online filtering) and contribution-aware rasterisation for mobile; 2.6x speedup and 32.3% model reduction; needs "minimal fine-tuning" (TRAINING-light). — [SeeLe](https://arxiv.org/abs/2503.05168)
- Balanced 3DGS (Gui et al.): inter-block workload distribution, Gaussian-wise parallel rendering to reduce warp divergence, adaptive kernel selection; up to 7.52x on the forward render kernel; framed around TRAINING speed. — [Balanced 3DGS](https://arxiv.org/abs/2412.17378)
- Faster-GS (Hahlbohm et al., 2026): consolidation of acceleration strategies, up to 5x faster TRAINING; it cites StopThePop, and a search summary reports it adopted the StopThePop-style load-balanced per-tile max-contribution test and notes that the 3σ square under-covers opaque splats (true cut is 3.33σ). I could not read the body text directly. — [Faster-GS abs](https://arxiv.org/abs/2602.09999)

**Alternative ordering / sort-free**
- HTGS, "Efficient Perspective-Correct 3DGS Using Hybrid Transparency" (Hahlbohm et al.): per pixel, keep the first K = 16 fragments (alpha ≥ 0.05 to enter the core) exactly sorted by insertion sort; all later fragments are accumulated order-independently (alpha-weighted colour sum and transmittance product) and composited behind the core. Depth per fragment is the view-space z of the Gaussian's maximum along the pixel ray, computed without matrix inversion. Tile size reduced to 8x8 because of divergence in the insertion sort; no global presort required. RTX 4090 render times: Mip-NeRF360 2.2 ms vs 3DGS 3.2 ms vs StopThePop 4.7 ms; Bicycle blending 2.007 ms vs StopThePop 5.116 ms. K ablation: K=8 2.28 ms / 26.70 dB, K=16 2.19 ms / 27.17 dB, K=32 2.67 ms / 27.12 dB. All models were trained with their pipeline; no quantitative popping metric; compatibility with standard 3DGS checkpoints is not evaluated. — [HTGS](https://arxiv.org/html/2410.08129)
- StochasticSplats (Kheradmand et al.): stochastic transparency — for each splat in any order, accept a sample with probability alpha and depth-test it; average samples. Uses hardware rasterisation (OpenGL). To avoid pops it needs per-fragment depth, obtained by approximating each Gaussian's maximum-density surface with a plane so hardware interpolation yields depth. 1 spp: 3.25 ms vs 8.14 ms CUDA 3DGS (RTX 3090), 1.85 ms vs 5.60 ms (4090); 16 spp: 18.48 ms. Quality: about 17.95 dB PSNR at 1 spp, 26.25 dB at 16 spp, approaching 28.7 dB at 1024 spp; TAA used to hide noise. Experiments fine-tune the scene for 1000 iterations with the stochastic renderer (TRAINING-light). — [StochasticSplats](https://arxiv.org/html/2503.24366)
- Sort-free Weighted Sum Rendering (Hou et al., ICLR 2025): `C = (c_B w_B + Σ c_i α_i w(d_i)) / (w_B + Σ α_i w(d_i))` with learned depth weights (e.g. linear `max(0, 1 − d/σ) v_i`) and view-dependent opacity. No sort, no pops, but REQUIRES TRAINING with this renderer (removing learnable parameters drops Mip-NeRF360 PSNR from 27.19 to 23.19). Average 1.23x faster on a Snapdragon 8 Gen 3; no early termination possible; known failure: dark objects look transparent in front of bright backgrounds. — [Sort-free WSR](https://arxiv.org/html/2410.18931)
- 3DGUT (Wu et al., CVPR 2025): replaces EWA linearisation with the Unscented Transform (sigma points projected exactly), supporting distorted cameras and rolling shutter and aligning rasterisation with ray-traced evaluation for secondary rays. The abstract gives no sorting or timing detail. — [3DGUT](https://arxiv.org/abs/2412.12507)

### Inferences
- Community consensus has moved from StopThePop's "visit every tile in the rectangle and test it" to row-run enumeration (AccuTile, adopted by gsplat) or edge-chord tests (FlashGS): same exact pair set (up to the tile-rectangle definition), less per-splat work. StopThePop's max-contribution-point test has one unique advantage: it yields `x̂`, which doubles as the tile-depth sample point, and it generalises to any rectangle size, including sub-tiles inside the render kernel.
- For a renderer that cannot retrain, weighted-sum rendering is unusable, and stochastic transparency / hybrid transparency are plausible but unproven on un-fine-tuned models. Hybrid transparency's "exact first K, unordered tail" is the closest competitor to StopThePop's queues and has no dependence on a nearly-sorted input, which matters if the upstream sort is coarse.
- StochasticSplats' plane approximation of the maximum-density surface suggests a cheaper per-pixel depth than Eq. 4: a per-splat linear depth function over screen space (three floats per camera) instead of a 3x3 quadratic form per pixel.

### Gaps
- "Faster and Better 3D Splatting via Group Training": not researched within budget; from its title it concerns training and is not expected to contain render-time techniques (unverified).
- 3DGRT (ray-traced Gaussians) and details of how 3DGUT orders splats per ray were not retrieved; the 3DGUT abstract alone does not cover this.
- FlashGS and AdR-Gaussian do not mention StopThePop in the text retrieved, so no direct head-to-head exists from those papers. The FlashGS abstract ("average 4x acceleration over mobile consumer GPUs") is inconsistent with its tables (7.2x on RTX 3090).
- Faster-GS body text (per-optimisation speedups, sort-key discussion) could not be extracted from the PDF.

---

## 7. Which ideas fit the described Metal renderer, and how?

### Takeaway
Three ideas transfer cheaply and without changing the image beyond removing true zero-contribution work: the exact max-contribution rectangle test applied inside the existing top-down tile splitting, an opacity-aware cut-off, and reuse of `x̂`. The per-ray ordering is the fix for popping but is the expensive part: the practical route on Apple GPUs is per-tile `t_opt` plus a small per-pixel insertion window (or a hybrid-transparency core), not a port of the warp-cooperative three-queue kernel.

### Cited Findings
(Only source-backed facts that the recommendations rest on; the recommendations themselves are in Inferences.)
- The rectangle test needs only the 2D centre, the conic and a per-splat power threshold `ln(opacity·255)`, and works for any rectangle size (used at 16x16 and 4x4). — [CODE stopthepop_common.cuh L86–174](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh); [CODE hierarchical_render.cuh L728–740](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/hierarchical_render.cuh)
- Opacity-aware extent is `sqrt(2 ln(255·opacity))` standard deviations, capped at 3.33. — [PAPER Appendix B.2](https://arxiv.org/html/2402.00525v3)
- Per-ray depth needs 9 floats per splat (6 static, 3 per camera) and about 20 arithmetic operations plus one reciprocal per evaluation. — [CODE forward.cu L208–220; stopthepop_common.cuh L44–55](https://github.com/r4dl/StopThePop-Rasterization/blob/main/cuda_rasterizer/stopthepop/stopthepop_common.cuh)
- Per-tile depth alone leaves visible tile-border artefacts; a per-pixel window of 4 on top still shows tile artefacts; 16–24 hides most popping at 2.7–6.9x frame cost on 16x16 tiles; the three-level hierarchy reaches better order at 0.92–1.47x. — [PAPER §3.3, Table 1, Fig. 4](https://arxiv.org/html/2402.00525v3)
- Sub-tile culling inside the render kernel cuts their render stage from 5.967 to 3.599 ms. — [PAPER Table 5](https://arxiv.org/html/2402.00525v3)
- Sorting (tile, splat) entries per tile with atomically allocated ranges halved the sort but cost as much in allocation. — [PAPER Appendix B.3](https://arxiv.org/html/2402.00525v3)
- Hybrid transparency with K = 16 exact fragments and an unordered tail, on 8x8 tiles, ran faster than both 3DGS and StopThePop on a 4090 and needs no nearly-sorted input. — [HTGS](https://arxiv.org/html/2410.08129)

### Inferences

**A. Exact rectangle test during tile-list building (stage 3). Low risk, image-preserving.**
- How: at every level of the top-down 4x4 split, before listing a splat in a child cell, run the max-contribution test against the child's pixel-centre rectangle and drop the splat if `power > threshold`. Because the test is valid for any rectangle, a splat rejected at a coarse cell is never tested against its 16 children, so the cost is amortised by the hierarchy — arguably a better fit than in StopThePop itself, which tests every 16x16 tile in the bounding rectangle.
- Extra per-splat data: none beyond centre + conic + opacity (already in the 32-byte footprint); optionally cache `threshold`.
- Expected benefit: fewer tile entries (currently 8–12M) and less per-pixel work on splats that miss the pixel's tile. The published 2.5–3.5x is versus square bounds; versus an existing ellipse AABB, Speedy-Splat's SnugBox → AccuTile step (about 9% overall, 12% in the render kernel on 16x16 tiles) is the more honest guide, with more to gain for long diagonal splats and for small tiles (4–8 px), where the corners of the box are a larger share of the tiles touched.
- Cost: roughly 20 flops per (splat, cell) test in the stage that already costs about 6 ms; should be net positive if entries fall by more than a few percent, but this must be measured.
- Correctness: use pixel-centre extents of the cell (as the code does) so no shaded sample is lost.

**B. Opacity-aware cut-off. Trivial; gain depends on the opacity distribution.**
- The renderer cuts at `r² = 4` where alpha = opacity·exp(−4) ≈ opacity·4.7/255. In StopThePop's terms the power limit should be `min(4, ln(255·opacity))`. `ln(255·opacity) < 4` only when opacity < e⁴/255 ≈ 0.214, so only faint splats shrink; for opaque splats the present cut is already tighter than 1/255 (it discards contributions up to 4.7/255, which is a visible-in-principle truncation that a 1/255-exact cut at power 5.54 would avoid, at the price of 38% more area).
- How: in stage 1 compute the per-splat power limit, shrink the bounding box by `sqrt(limit/4)`, and use the same limit in the per-pixel skip test and in idea A.
- For programmatically built models made mostly of opaque splats this buys little; for models with many translucent splats it is free area reduction.

**C. Per-ray depth for ordering (stages 1, 2/3 and 4). The popping fix; highest cost and risk.**
- Stage 1: emit `Σ^-1(μ − o)` (3 floats) next to the footprint; store `Σ^-1` (6 floats) statically at model build. About 36 bytes per splat, 108 MB for 3M splats if kept as float32; the per-camera part is 36 MB.
- Option C1 (cheapest): replace the 16-bit centre depth with nothing new globally, and resort inside the pixel walk with a small insertion window keyed on per-pixel `t_opt`. Table 1 suggests this is not enough on its own: the window must absorb the whole global-sort error, and windows large enough (16–24) multiplied frame time 2.7–6.9x in the paper. Per-pixel `t_opt` also adds a 9-float fetch and about 20 flops to every surviving (pixel, splat) pair. Not recommended alone.
- Option C2: per-tile `t_opt` at `x̂` (free once idea A computes `x̂`) as the list order, plus a per-pixel window of 4–8. This requires tile lists ordered by a per-tile key, which the current "global sort, then split" design cannot provide directly — the order is fixed before tiles exist. Possible adaptations: (i) sort each leaf tile's list locally after splitting (lists are nearly sorted already, so a few odd-even/insertion passes or a small per-tile sort suffice); (ii) re-key at an intermediate split level (per coarse cell `t_opt`) and re-sort there. Since tiles are small (4–48 px), the per-tile depth is closer to the per-pixel depth than in the paper's 16 px tiles, so a smaller per-pixel window should suffice than the paper's 16–24 — plausible but unmeasured.
- Option C3: hybrid transparency core (exact insertion-sorted first K fragments by per-pixel depth, unordered tail). Needs no better presort, which suits the coarse 16-bit global key; changes the image slightly for deep stacks (tail is order-independent), which must be judged visually since there is no retraining. Reported K = 16 on 8x8 tiles.
- Cheaper depth: instead of the full quadratic form per pixel, precompute a per-splat linear depth function over screen space (plane approximation of the maximum-contribution surface, as StochasticSplats does) — 3 floats per splat per camera and 2 multiply-adds per pixel. Accuracy near silhouettes of large splats is unverified.
- The full three-queue kernel is a poor fit for Metal as written: it assumes 16x16 tiles of exactly 256 threads, 32-wide warps split into half-warps, `shfl`/`ballot`, and about 12 KB of shared memory per tile with long-lived register state. Tiles here vary from 4 to 48 px. A port would need fixed 16x16 thread groups and Metal's SIMD-group functions; this is high effort with unknown payoff.
- Also widen or re-range the depth key: 16 bits of centre depth produce ordering noise independent of the per-ray issue; per-tile float `t_opt` keys (the paper uses 32-bit float in a 64-bit key) remove the quantisation.

**D. Sub-tile culling inside the pixel kernel (stage 4).**
- For large tiles (16–48 px), test each list entry against a 4x4 or 8x8 sub-rectangle once per sub-block rather than once per pixel. The current design already shrinks tiles down to 4 px where memory allows, which achieves the same thing statically; this is only worth it for the large-tile regime.

**E. Load balancing.** Not needed in the paper's form (see section 4 inference); only relevant if any stage loops per splat over a tile rectangle.

**Risk summary for Apple GPUs**
- A and B are arithmetic-only and portable.
- C adds memory traffic (36 bytes per touched splat per pixel block) on a tile-based-deferred, unified-memory GPU; per-pixel insertion sorting causes divergent control flow across a SIMD group, which HTGS countered by shrinking tiles to 8x8.
- StopThePop's own numbers show the render stage becoming 1.4–2.1x slower; in this renderer per-pixel blending is 2–6 ms of 13–19 ms, so even a 2x blending cost is a bounded increase, provided the tile lists can be kept nearly sorted cheaply.

### Gaps
- Whether Metal compute kernels expose SIMD-group shuffle/ballot equivalents with the semantics needed for cooperative merge sorts, and the SIMD width on M-series GPUs, was not verified in this research.
- No source measures any of these techniques on Apple GPUs or at 3024x1890; all expected gains above are extrapolations from RTX 3090/4090 data on photo-trained scenes, whose splat size/opacity distributions may differ from programmatically built models.
- No published data on how small the per-pixel window can be when tiles are 4–8 px with per-tile `t_opt`; this needs an experiment (the paper's `δ` sort-error metric is easy to implement as a debug view to drive it).
