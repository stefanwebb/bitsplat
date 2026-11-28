# 2026 Gaussian splatting papers: render-time rasterisation pipeline

Method and caveats (read first):

- Enumeration: three arXiv API queries (abstract contains "gaussian splatting"/3DGS plus render-pipeline terms, submitted 2026-01-01 to 2026-11-23) returned about 550 distinct titles; all titles were scanned, about 40 abstracts were read, 21 papers were opened. Two web searches added three non-arXiv or missed items (Gaussian Point Splatting, SHARP-GS, WebSplatter). Google Scholar was not queried (went straight to the arXiv API fallback).
- "Read" below means the arXiv HTML full text was fetched and extracted by a fetch tool that summarises the page with a small model. I did not read the raw text line by line. Quoted numbers come from that extraction and should be spot-checked against the PDF before being published anywhere. Pages longer than 100,000 characters were truncated (appendices of TileGS, SteadySplats, Mobile-4DGS, TileSkipper were not read).
- "Abstract only" is marked explicitly.
- No paper found in 2026 describes a native Metal tile-based compute rasteriser. Apple hardware appears only as a test device in four papers (listed under the second question).
- All "mapping onto our renderer" text is my inference, not something any paper claims.

## Which 2026 papers propose new sorting, binning, culling or blending schemes for splat rasterisation, and what exactly is the algorithm?

### Takeaway

The strongest 2026 cluster is about tile work imbalance: three independent papers (HiGS, the KAIST SM-load-imbalance paper, CaT-GS) split a dense tile's depth-ordered list into contiguous chunks, blend each chunk from unit transmittance in parallel and composite the partial (colour, transmittance) results in order, which attacks exactly the "one thread walking a long list" weakness recorded in docs/performance-notes.md. The second cluster reduces the splat-scaled front end by reusing work across frames (CaT-GS, TemporalGS, Mobile-4DGS, AbacusGS); the third makes the per-pixel kernel cheaper (Local-GS, RoofGS, polynomial kernels, SHARP-GS).

### Cited Findings

#### Kept papers (Stage 2, full text read unless marked)

**K1. HiGS: A Hierarchical Rendering Architecture for Real-Time 3D Gaussian Splatting** — Dawid Pająk, Martin Bisson, Rodolfo Lima (NVIDIA). arXiv:2606.00352, 29 May 2026. No venue stated. Code: not stated (acknowledgements mention integration into gsplat). — [arXiv](https://arxiv.org/abs/2606.00352)
- Binning and sorting run on coarse macro-tiles of 64x32 pixels (32 render tiles of 8x8, arranged 8x4); rasterisation runs on the 8x8 tiles inside — [HiGS](https://arxiv.org/html/2606.00352)
- Binning: Gaussians processed in batches of 8,192; each work group keeps a local histogram with one counter per macro-tile, prefix-scans it into write offsets and writes (depth, id) pairs straight into per-macro-tile ranges, so there is no global (tile, depth) key sort — [HiGS](https://arxiv.org/html/2606.00352)
- Sorting: each macro-tile segment is sorted by 32-bit depth with a tiered block radix sort, with a merge tree for segments over 8,192 items; reported under 0.08 ms at 4K against 2.5 to 4.2 ms for a global CUB sort — [HiGS](https://arxiv.org/html/2606.00352)
- Work issue: each macro-tile's sorted list is cut into batches of 1,024 Gaussians; each (macro-tile, batch) is one processing unit, so a macro-tile with n Gaussians spawns ceil(n/1024) units instead of serialising through one — [HiGS](https://arxiv.org/html/2606.00352)
- Per-batch culling: each Gaussian is tested against all 32 render tiles with a conservative test on its opacity-threshold ellipse, giving a 32-bit mask per Gaussian, transposed into per-tile masks; a 64-entry drain buffer per warp decouples mask iteration from blending — [HiGS](https://arxiv.org/html/2606.00352)
- Exact order is kept by compositing each batch's partial RGBT in depth order, C = C0 + T0·C1 + T0·T1·C2 ..., relying on associativity of "over" across contiguous depth ranges — [HiGS](https://arxiv.org/html/2606.00352)
- Numerics: fp16, inverse covariance stored as Cholesky factors, positions relative to the macro-tile centre; SH compressed to 32 bytes per Gaussian — [HiGS](https://arxiv.org/html/2606.00352)
- Numbers (RTX PRO 6000 Blackwell, Mip-NeRF 360 scenes of 1.2M to 6.1M Gaussians): mean 1,937 fps at 1080p and 1,214 fps at 4K, against FlashGS 893/670, gsplat 541/275, 3DGS 286/102; mean frame time 0.52 ms (1080p) and 0.82 ms (4K) against gsplat 2.49 and 6.92 ms — [HiGS](https://arxiv.org/html/2606.00352)
- Stated limits: forward only; the sort chain uses NVIDIA programmatic dependent launch; not tested with per-pixel sort queues or antialiasing. The abstract's "up to 15.8x" was not reproducible from the tables the extraction saw — [HiGS](https://arxiv.org/html/2606.00352)

**K2. Mitigating SM-Level Load Imbalance in 3D Gaussian Splatting on GPUs** — Junha Ryu, Hoi-Jun Yoo (KAIST). arXiv:2611.12319, 9 Nov 2026. Preprint. Code: not stated. — [arXiv](https://arxiv.org/abs/2611.12319)
- Persistent kernel: a fixed number of thread blocks each pull the next tile from a work queue with one atomic add; tile indices are sorted heaviest first (cost under 1% of blending time) — [Ryu and Yoo](https://arxiv.org/html/2611.12319)
- Outlier chunking: a heavy tile's depth-ordered list is split into k contiguous chunks (k in 2, 4, 8, 16), each blended from unit transmittance into a partial colour and transmittance per pixel; a reduction kernel combines them in depth order. Transmittance is not passed between chunks while they run — [Ryu and Yoo](https://arxiv.org/html/2611.12319)
- Early termination across chunks: a global flag records the earliest chunk whose pixels are all saturated (atomic min); later chunks poll it once per 256 Gaussians and stop — [Ryu and Yoo](https://arxiv.org/html/2611.12319)
- A per-frame cost model decides whether and how much to chunk, and enables it only if the estimate is at least 10% better — [Ryu and Yoo](https://arxiv.org/html/2611.12319)
- Numbers (NVIDIA GB10 with 48 SMs, RTX A6000): alpha blending 2.93x faster averaged on a large urban scene (Hier-3DGS small_city), up to 5.64x on single frames; 1.12x average on the standard benchmarks; balanced scenes gain 1.03 to 1.10x. Image difference at most 0.0015 dB PSNR. Resolution and absolute ms not stated — [Ryu and Yoo](https://arxiv.org/html/2611.12319)

**K3. CaT-GS: Efficient 3DGS Rendering for Large Scale Scenes via Inter-frame Caching and Tile Scheduling** — Tingjia Zhang, Bo Chen, Shengzhong Liu, Fan Wu, Guihai Chen (Shanghai Jiao Tong University, UIUC). arXiv:2607.17842, 20 Jul 2026. No venue or code stated. — [arXiv](https://arxiv.org/abs/2607.17842)
- Frames are grouped: a key frame does full pre-processing for the whole group; sub-frames reuse its culled set, its sort and its tile lists, and recompute only per-splat features — [CaT-GS](https://arxiv.org/html/2607.17842)
- To make the reuse valid, the key frame bins each Gaussian's predicted screen-space "trail" (the area swept under predicted pan, zoom and rotation, bounded by two half-ellipses and two tangents) instead of its single footprint — [CaT-GS](https://arxiv.org/html/2607.17842)
- The group length adapts: initial window 4; if per-frame motion M exceeds the tile size l the window becomes floor(4·l/M), and at 0 speculation is skipped — [CaT-GS](https://arxiv.org/html/2607.17842)
- Tile split: tiles with more than twice the average load are split into sub-tasks of about average size, blended separately and composed afterwards; split blocks use a higher early-termination threshold — [CaT-GS](https://arxiv.org/html/2607.17842)
- Numbers (RTX 5090, 1920x1080, 16x16 tiles, 1.0M to 8.3M splats): e.g. Truck 736 fps against FlashGS 478; UAV-1 (6.9M) 242 against 129; without the cache 494 and 155. Removing the split costs 6 to 15% — [CaT-GS](https://arxiv.org/html/2607.17842)
- Costs: tile lists grow (UAV-1: 10.8M entries for FlashGS to 25.9M at a window of 16; maximum latency 6.3 to 14.1 ms); sub-frames lose a little quality (Truck 28.19 to 28.16 dB) and can show "mispositioning of several Gaussians"; caching without the trail binning gives stripe artefacts. Several text claims disagree with the paper's own tables (abstract "up to 70%" against 83% in Table 1) — [CaT-GS](https://arxiv.org/html/2607.17842)

**K4. TemporalGS: Training-Free Plug-and-Play Acceleration for 3D Gaussian Splatting Rendering via Temporal Priors** — Yuhongze Zhou, Zihao Yang, Xinxin Zuo, Juwei Lu. arXiv:2607.03390, 3 Jul 2026. No venue or code stated. — [arXiv](https://arxiv.org/abs/2607.03390)
- Keeps from the reference frame: per-pixel depth and depth standard deviation (forward-warped to the new view), the set of Gaussians that contributed, and the colour image — [TemporalGS](https://arxiv.org/html/2607.03390)
- Temporal occlusion culling: a Gaussian that did not contribute last time is dropped if its depth exceeds the warped depth plus a multiple of the depth deviation at its nearest pixel. Pixels with no warped depth are set to the far plane so newly exposed surfaces are kept — [TemporalGS](https://arxiv.org/html/2607.03390)
- Selective rendering: only tiles containing newly visible Gaussians or pixels with no reprojection match are rasterised; the rest are filled by warping the previous image. If more than 40% of tiles are selected the next frame becomes a new reference — [TemporalGS](https://arxiv.org/html/2607.03390)
- Numbers (RTX 4090): Mip-NeRF 360 298 to 372 fps with PSNR 27.35 to 26.83; city-scale average 122 to 287 fps with PSNR 24.43 to 23.69 — [TemporalGS](https://arxiv.org/html/2607.03390)
- Stated limits: breaks down if the camera moves too fast; accumulated error can flicker; little gain on small scenes — [TemporalGS](https://arxiv.org/html/2607.03390)

**K5. Local-GS: Accelerating 3D Gaussian Splatting via Tile-Local Warp Coherence** — Yang Luo, Yan Gong, Yongsheng Gao, Jie Zhao, Xinyu Zhang, Huaping Liu. arXiv:2606.16566, 15 Jun 2026. No venue stated. Code: https://github.com/tilaba/Local-GS — [arXiv](https://arxiv.org/abs/2606.16566)
- Hoisting: per (tile, Gaussian), the conic and log-opacity are folded into six coefficients in a tile-local frame so alpha = exp(V · [x², xy, y², x, y, 1]); stored as a float4 plus a float2 — [Local-GS](https://arxiv.org/html/2606.16566)
- Precision: the paper's worst-case error bound for evaluating in global pixel coordinates at 4K is about 3.81 against 2.44e-4 in tile-local coordinates; measured, global evaluation was 0.041 to 0.087 dB worse in fp32 — [Local-GS](https://arxiv.org/html/2606.16566)
- Sub-tile culling: a 16x16 tile is 8 strips of 16x2 pixels (one 32-thread warp each); per Gaussian an 8-bit strip mask is computed from its vertical extent inside the tile column, and strips with a zero bit skip load, alpha and blend together — [Local-GS](https://arxiv.org/html/2606.16566)
- Blending: early exit is voted per warp (all 32 threads below T = 1e-4), opacity test done in the log domain, branch-free — [Local-GS](https://arxiv.org/html/2606.16566)
- Numbers: raster kernel 2.6 to 3.1x faster on vanilla 3DGS across 13 scenes; ablation on Bicycle 3.58 ms to 2.54 (hoisting), 1.46 (strip culling), 1.24 ms (coherent blending); on top of Speedy-Splat 1.45 to 2.0x across RTX 4080, 4090 and A100. Image unchanged within 0.001 dB — [Local-GS](https://arxiv.org/html/2606.16566)

**K6. RoofGS: Roofline-Guided End-to-End Acceleration of 3D Gaussian Splatting** — Yang Luo, Yan Gong, Yongsheng Gao, Jie Zhao (Harbin Institute of Technology). arXiv:2608.15785, 16 Aug 2026. No venue or code stated. — [arXiv](https://arxiv.org/abs/2608.15785)
- 32-bit sort key: tile index in the top ceil(log2(tiles)) bits, linearly quantised depth in the rest (1080p with 16x16 tiles: 13 + 19 bits), halving radix passes from 8 to 4 — [RoofGS](https://arxiv.org/html/2608.15785)
- Fast exponential (Schraudolph's method): I = floor(P·2^23·log2(e) + 2^23·(127 − 0.045677)), reinterpreted as a float; valid because after opacity culling P lies in [−ln 255, 0]; relative error about 3%, with a per-pixel colour error bound of about 0.03 independent of how many Gaussians are blended — [RoofGS](https://arxiv.org/html/2608.15785)
- Dual-pixel evaluation: each thread shades two vertically adjacent pixels from one attribute load, the second exponent obtained incrementally from the first — [RoofGS](https://arxiv.org/html/2608.15785)
- Kernel fusion: projection, tile duplication and key generation in one kernel, cutting front-end global memory transactions from five to two per primitive — [RoofGS](https://arxiv.org/html/2608.15785)
- Numbers (RTX 4090): mean 1,423 fps at 1080p and 600 fps at 4K against 158 and 47 for 3DGS; the abstract says 61 to 616 fps at 4K, which the table does not match. No per-technique ablation and no comparison with FlashGS-class baselines were found by the extraction — [RoofGS](https://arxiv.org/html/2608.15785)

**K7. From ex(p) to poly: Gaussian Splatting with Polynomial Kernels** — Joerg H. Mueller, Martin Winter, Markus Steinberger (Huawei; TU Graz). arXiv:2603.18707, 19 Mar 2026. No venue or code stated. — [arXiv](https://arxiv.org/abs/2603.18707)
- Replaces exp(−x/2) (x = squared Mahalanobis distance) with a ReLU-clamped polynomial; the first-order version is a clamped line that reaches exactly zero at x = 4.386, i.e. support ends at 2.1 sigma instead of the 3.3 sigma of standard 3DGS. The extraction gave coefficients −0.176 and 0.773; for the zero to fall at 4.386 these must be slope −0.176 and intercept 0.773 (the extraction had the labels the other way round) — [Mueller et al.](https://arxiv.org/html/2603.18707)
- Opacity-aware bound in closed form, and a universal opacity-independent bound sqrt(−c0/c1) that can be precomputed — [Mueller et al.](https://arxiv.org/html/2603.18707)
- Frame time with the linear kernel: vanilla+StopThePop culling 2.52 to 2.08 ms, gsplat 1.94 to 1.62, Faster-GS 1.43 to 1.30, Vulkan viewer 1.51 to 1.26 (all RTX 5090), MetalSplatter on an M1 Ultra 9.93 to 8.19 ms (CPU frame time) — [Mueller et al.](https://arxiv.org/html/2603.18707)
- Most of the gain is the tighter culling, not the cheaper arithmetic: Faster-GS with the kernel but without the tighter bound was slightly slower (1.447 against 1.427 ms) — [Mueller et al.](https://arxiv.org/html/2603.18707)
- Quality on models trained with the exponential and rendered with the line: PSNR 27.32 to 26.46 on average (kitchen 31.62 to 29.71); retrained, 27.13 — [Mueller et al.](https://arxiv.org/html/2603.18707)

**K8. AbacusGS: Gaussian Splatting without Per-Splat Sorting** — Jiacheng Ding, Yanliang Qi, Cong Guo (University of Memphis), Peihua Mai (NUS). arXiv:2611.01534, 1 Nov 2026. No venue. Code "will be released". — [arXiv](https://arxiv.org/abs/2611.01534)
- Splats are Morton-sorted into octree leaves of at most 128; each leaf stores its splats in ascending order along one fixed axis (principal eigenvector of the directions from the training cameras to the box). Per frame, only visible boxes are sorted by centroid depth, and one dot product per box picks forward or reverse reading — [AbacusGS](https://arxiv.org/html/2611.01534)
- In the hardware-rasteriser viewer each box is one indirect draw (20 bytes); no per-splat index buffer is built. Items sorted per frame fall from 2,058k to 35k — [AbacusGS](https://arxiv.org/html/2611.01534)
- The order is approximate. Without fine-tuning the model to the order, PSNR falls 1.27 dB on average; after 3,000 fine-tuning steps the loss is 0.13 dB — [AbacusGS](https://arxiv.org/html/2611.01534)
- Numbers (RTX 6000 Ada, OpenGL viewer with CPU ordering): ordering 24.1 ms of a 26.8 ms frame for per-splat sort against 4.6 ms of a 6.0 ms frame. The authors state the CUDA tile variant gains less where a GPU radix sort is already fast. Dynamic splats and instancing are not discussed — [AbacusGS](https://arxiv.org/html/2611.01534)

**K9. SteadySplats: Resampling of Low-Variance Gaussians for High-Fidelity Stochastic Rendering** — Felix Windisch, Thomas Köhler, Lukas Radl, Markus Steinberger (TU Graz), Chris Wyman (NVIDIA), Georgios Kopanas (Google DeepMind), Bernhard Kerbl (University of Copenhagen). arXiv:2610.05576, 4 Oct 2026. No venue or code stated. — [arXiv](https://arxiv.org/abs/2610.05576)
- Base renderer: unsorted hardware rasterisation with a Z-buffer; each fragment is kept as opaque if a random number is below its alpha, nearest survivor wins (stochastic transparency, one sample per pixel), Vulkan — [SteadySplats](https://arxiv.org/html/2610.05576)
- Each pixel keeps up to K (default 4) recently sampled, de-duplicated Gaussians with depth and occlusion factor; samples from a 4-pixel neighbourhood are re-weighted to the target pixel (self-normalised importance sampling). Temporal reuse reduces to an exponential moving average with history weight 0.70, with soft rejection of outlier history in YCoCg and per-primitive spatio-temporal blue noise — [SteadySplats](https://arxiv.org/html/2610.05576)
- A training-time loss lowers colour variance among Gaussians along a ray (15k fine-tune iterations) — [SteadySplats](https://arxiv.org/html/2610.05576)
- Numbers: on camera paths, average PSNR against sorted rendering 18.3 dB for StochasticSplats (2025 baseline), 22.0 with its temporal filter, 31.4 for this method, 35.1 with temporal reuse. Claimed faster than sorted alpha blending for K under 14 on an RTX 5090, but no absolute fps or ms were found — [SteadySplats](https://arxiv.org/html/2610.05576)
- Stated limits: no longer unbiased; the occlusion buffer is not reprojected under motion — [SteadySplats](https://arxiv.org/html/2610.05576)

**K10. Gaussian Stippling: Efficient Sorting-Free 3D Gaussian Rendering through Hybrid Sampling and Spatiotemporal Reconstruction** — Zijian Huang, Suiliang Mai, Chuankun Zheng, Yuan Meng, Yuchi Huo (Zhejiang University). arXiv:2609.38488, 29 Sep 2026. No venue or code stated. — [arXiv](https://arxiv.org/abs/2609.38488)
- Two ways to turn a splat into opaque depth-tested samples: primitive-based (draw a Poisson number of point samples per splat, as in Gaussian Point Splatting; cost grows with samples) and fragment-based (rasterise the footprint and accept each fragment with probability alpha, as in StochasticSplats; cost grows with coverage). A fitted linear score in opacity and log2 of footprint area routes each splat to one stream — [Gaussian Stippling](https://arxiv.org/html/2609.38488)
- A U-Net reconstructs the image from 10 channels per frame (colour, alpha, Mahalanobis distance, opacity, 2D covariance, inverse depth) over the current and 3 reprojected frames; the small model has 34,179 parameters and takes 1.78 ms (hardware for that figure not stated) — [Gaussian Stippling](https://arxiv.org/html/2609.38488)
- Numbers: 540p on a vivo X300 Pro (MediaTek Dimensity 9500): 92.6 fps at 1 sample without the network, 73.2 with it, against 53.3 for StochasticSplats, 7.15 for a sorted GL viewer. Desktop 1080p: 880 to 1,024 fps renderer only, 283 to 305 with the small network. Quality with the small network is below sorted rendering (Mip-NeRF 360 27.72 against 28.90 dB) and the paper says it can over-smooth thin structures — [Gaussian Stippling](https://arxiv.org/html/2609.38488)

**K11. Gaussian Point Splatting** — Joris Rijsdijk, Christoph Peters, Michael Weinmann, Ricardo Marroquim. ACM Transactions on Graphics 45(4) (SIGGRAPH 2026), July 2026. Code: https://github.com/JorisAR/gaussian-point-splatting (BSD 3-Clause). Project page and repository README read; the paper itself was NOT read. — [Project page](https://momentsingraphics.de/Siggraph2026.html)
- Samples pixel-sized opaque points from the Gaussians and splats them to a framebuffer with 64-bit atomics (stochastic transparency, no sort), with hierarchical frustum and occlusion culling; only "slight noise and differences in aliasing" against standard splatting — [Project page](https://momentsingraphics.de/Siggraph2026.html)
- Implementation is CUDA; culling uses a Gaussian BVH and a depth mip chain; there is a temporal-reuse post-process. Demo of over 425M Gaussians interactive on an RTX 4070 Ti SUPER; test scenes of 25M, 30M and 106M. No frame times given on the page or README — [Repository](https://github.com/JorisAR/gaussian-point-splatting)

**K12. Depth Peeling for High-Fidelity Gaussian-Enhanced Surfel Rendering (DP-GES)** — Keyang Ye, Hongzhi Wu, Kun Zhou (Zhejiang University). arXiv:2605.25345, 25 May 2026. No venue or code stated. — [arXiv](https://arxiv.org/abs/2605.25345)
- Scene = mostly opaque 2D disc surfels with a soft rim (alpha = min(1, 30·G)) plus Gaussians for detail. Surfels go through the ordinary Z-buffer; three surfel layers are depth-peeled in two passes, giving per-pixel layer depths and transmittances; Gaussians are then splatted unsorted and additively, each weighted by the transmittance of the layer it falls in, and discarded beyond the third layer — [DP-GES](https://arxiv.org/html/2605.25345)
- View-consistent by construction (no global sort, so no popping); the soft rim removes the hard-clip aliasing of the earlier GES. 472 fps at 1080p on an RTX 4090 (Mip-NeRF 360 average). Fails on genuinely semi-transparent objects. Four layers gave negligible gain at a large cost — [DP-GES](https://arxiv.org/html/2605.25345)

**K13. Mobile-4DGS: Unified Static-Dynamic Real-time Mobile Gaussian Splatting** — Xiaobiao Du, Zhen Fang, Tianqing Zhu, Richard Hartley, Xin Yu. arXiv:2610.05289, 4 Oct 2026 (journal extension of Mobile-GS and Flux-GS; journal not named). Code: https://xiaobiaodu.github.io/mobile-4dgs-project/ — [arXiv](https://arxiv.org/abs/2610.05289)
- Depth-Order Certificate: the previous sort is reused when a bound on how far quantised depth keys can have moved is under half the smallest key gap in the committed list (exact mode), or under a budget proportional to mean splat radius (relaxed mode). On reuse there is no re-projection for sorting, no counting sort, no merge and no index upload. Static and dynamic splats are sorted separately (stable counting sort over 2^16 keys) and merged — [Mobile-4DGS](https://arxiv.org/html/2610.05289)
- The exact certificate almost never fires: 0.6% reuse, and it was slower than no reuse (104.1 against 81.3 ms of sort work per second). The relaxed mode gave 81% reuse and 13.9 ms per second, with ordering drift of 0.44 mean radii — [Mobile-4DGS](https://arxiv.org/html/2610.05289)
- WebGL renderer with a CPU worker sort; 130 to 143 fps on Snapdragon 8 Gen 3 for 0.27M to 0.46M splats; 47 fps on an iPhone 14 for a 286k-splat dynamic scene — [Mobile-4DGS](https://arxiv.org/html/2610.05289)

**K14. TileSkipper: Region-Adaptive Tile Pruning for 3D Gaussian Splatting** — Jingxing Li, Yongjae Lee, Deliang Fan (Arizona State), Abhay Kumar Yadav, Cheng Peng, Rama Chellappa (Johns Hopkins). arXiv:2610.09343, 7 Oct 2026. Code promised on acceptance. — [arXiv](https://arxiv.org/abs/2610.09343)
- A static one-byte-per-Gaussian policy chooses the alpha threshold at which that Gaussian's footprint is cut for tile enumeration only (multipliers 1 to 8 on 1/255); blending arithmetic is unchanged. Chosen offline by measuring pair savings against an isolated-deletion error proxy and validating on held-out views — [TileSkipper](https://arxiv.org/html/2610.09343)
- Gains are small: 1.009x to 1.121x on renderers that already have opacity-aware bounds; 1.088x at standard resolution and 1.238x at 3840 wide on a fixed AccuTile setup, at −0.007 and −0.023 dB (RTX 5000 Ada) — [TileSkipper](https://arxiv.org/html/2610.09343)

**K15. QuadBox: Accelerating 3D Gaussian Splatting with Geometry-Aware Boxes** — Xinze Li, Bohan Yang, Pengxu Chen, Yiyuan Wang, Hongcheng Luo, Wentao Cheng, Weifeng Su. arXiv:2605.04844, 6 May 2026. Code: https://github.com/Powertony102/QuadBox — [arXiv](https://arxiv.org/abs/2605.04844)
- Covers the projected ellipse with four axis-aligned boxes derived from the opacity-aware bounding box and a closed-form stretch factor f = sqrt(1 − b²/(ac)); a single-pass column scan finds the covered tiles using interval tests only — [QuadBox](https://arxiv.org/html/2605.04844)
- 1.85x over vanilla 3DGS, but only a few percent over the opacity-aware box it starts from (A100, Mip-NeRF 360: 302 to 322 fps; RTX 4090 ablation: 425 to 460 fps), with slightly lower PSNR on several scenes. Not compared with exact ellipse-tile tests (Speedy-Splat, FlashGS) — [QuadBox](https://arxiv.org/html/2605.04844)

**K16. TileGS: Tile-Local Depth Binning for Gaussian Splatting Rasterization** — Wei Tan, Matias Turkulainen, Lauri Ilola, Hamed Rezazadegan Tavakoli, Juho Kannala (Aalto, Nokia). Pacific Graphics 2026 / Computer Graphics Forum 45(7); arXiv:2609.03613, 3 Sep 2026. Code not stated. — [arXiv](https://arxiv.org/abs/2609.03613)
- Each tile's entries are counted and scattered into 64 log-spaced depth bins keyed (tile, bin); bins are rasterised front to back; segments flagged by size rules (e.g. length 320 or more, or 45% of the tile) are exactly re-sorted, within a global repair budget of a quarter of all entries. Without repair the error reached 2.03 dB — [TileGS](https://arxiv.org/html/2609.03613)
- Raster kernel 1.44x faster on an RTX 4090 but only 1.069x end to end (1.094x on an RTX 1000 Ada laptop), because bin construction and repair eat most of the gain; image matches gsplat within 0.001 dB — [TileGS](https://arxiv.org/html/2609.03613)

**K17. WebSplatter: Enabling Cross-Device Efficient Gaussian Splatting in Web Browsers via WebGPU** — Yudong Han, Weichen Bi, Yun Ma (Peking University), Chao Xu, Xiaodan Ye, Zilong Dong (Alibaba). arXiv:2602.03207, 3 Feb 2026. No venue. Anonymous code link in paper. — [arXiv](https://arxiv.org/abs/2602.03207)
- GPU radix sort without global atomics: four 8-bit passes on 32-bit depth, each a local histogram, a hierarchical Blelloch prefix scan with one dispatch per level, and a scatter to base + workgroup prefix + local rank. Drawing is instanced quads on the hardware rasteriser with quad size from sqrt(ln(255·opacity)) — [WebSplatter](https://arxiv.org/html/2602.03207)
- Device numbers are listed under the second question.

**K18. SHARP-GS: Scalable High-fidelity Accelerated Rendering Pipeline for Ultra-high Resolution 3D Gaussian Splatting** — JunRan Ding, WeiHang Liu, YuKe Li, Yizhou Wang, Antong Li, Qihan Ding, Xin Lou, Jingyi Yu (ShanghaiTech). SIGGRAPH 2026 Conference Papers, DOI 10.1145/3799902.3811090, 19 Jul 2026. Code: https://github.com/dingjr7/SHARP-GS. Repository README only; paper NOT read. — [ACM](https://dl.acm.org/doi/10.1145/3799902.3811090)
- Three techniques named: resolution-aware adaptive binning (tile size chosen to hold the overlap factor constant, plus sub-tile culling), Morton-ordered memory layout, and forward differencing to replace per-pixel Gaussian evaluation with incremental updates. Claimed average 2.55x at 8K, over 250 fps; test machine RTX 4090 — [Repository](https://github.com/dingjr7/SHARP-GS)

#### Screening log (Stage 1): titles or abstracts screened, one-line verdicts

Kept (above): 2606.00352, 2611.12319, 2607.17842, 2607.03390, 2606.16566, 2608.15785, 2603.18707, 2611.01534, 2610.05576, 2609.38488, Gaussian Point Splatting, 2605.25345, 2610.05289, 2610.09343, 2605.04844, 2609.03613, 2602.03207, SHARP-GS.

Read (abstract or full text) and dropped or parked — all from the [arXiv listing](https://export.arxiv.org/api/query?search_query=abs:%22gaussian+splatting%22+AND+abs:rasterization&sortBy=submittedDate) unless linked:
- 2603.11531 Mobile-GS (full text read): sort-free weighted blend C = (1−T)·Σc·α·w / Σα·w with w = φ² + φ/d² + exp(s_max/d), φ and opacity from per-scene MLPs; 74 to 127 fps on Snapdragon 8 Gen 3 at about 0.5M splats. Parked: needs per-scene training and a weighted average cannot make an opaque front surface hide what is behind it — [Mobile-GS](https://arxiv.org/html/2603.11531)
- 2601.19233 UniMGS (full text read): triangles and Gaussian fragments alpha-blended in one pass, triangles with 4-sample coverage, Gaussians bound to 8 proxy-mesh faces by ray casting. Parked: no fps, no hardware, sorting structure not described — [UniMGS](https://arxiv.org/html/2601.19233)
- 2604.18980 AdaGScale (DAC 2026; abstract only): per-view shrink of each Gaussian for the tile test only, 13.8x over vanilla 3DGS at about 0.5 dB loss on city scenes. Parked: lossy, superseded in framing by TileSkipper — [AdaGScale](https://arxiv.org/abs/2604.18980)
- 2611.15153 MatrixSplat; 2604.02120 GEMM-GS; 2605.17855 Tensor Cores: reformulate blending as matrix multiply for NVIDIA Tensor Cores. Drop: hardware-specific, no Apple equivalent in compute shaders.
- 2609.30741 From Mono to Stereo (abstract only): render one eye, reproject, re-render disoccluded regions; 15.5 to 28.8% saved, up to 1.3 dB loss. Drop unless VR stereo becomes a target.
- 2609.02352 Atlas (abstract only): city-scale VR accelerator co-design with stereo rasterisation and temporal LoD search. Drop: custom hardware.
- 2609.25604 Ultra-fast neural denoising for stochastic splatting (abstract only): temporal neural denoiser for stochastic 2DGS; still a PSNR gap to sorted. Parked with the stochastic cluster.
- 2605.13855 SparseOIT (abstract only): training-side OIT reconstruction. Drop: training.
- 2608.07760 XClipGS (abstract only): closed-form per-pixel clipping of a Gaussian by a plane (footprint times a Gaussian CDF), over 650 fps. Parked: only useful for cut-away effects.
- 2603.23891 FilterGS (abstract only): parallel LoD selection without tree traversal plus Gaussian shrinking. Drop: large-scene LoD trees, we have per-instance lattices.
- 2610.28615 KoalaGS; 2610.03162 Budgeted-GS: continuous LoD by importance ordering or moment-matched trees. Drop: LoD construction, other researcher's scope.
- 2605.04509 CoherentRaster: light-field display interlacing. Drop.
- 2604.07177 Splats under Pressure: energy/fps study by under-clocking one GPU. Drop: no pipeline idea.
- 2606.11529 XPR: cross-platform differentiable renderer via XLA. Drop.
- 2606.30017 Flux-GS: SH compression and pruning for mobile. Drop: training/compression.
- 2607.13808 Bake It Till You Make It: textured 2D surfels with atlas, 2,700 to 4,400 fps on hardware rasteriser. Drop for this subtopic (representation/training), possibly relevant to another subtopic on textured splats.
- 2603.29394 AA-Splat; 2608.21828 alias-free 4D; 2603.06989 MipSLAM: anti-aliasing inside feed-forward, 4D or SLAM training. Drop.
- 2604.10223, 2603.01158 FLICKER, 2611.04804 GSPIM, 2608.13143 ProbSplat, 2611.02365 SCARF, 2601.06831 SARA, 2607.15951 graph processor: custom silicon accelerators. Drop.
- 2606.30869 GRay, 2601.20429 GRTX, 2610.13498, 2603.23637, 2608.17298, 2611.11586, 2604.24994 Power Foam, 2608.17682: ray tracing of Gaussians or other primitives. Drop: not rasterisation.
- 2611.22240 Cross3DGS, 2611.27525 PennyGS, 2610.34233 BoundedGS, 2602.09999 Faster-GS, 2611.22059, 2606.15924 TurboGS, 2605.13794 BlitzGS, 2610.02851 ByteSplat: training speed. Drop.
- 2601.15431 SplatBus (viewer plumbing), 2601.19310 ClipGS-VR, 2608.04475 Super-Gaussian, 2602.01674 VRGaussianAvatar, 2609.38525 VR quality study, 2607.20325 MR-Compare, 2610.37172 DomeGS: VR applications without a new rasteriser. Drop.
- 2605.11489 3DGS^3 (super sampling and frame interpolation for large scenes): post-process, not rasterisation. Drop (title only).
- 2607.14513 texture-codec compression, HPG 2026 poster "Leveraging Hardware-Based Compression for Gaussian Splatting", 2610.17605, 2609.29041, 2607.26525, 2601.14821: compression. Drop.
- 2603.02887, 2605.15010, 2605.18334, 2603.19834, 2607.10489, 2611.12716: alternative kernels or primitives motivated by reconstruction quality. Drop.
- About 480 further titles (SLAM, avatars, feed-forward reconstruction, medical, robotics, semantics, streaming, 4D, RF/beamforming, compression) dropped on title.

### Inferences

Mapping onto our renderer (Swift + Metal, compute-only, depth-sorted list split top-down into tile lists, one thread per pixel in 16x16 thread groups):

- **Chunked blending of dense tiles (K1, K2, K3) is the best-supported idea and the one that addresses a recorded weakness.** docs/performance-notes.md measures one thread at about 15 million list items a second, and the tile-size fallback ends with "the whole screen becomes one tile". Splitting a long tile list into contiguous depth chunks, blending each from T = 1 into a per-pixel (C, T) and compositing in order would turn that walk into many short ones, which is the regime the notes found nearly free. Costs and risks: (a) a partial (C, T) buffer per chunk per pixel; (b) early termination no longer comes free, so it needs K2's saturation flag or a front-chunks-first schedule; (c) our G-buffer picks "the splat that carries the pixel past half opacity", which a chunk cannot identify without its incoming transmittance, so each chunk would have to record several candidate crossings or a second pass would resolve it; (d) the reorder window would not see across chunk boundaries. None of the three papers has outputs like (c) or (d). Gains in the papers are concentrated in imbalanced scenes (2.9x) and small in balanced ones (1.03 to 1.12x), so this should be measured on the galaxy at far zoom before building.
- **HiGS's bin-then-sort-per-macro-tile contradicts two "ruled out" entries on their face** (atomic-free scatter into per-region ranges, then per-region sort). It avoids our measured failure mode by sorting segments with a parallel block sort and merge tree rather than one thread per region, and by using per-group local histograms instead of atomics. But our measurement that scattered writes cost 2.7x a radix pass per element is a property of the Apple GPU that HiGS (NVIDIA only) does not test. I would not port the partitioning; the work-issue rule is separable and is the part worth taking.
- **Tile-relative coordinates and half precision (K1, K5)**: both papers evaluate the Gaussian in a tile-local frame, and Local-GS quantifies the precision gain. Metal has native half types, so tile-local evaluation is a precondition for trying half-precision per-pixel maths. Cheap to prototype in the raster kernel if tile entries already carry or can derive a tile-relative centre; the six-coefficient hoisted form would enlarge tile entries, which costs memory traffic in a design where each pixel thread fetches its own splats (we have no equivalent of CUDA's cooperative shared-memory fetch).
- **Sub-tile culling (K5 strip masks, K1 32-tile masks, K18)**: we already choose tile size adaptively down to 4 pixels, which gets most of this benefit by another route. It would only matter when the tile size is forced large. Whether Metal compute kernels expose SIMD-group voting comparable to `__all_sync` on Apple GPUs was not checked.
- **Cheaper kernel (K6 fast exp, K7 clamped line)**: because our splats are generated from models and not trained, the retraining loss in K7 does not apply; we can author for any kernel. A clamped line that reaches zero at the footprint edge removes both the exp and the discontinuity at our `--cutoff`, and it is the only idea here with a Metal measurement (20% on MetalSplatter, a different architecture from ours). Risk: it changes the look of soft edges, and with the palette post effect small alpha changes can move a pixel across a palette boundary; it needs an image comparison on the authored models, not a PSNR number. K7's own ablation says the gain is from the smaller support; we already cut at r² = 4, so expect less than their 10 to 20%.
- **Forward differencing or dual-pixel evaluation (K6, K18)**: plausible on Apple GPUs given the note that per-thread state in vector registers is cheap, but neither paper isolates its gain, so the benefit is unknown.
- **Temporal reuse (K3, K4)**: our moving frames are dominated by splat-scaled passes, so skipping sort and list building on sub-frames (K3) attacks the right cost, but it requires predicted camera motion, lengthens lists by up to 2.4x in the paper, and assumes splats do not move, which is false for our instances and skinned models. K4's occlusion test is the same idea as our `--occlusion-culling`, with two differences worth testing against the recorded dead end: it forward-warps last frame's depth to the new view instead of widening a margin by on-screen motion (the widening is what erased our 20% gain), and it always keeps splats that contributed last frame. K4 still loses about 0.5 dB, so it does not remove the missing-splat risk.
- **Box-level ordering (K8)**: our GPU radix sort is already about 1.4 ms per pass on 3 million, and K8's authors say the gain shrinks where the sort is fast. The 1.27 dB loss without fine-tuning is for photo-trained models; for lattices of coplanar splats on one triangle the within-group order matters little, so sorting triangles or clusters instead of splats might be nearly exact for mesh-bound models. That is speculation with no paper behind it, and the tile splitter still needs a per-splat ordered stream.
- **Tile-test variants (K14, K15, K16)**: all overlap what we have. Our exact ellipse test is already tighter than QuadBox's four boxes; the cost we recorded is the footprint fetch per entry, which QuadBox does not remove. TileSkipper's per-splat cut-off could be an authoring-time attribute, but its gains are single-digit percent. TileGS is "bin first, order afterwards" with a repair pass, the family the notes ruled out, and nets 7 to 9%.

### Gaps

- Gaussian Point Splatting and SHARP-GS papers were not read (project page and READMEs only); their algorithms and numbers above are incomplete.
- No per-technique ablation was found for RoofGS, so the fast exponential and dual-pixel evaluation have no isolated speed-up figure.
- HPG 2026, I3D 2026, Eurographics 2026, CVPR 2026, ECCV 2026, SIGGRAPH Asia 2026 and IEEE VR 2026 proceedings were not enumerated directly; coverage relies on arXiv plus one web search. A CVPR 2026 mobile framework named SeeLe surfaced in a search snippet but was not verified (it may be a 2025 preprint).
- Google Scholar was not queried.

## Which target mobile/tile-based GPUs, Apple silicon, Metal, WebGPU or VR, and what did they measure?

### Takeaway

Nothing in 2026 targets Metal or Apple's tile-based GPUs as a design point; Apple devices appear only as test machines for WebGPU, WebGL or Metal viewers that draw hardware quads. The mobile papers either remove the sort (stochastic or weighted blending) or avoid re-sorting (order certificates, stored order), because their sorts run on the CPU or in slow browser compute.

### Cited Findings

- WebSplatter, garden scene (5.83M splats), median frame time: MacBook Air M4 63.7 ms in Chrome and 68.6 ms in Safari; MacBook Pro M1 112.0 ms; RTX 3070 9.5 ms. Sort stage alone: 15.0 ms on the M4 (Safari), 19.0 ms on the M1, 2.3 ms on the RTX 3070. iPhone 15 Pro Max (Safari), 1.06M-splat scene: 38.5 ms. Resolution not stated; V-Sync on — [WebSplatter](https://arxiv.org/html/2602.03207)
- Polynomial kernel paper: MetalSplatter on an M1 Ultra, 9.93 to 8.19 ms CPU frame time (20%) from the clamped-line kernel with tighter bounds — [Mueller et al.](https://arxiv.org/html/2603.18707)
- Mobile-4DGS: WebGL with CPU-worker sort; iPhone 14 (A15) 47 fps on a 286k-splat dynamic scene; Snapdragon 8 Gen 3 130 to 143 fps at 0.27M to 0.46M splats — [Mobile-4DGS](https://arxiv.org/html/2610.05289)
- Gaussian Stippling: vivo X300 Pro (Dimensity 9500) at 540p, 92.6 fps sort-free at one sample, 73.2 with the reconstruction network on the NPU; an appendix reports about 30 fps at 720p on an iPhone 13 Pro as future work — [Gaussian Stippling](https://arxiv.org/html/2609.38488)
- Mobile-GS: Vulkan on Snapdragon 8 Gen 3, 74 fps steady state (127 cold) at about 0.5M splats; quantised sorted 3DGS on the same phone 8 fps — [Mobile-GS](https://arxiv.org/html/2603.11531)
- TemporalGS notes that on a WebGPU viewer its gain is limited because the depth buffer it needs is float16 — [TemporalGS](https://arxiv.org/html/2607.03390)
- Cross3DGS (17 Nov 2026) is a Vulkan trainer that reaches Apple GPUs through MoltenVK, with 16x16 tiles; it is training-side and was not read beyond a search summary — [Cross3DGS](https://arxiv.org/abs/2611.22240)
- VR: SHARP-GS states a goal of 120 Hz stereo at 4K to 8K but the README shows no headset benchmark; From Mono to Stereo reports 15.5 to 28.8% time saved by reprojecting one eye (abstract only); Atlas is a hardware co-design (abstract only) — [SHARP-GS repo](https://github.com/dingjr7/SHARP-GS); [arXiv listing for 2609.30741](https://arxiv.org/abs/2609.30741); [arXiv listing for 2609.02352](https://arxiv.org/abs/2609.02352)

### Inferences

- On the one comparable stage, WebSplatter's GPU sort takes 15 to 19 ms for 5.8 million keys on M-series laptops in a browser (four passes). Our notes record about 1.4 ms per pass for 3 million on an M5, i.e. roughly 5.5 ms for the same job at four passes. The devices and APIs differ, so this is only a rough indication that our sort is not the place 2026 papers can help.
- The mobile literature's reason for going sort-free (CPU or browser sorts taking most of the frame) does not hold for us.

### Gaps

- No 2026 paper measuring a compute-shader tile rasteriser on Apple silicon was found, so every desktop speed-up above is NVIDIA-specific and unverified for our GPU.
- No 2026 paper was found on tile-based deferred GPU behaviour (tile memory, hidden surface removal) for splats.

## Which address popping, sort-order error, sort-free/weighted/stochastic transparency, or anti-aliasing at render time?

### Takeaway

2026 work on ordering is almost entirely sort-free: stochastic transparency with resampling or a learned reconstruction (SteadySplats, Gaussian Stippling, Gaussian Point Splatting), learned weighted blending (Mobile-GS), or opaque surfels with depth peeling (DP-GES). No 2026 paper was found that improves per-pixel ordering inside a sorted tile rasteriser, and none proposes a new render-time anti-aliasing filter.

### Cited Findings

- Stochastic transparency removes the sort and is view-consistent, but at one sample per pixel the raw result is about 18 dB against sorted rendering on camera paths; SteadySplats' per-pixel sample reuse brings that to 31.4 dB and 35.1 dB with temporal accumulation, at the cost of bias and a K-entry buffer per pixel — [SteadySplats](https://arxiv.org/html/2610.05576)
- Gaussian Stippling reaches 880 to 1,024 fps at 1080p for the sort-free renderer alone on desktop, but needs a learned reconstruction that over-smooths thin structures and sharp visibility transitions — [Gaussian Stippling](https://arxiv.org/html/2609.38488)
- Gaussian Point Splatting renders by atomically writing opaque point samples, with only "slight noise and differences in aliasing" claimed — [Project page](https://momentsingraphics.de/Siggraph2026.html)
- DP-GES gets view-consistent, popping-free results from opaque surfels in a Z-buffer plus three peeled layers that modulate unsorted additive Gaussians; it fails on truly semi-transparent content — [DP-GES](https://arxiv.org/html/2605.25345)
- Mobile-GS's weighted order-independent blend needs learned per-view opacity to suppress see-through artefacts; removing that module costs 0.44 dB — [Mobile-GS](https://arxiv.org/html/2603.11531)
- Approximate orders and what they cost: AbacusGS box order −1.27 dB untuned; TileGS depth bins up to −2.03 dB without repair; Mobile-4DGS relaxed order reuse drifts 0.44 mean radii — [AbacusGS](https://arxiv.org/html/2611.01534); [TileGS](https://arxiv.org/html/2609.03613); [Mobile-4DGS](https://arxiv.org/html/2610.05289)
- RoofGS notes that with a quantised depth key, order ambiguity is confined to Gaussians in the same depth bin (19 bits at 1080p) — [RoofGS](https://arxiv.org/html/2608.15785)
- HiGS states it did not test per-pixel sort queues or antialiasing — [HiGS](https://arxiv.org/html/2606.00352)
- Anti-aliasing papers found in 2026 (AA-Splat, alias-free 4D, MipSLAM) put Mip-Splatting-style filters into feed-forward, 4D or SLAM training rather than changing the render-time filter (abstracts or titles only) — [AA-Splat](https://arxiv.org/abs/2603.29394)

### Inferences

- DP-GES is the closest conceptual match to our content: our splats are already flat, surface-aligned and mostly opaque, i.e. surfels. Its lesson is that for such content a nearest-hit depth test plus a thin blended rim is enough and is view-consistent by construction. In our compute rasteriser the analogue is a per-pixel nearest-K selection by exact ray depth, which is what the reorder window already does over four entries; the papers offer no cheaper way to do that inside a sorted tile walk. Dropping the sort entirely would also drop front-to-back early termination, which our dense scenes depend on.
- Stochastic transparency has little variance where alpha is near 0 or 1, so for hard-edged opaque splats the noise would be confined to edges; but any residual temporal noise would be amplified by a palette-quantising pixel-art pass, and the methods lean on temporal accumulation or a neural network. Gaussian Point Splatting additionally relies on 64-bit atomics (availability in Metal not checked) and on atomic scattered writes, which our notes measured as slow on this GPU. I rate the stochastic family as not cheap for us.
- The finding in our notes that 24-bit keys do not reduce order error (it comes from centre-depth sorting) is consistent with RoofGS treating key quantisation as harmless; no 2026 paper contradicts it.

### Gaps

- No 2026 successor to StopThePop-style per-pixel resorting or to hybrid-transparency in a tile rasteriser was found; the search may have missed work that does not use "popping" or "sorting" in the abstract.
- SteadySplats gives no absolute frame times in the part of the paper that was read.

## Which ideas are cheap for us to adopt given our existing pipeline, and which are already covered or contradicted by docs/performance-notes.md?

### Takeaway

Cheap and worth a measurement: tile-relative coordinates in the raster kernel, a finite-support non-exponential kernel, and a forward-warped depth test for the existing occlusion culling. Medium cost with the clearest upside: chunked blending of over-long tile lists. Most of the rest is either already in the renderer in another form or belongs to families the notes ruled out.

### Cited Findings

Ranked by my estimate of value for effort (the ranking is inference; the facts cited are from the papers).

| Idea | Source | Evidence in the paper | Status against our renderer |
| --- | --- | --- | --- |
| Split long tile lists into depth chunks, blend in parallel, composite partials | [HiGS](https://arxiv.org/html/2606.00352), [Ryu and Yoo](https://arxiv.org/html/2611.12319), [CaT-GS](https://arxiv.org/html/2607.17842) | 2.93x blending on imbalanced scenes, 1.03 to 1.12x on balanced; image within 0.0015 dB | New. Targets the single-thread list walk the notes identify. Medium cost; G-buffer and reorder window need design work |
| Tile-local coordinates (and then half precision) | [Local-GS](https://arxiv.org/html/2606.16566), [HiGS](https://arxiv.org/html/2606.00352) | Error bound 3.81 to 2.44e-4 at 4K; hoisting alone 1.41x on one scene | New, small change to the raster kernel |
| Finite-support clamped-line kernel | [Mueller et al.](https://arxiv.org/html/2603.18707) | 10 to 20% frame time incl. 20% on a Metal viewer; gain mostly from smaller support | New; no retraining issue for authored splats; visual check needed with palette effect |
| Forward-warp last frame's depth for occlusion culling; always keep last frame's contributors | [TemporalGS](https://arxiv.org/html/2607.03390) | 1.25 to 2.4x with about 0.5 to 0.7 dB loss | Refines our off-by-default occlusion culling; does not remove the missing-splat risk |
| Schraudolph fast exp; two pixels per thread with incremental exponent; forward differencing | [RoofGS](https://arxiv.org/html/2608.15785), [SHARP-GS repo](https://github.com/dingjr7/SHARP-GS) | No isolated numbers | New, cheap to try, benefit unknown |
| Reuse sort and tile lists across a group of frames by binning swept footprints | [CaT-GS](https://arxiv.org/html/2607.17842) | 22 to 55% of fps comes from the cache; lists up to 2.4x longer | New but assumes static splats and predictable camera; poor fit for animated instances |
| Sort boxes or clusters instead of splats | [AbacusGS](https://arxiv.org/html/2611.01534) | 4.5x where the CPU sorts; less on GPU sorts; −1.27 dB untuned | Low value: our sort is already cheap |
| Per-splat lossy cut-off byte | [TileSkipper](https://arxiv.org/html/2610.09343) | 1.01 to 1.12x | Overlaps `--cutoff`; marginal |
| Four-box tile cover | [QuadBox](https://arxiv.org/html/2605.04844) | A few percent over an opacity-aware box | Already exceeded by our exact ellipse test |
| Adaptive tile size to hold overlap constant | [SHARP-GS repo](https://github.com/dingjr7/SHARP-GS) | Not isolated | Already done (tile size chosen on the GPU per camera move) |
| Bin by tile then order within tile, with repair | [TileGS](https://arxiv.org/html/2609.03613) | 1.07 to 1.09x end to end | In the family the notes ruled out ("sorting each tile's list separately") |
| Per-region local-histogram scatter then per-region sort | [HiGS](https://arxiv.org/html/2606.00352) | Sort under 0.08 ms on NVIDIA Blackwell | Conflicts with our measured scatter cost; unverified on Apple GPUs |
| Order-reuse certificate | [Mobile-4DGS](https://arxiv.org/html/2610.05289) | Exact mode 0.6% reuse, slower than none | Not useful |
| Stochastic or weighted sort-free blending | [SteadySplats](https://arxiv.org/html/2610.05576), [Gaussian Stippling](https://arxiv.org/html/2609.38488), [Mobile-GS](https://arxiv.org/html/2603.11531) | Needs resampling, a network or per-scene training | Poor fit: noise under palette quantisation, atomics, loss of early termination |

### Inferences

- The first three rows are independent of each other and could be measured separately with `--benchmark`; the chunking idea should be tested first on the far-zoom galaxy where a few tiles hold most entries.
- Three of the kept papers (CaT-GS, RoofGS, Local-GS's Fig. 1) contain headline numbers that disagree with their own tables, and most baselines are vanilla 3DGS; expected gains over a pipeline that already has opacity-aware bounds, an exact tile test and adaptive tile size are much smaller than the headline factors.

### Gaps

- None of these ideas has been measured on an Apple GPU in a compute rasteriser, by the papers or by me; every row is a hypothesis until benchmarked.
- I did not read the renderer's Shaders.metal, only README.md and docs/performance-notes.md, so statements about what tile entries carry and how the raster kernel fetches splats are based on those two documents.
