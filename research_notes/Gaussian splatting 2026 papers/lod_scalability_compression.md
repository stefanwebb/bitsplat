# Gaussian splatting 2026: level of detail, scalability and memory at render time

Notes compiled 2026-11-23. Scope: papers first posted or published in 2026 whose contribution (or a liftable part of it) concerns LOD, merging/simplification, streaming, culling, compact runtime formats or budgeted/foveated rendering.

How to read these notes:

- **Read depth** is stated per paper. "Full text" means the arXiv HTML (or PDF) was fetched and queried; the fetch tool summarises pages through a small model, so every number below passed through one summarisation step and should be re-checked against the paper before being quoted in anything formal. For three papers the page was longer than the tool's 100,000-character window and only the first part was read (marked). "Abstract only" means exactly that. The SHLS report is the one paper whose PDF I read directly, page by page.
- **Our renderer** (for the mapping remarks): 32-byte `Splat` record (float3 position, RGBA8, short4 quaternion, half4 extents), 32-byte `Projected` record, 32-byte `BoundSplat`; GPU cull+project, 16-bit two-pass radix sort, tile lists by four rounds of 4x4 splitting in fixed 256-entry chunks, exact ellipse tile test, whole-instance frustum culling, per-instance discrete LOD for mesh-bound models (lattices at doubling spacing, coarsest level whose splats are at most `lodPixels` = 3 px apart at the instance's nearest point), previous-frame occlusion culling (off by default), base colour only (no spherical harmonics).
- Google Scholar was not used (the brief said not to fight blocking). Enumeration came from the arXiv API (five topic queries, 322 unique 2026 records; later queries were rate-limited with HTTP 429), OpenAlex (17 topic queries filtered to 2026, 455 further records), web search, and the HPG 2026 programme. About 780 titles were machine-ranked by keyword; roughly 330 titles and 45 abstracts were read by eye. The screening log at the end of the first section lists the 95 most relevant with a verdict each.

## Which 2026 papers give a LOD scheme usable without photo-based retraining (analytic merging, moment matching, hierarchical clustering, screen-size selection, smooth transitions without popping)?

### Takeaway

Three 2026 works give closed-form, image-free merge rules (NanoGS, Budgeted-GS, and the Luxar supplement), and they agree on the recipe: weight each splat by opacity times volume, match the first and second moments, and pick neighbours by a spatial structure (kNN graph, Morton buckets inside octree leaves, or bins of K). On selection, the 2026 trend is away from serial tree traversal toward per-node tests that every GPU thread can evaluate independently (FilterGS, HLoD, Budgeted-GS), and toward "any prefix of one ordered buffer is a valid LOD" (Matryoshka, KoalaGS, Learning Differentiable Hierarchies); popping is still mostly unsolved, with only MorphGS and HLoD addressing it and both needing training.

### Cited Findings

#### Kept papers for this question

| Paper | Authors | Venue / id | Date | Read depth |
| --- | --- | --- | --- | --- |
| Budgeted-GS: Real-Time Large-Scale Gaussian Splatting via Factoring LOD | Haipeng Wang (Neusoft) | arXiv 2610.03162; page header is in Eurographics CGF style (Vol. 46 Issue 2), acceptance not confirmed | 2026-10-02 | Full text, first 100k of 166k characters |
| NanoGS: Training-Free Gaussian Splat Simplification | Butian Xiong, Rong Liu, Tiantian Zhou, Meida Chen, Andrew Feng, Zhiwen Fan | arXiv 2603.16103; ECCV 2026 poster | 2026-03-17 | Full text (v1) |
| Luxar: Gaussian splatting for microscopy and scalable interactive web visualisation of multidimensional scientific data, Supplementary Document 8 "Substitutive Levels of Detail for Gaussian Splats" | not captured | bioRxiv 2026.09.22.753676 | 2026-09-28 | Search snippets only (bioRxiv returned HTTP 429 twice) |
| HLoD: Screen-Space Hierarchical Level-of-Detail Traversal for 3D Gaussian Splatting | Jan U. Müller, Jakob Sommer, Reinhard Klein (Bonn) | Computer Graphics Forum 45(7), DOI 10.1111/cgf.70636 | 2026-11-13 | Abstract + code README (Wiley returned 403) |
| FilterGS: Traversal-Free Parallel Filtering and Adaptive Shrinking for Large-Scale LoD 3D Gaussian Splatting | Yixian Wang, Haolin Yu, Jiadong Tang, Yu Gao, Xihan Wang, Yufeng Yue, Yi Yang (BIT) | arXiv 2603.23891 | 2026-03-25 | Full text |
| MorphGS: Morphing Gaussian Splatting via Cross-Level Interpolation | Hongshen Lv, Haiyang Bai, Zongqing Li, (one further author), Songzhi Su | Pacific Graphics 2026, DOI 10.2312/pg.20261027 | 2026 | Abstract only |
| Matryoshka Gaussian Splatting | Zhilin Guo et al. (12 authors) | arXiv 2603.19234; listed as ECCV 2026 in a later paper's references | 2026-03-19 | Abstract only |
| KoalaGS: Complexity-Aware Continuous Level of Detail for Gaussian Splatting | Radu Beche, Raoul de Charette | arXiv 2610.28615 | 2026-10-20 | Abstract only |
| Learning Differentiable Hierarchies in 3D Gaussian Splatting | Youqi Pan, W. Zhou, H. Zha | CVPR 2026, pp. 40939-40948 | 2026-06 | Search summary of CVF abstract only |

#### Budgeted-GS (the most complete post-hoc recipe found)

- It is post-hoc: "turns any trained 3DGS model into a factoring tree, a multi-resolution hierarchy of moment-matched aggregates", with "a construction pass of a few seconds" and a single quality parameter that selects the LOD per view — [arXiv 2610.03162 abstract](https://arxiv.org/abs/2610.03162)
- Construction: each Gaussian becomes a "plank" (mean, rotation, half-extent h = 3 sigma, opacity). A GPU octree partitions space with leaf capacity 4096. Inside each leaf, planks are split into scale bands l = floor(log2(s / s_base)), with s the largest half-extent and s_base the 5% quantile of s. Inside each (leaf, band) group, planks are ordered by Morton code and cut into consecutive buckets, at most 256 merged planks per group — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Merge formula per bucket: W = sum(alpha_i |V_i|) with |V_i| the plank volume; centre c* = sum(alpha_i |V_i| mu_i) / W; second moment T* = sum(alpha_i |V_i| ((mu_i - c*)(mu_i - c*)^T + (1/3) R_i diag(h_i)^2 R_i^T)); the merged plank's axes and extents come from the eigendecomposition of T*, and its opacity is w* = W / |V*| clamped to [0, 1]. Colours are opacity-weighted first moments — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Selection rule: for each (leaf, band) with mean scale s-bar and centroid distance d, threshold t = c * d / f (f = focal length in pixels). Three tiers: raw splats when s-bar >= t; the fine merged planks when s-bar < t <= h-bar; one aggregate plank when h-bar < t. c = 1 is "exactly resolvable"; aerial deployment used c of about 0.3 — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Hard budget: a capacity K bounds the working set; when over budget, splats are subsampled at a stride r along Morton order and compensated with scale x sqrt(r) and opacity 1 - (1 - alpha)^r. Selection and gather run entirely on the GPU — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Popping is not solved: the selected count changes by about 1% between consecutive views, residual popping is "confined to tier boundaries", hysteresis is future work — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Numbers (RTX 4080 SUPER, native 1920x1080, full SH, city scene of 6.89M primitives): full set 71.0 fps mean, 7.8 GB; K = 2M (1.43M selected) 66.2 fps, 4.3 GB; K = 0.5M (342k selected) 76.8 fps, 3.9 GB; self-PSNR 18.1 / 20.3 / 21.7 / 23.4 dB at 0.34M / 0.68M / 1.38M / 2.59M selected. On MatrixCity Aerial (8.56M primitives): full model 1240.6 MB at 28.38 dB; c = 4 gives 844.1 MB at 28.33 dB; c = 8 gives 552.7 MB at 26.26 dB; c = 16 gives 288.9 MB at 23.72 dB — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Note the frame rate barely moves between 0.34M and 6.89M splats (76.8 vs 71.0 fps): in this paper LOD buys memory, not speed — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Its theory section claims a "budget-error law": error falls as N^(-2/d) with d = 4 for surface scenes, i.e. error proportional to N^(-1/2); measured slope on a synthetic cartoon control was -0.549 to -0.551 (R^2 = 0.997), real scenes -0.41 to -0.53, and the paper records that its preregistered band was missed by one measure — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- Caveats: single author, single GPU, no code link, memory streaming is future work; the last 40% of the page was not read — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)

#### NanoGS (pairwise merge with a cost function)

- Training-free: needs no images, poses or retraining; output stays in standard 3DGS parameterisation — [NanoGS project page](https://saliteta.github.io/NanoGS/), [arXiv 2603.16103](https://arxiv.org/abs/2603.16103)
- Algorithm: (1) drop splats with opacity below min(tau, median opacity); (2) build a k-nearest-neighbour graph on centres; (3) score every edge; (4) sort edges by cost and greedily take edges whose endpoints are both unused in this pass; (5) merge all chosen pairs at once; (6) rebuild the graph and repeat until the target count — [NanoGS HTML v1](https://arxiv.org/html/2603.16103v1)
- Merge ("Mass-Preserving Moment Matching"): mass w_i = (2 pi)^(3/2) alpha_i prod_k(s_i,k); W = w_i + w_j; mean mu_m = (w_i mu_i + w_j mu_j) / W; covariance Sigma_m = (1/W) sum_k w_k [Sigma_k + (mu_k - mu_m)(mu_k - mu_m)^T]; opacity alpha_m = 1 - (1 - alpha_i)(1 - alpha_j); appearance f_m = mass-weighted average — [NanoGS HTML v1](https://arxiv.org/html/2603.16103v1)
- Edge cost C(i, j) = D_geo + D_app, where D_geo is a divergence between the two-splat mixture and the merged Gaussian (Monte Carlo estimate with a small fixed sample count) and D_app = squared distance between appearance vectors — [NanoGS HTML v1](https://arxiv.org/html/2603.16103v1)
- Quality at keep ratios 0.1 / 0.01 / 0.001 (PSNR, full model in brackets): NeRF-Synthetic (33.66) 25.81 / 22.28 / 19.04; Mip-NeRF 360 (27.46) 21.97 / 19.39 / 17.20; Deep Blending (29.56) 26.29 / 23.12 / 19.42. It beats pruning baselines (LightGS, PUP3DGS, GHAP, pruning stage only) by +2.40 / +4.84 / +5.46 dB on average — [NanoGS HTML v1](https://arxiv.org/html/2603.16103v1)
- Not reported: k, tau, wall-clock time. The implementation is CPU; GPU is future work; large outdoor scenes can need over 10 GB. It does not store a hierarchy: each budget is a separate run — [NanoGS HTML v1](https://arxiv.org/html/2603.16103v1)
- An Unreal Engine 5 plugin also called NanoGS (free, MIT, March 2026) does cluster-hierarchy LOD selected by screen-space error with a GPU radix sort; the sources do not confirm it is the same work as the paper — [radiancefields.com](https://radiancefields.com/nanogs-brings-nanite-style-gaussian-splatting-to-unreal-engine-5), [CG Channel](https://www.cgchannel.com/2026/03/free-plugin-nanogs-puts-nanite-style-gaussian-splatting-in-unreal-engine/)

#### Luxar supplement (K-wise merge and a level-selection rule)

- Supplementary Document 8 covers "cost metrics, bin-wise merging, and hierarchical construction": neighbouring splats are grouped so that ceil(N/K) merged splats replace N, each by a closed-form moment-matched merge; it argues merging beats removal because pruning loses the local averages of the discarded splats — [bioRxiv supplement](https://www.biorxiv.org/content/biorxiv/early/2026/09/28/2026.09.22.753676/DC8/embed/media-8.pdf?download=true) (seen via search snippets only)
- The viewer picks "the coarsest substitutive level whose median splat projection stays within 1.5 CSS pixels"; one example has seven levels from 296.6K down to 18.5K splats, coarse level painted first. A companion document covers "additive" levels of detail — [Luxar on bioRxiv](https://www.biorxiv.org/content/10.64898/2026.09.22.753676v1.full) (search snippets only)

#### FilterGS (LOD cut without tree traversal)

- Problem statement: serial tree traversal takes over 60% of render time in large-scene LOD renderers — [arXiv 2603.23891](https://arxiv.org/abs/2603.23891)
- Mechanism: every node stores its "ancestor path" (list of ancestor ids, precomputed). Two filters run in one kernel over all in-frustum nodes: (a) keep a node if its projected radius R = 3 sigma is at most tau_R = 3 pixels (leaves always kept, so no holes); (b) cull a node if any ancestor on its path also passed (a). Cost is one synchronisation plus one pass, independent of tree depth — [FilterGS HTML](https://arxiv.org/html/2603.23891)
- Second idea, scene-adaptive footprint shrinking: measure how much each Gaussian-tile pair contributes (sum of alpha x transmittance over the tile; pairs under 0.01 count as redundant), average it over the scene, and set the footprint cut-off threshold tau = 0.2 / (mean contribution); radius r = sqrt(2 sigma_max ln(alpha_0 / tau)). FlashGS's fixed 1/255 is the baseline — [FilterGS HTML](https://arxiv.org/html/2603.23891)
- Numbers (RTX 4090, 1080p): on UrbanScene Residence, serial filtering 11.31 ms of a 15.13 ms frame (66 fps); parallel filtering 0.93 ms of 4.77 ms (210 fps); plus shrinking 3.37 ms (297 fps). Shrinking halves tile pairs (College 3.25M to 1.56M) for 0.2-0.3 dB PSNR. Ancestor paths add about 20% memory — [FilterGS HTML](https://arxiv.org/html/2603.23891)
- No treatment of popping; needs a trained LoG/FLoD-style tree; code at [github.com/xenon-w/FilterGS](https://github.com/xenon-w/FilterGS)

#### HLoD (local collapse of sibling groups)

- One explicit parent-child hierarchy is trained jointly; at run time "an efficient GPU traversal dynamically collapses fine sibling groups into their trained coarse parents based on local pixel-projection thresholds", avoiding fixed size thresholds per level; claims "perceptually gradual LoD transitions" — [CGF abstract, DOI 10.1111/cgf.70636](https://doi.org/10.1111/cgf.70636)
- Code defaults: five levels, scale ratio 2 between levels, two children per expansion, render threshold `--sp_thresh` (example value 9, units not defined in the README); the repo also ships a post-hoc hierarchy builder (`build_hierarchy.py`, modes `kl`, `maha`) — [github.com/serio42/hlod-gs](https://github.com/serio42/hlod-gs)
- No performance numbers were readable (paper behind a 403) — [project page](https://invirtuo.org/publications/mueller-2026-hlod)

#### Prefix-ordered ("any first k splats is a model") continuous LOD

- Matryoshka GS "learns a single ordered set of Gaussians such that rendering any prefix, the first k splats, produces a coherent reconstruction"; trained by sampling a random budget each iteration — [arXiv 2603.19234](https://arxiv.org/abs/2603.19234)
- KoalaGS frames deployment as "one primitive set [that must] remain effective when rendered at smaller prefixes" and finds "simple regions contain too many Gaussians and degrade as much as complex ones at lower budgets" — [arXiv 2610.28615](https://arxiv.org/abs/2610.28615)
- Learning Differentiable Hierarchies (CVPR 2026) adds one learnable "level" scalar per Gaussian so that LOD models "can be cut at any Gaussian count" — [CVF open access PDF](https://openaccess.thecvf.com/content/CVPR2026/papers/Pan_Learning_Differentiable_Hierarchies_in_3D_Gaussian_Splatting_CVPR_2026_paper.pdf) (search summary)
- Baseline, not 2026: CLoD-GS (arXiv 2510.09997, first posted Oct 2025, ICLR 2026 poster) gives each Gaussian one trainable distance-decay value that fades its opacity with viewer distance — [arXiv 2510.09997](https://arxiv.org/abs/2510.09997)
- All four need photo-based training to get the ordering — same sources.

#### Smooth transitions

- MorphGS derives finer-level anchors from coarser ones so adjacent levels have explicit parent-child correspondence and "can be continuously interpolated rather than abruptly exchanged", with a "lineage-aware morphing operator that locally reallocates opacity contributions between neighboring levels" — [Pacific Graphics 2026, DOI 10.2312/pg.20261027](https://doi.org/10.2312/pg.20261027) (abstract only)
- Atlas measured how stable a LOD cut is: at a simulated 90 fps over 99% of selected Gaussians are unchanged between consecutive frames, and over 95% remain identical at frame gaps above 64 — [Atlas HTML, arXiv 2609.02352](https://arxiv.org/html/2609.02352)

#### Stage 1 screening log (all four questions)

K = kept and read; k = kept as supporting evidence (abstract level); D = dropped. Dates as given by arXiv/OpenAlex.

| # | Id / venue | Title (shortened) | Verdict |
| --- | --- | --- | --- |
| 1 | arXiv 2610.03162 | Budgeted-GS: factoring LOD | K: post-hoc moment-matched hierarchy + selection rule |
| 2 | arXiv 2603.16103, ECCV 2026 | NanoGS: training-free simplification | K: merge formula and cost |
| 3 | bioRxiv 2026.09.22.753676 | Luxar (supp. 8: substitutive LOD) | k: K-wise merge, 1.5 px rule; text not reachable |
| 4 | CGF 10.1111/cgf.70636 | HLoD: screen-space hierarchical LoD traversal | K: local sibling collapse; trained |
| 5 | arXiv 2603.23891 | FilterGS: traversal-free parallel filtering | K: GPU-friendly cut test |
| 6 | PG 2026 10.2312/pg.20261027 | MorphGS: cross-level interpolation | k: popping; abstract only |
| 7 | arXiv 2603.19234 | Matryoshka Gaussian Splatting | k: prefix LOD idea; trained |
| 8 | arXiv 2610.28615 | KoalaGS: complexity-aware continuous LoD | k: prefix LOD; trained |
| 9 | CVPR 2026 | Learning Differentiable Hierarchies in 3DGS | k: per-splat level scalar; trained |
| 10 | arXiv 2610.34235 | ParetoGS: continuous-budget with sparse anchors | D: training-based budget anchors |
| 11 | arXiv 2604.11685 | Iterative Gaussian Synopsis | D: learned mask pruning + anchor codebook, trained |
| 12 | arXiv 2609.08730 | CVT-GS: simplify with centroidal Voronoi | D: neural cell merger under rendering supervision, not analytic; Voronoi clustering noted |
| 13 | TVCG 10.1109/tvcg.2026.3725300 | InfoLoD: training-data-free hierarchical 3DGS | D: image-free but still distillation training; out-of-core part noted |
| 14 | arXiv 2611.10652 | SHIN: scalable hierarchy for incremental 3DGS | D: bitrate layering; per-splat SH degree idea noted |
| 15 | arXiv 2606.07179 | LiftGS: wavelet multiresolution for streaming | D: learned parent to two children refinements, network delivery |
| 16 | arXiv 2606.00352 | HiGS: hierarchical rendering architecture | K: macro-tiles, work proportional to load, SH packing |
| 17 | arXiv 2611.01534 | AbacusGS: no per-splat sorting | K: 13-byte record; ordering part needs fine-tuning |
| 18 | arXiv 2609.05255 | Compact Neural Appearance Models | K (for the 16-byte geometry layout it reports) |
| 19 | arXiv 2607.14513, HPG 2026 poster | Compression of 3DGS data using GPU texture coding | K: BC1/BC7 for SH |
| 20 | Zenodo 10.5281/zenodo.24039875 | SHLS: streaming captured towns into a browser | K: budget selector, page pool, baked visibility |
| 21 | EG 2026 posters 10.2312/egp.20261015 | Opacity-Based Occlusion Culling for 3DGS | K: abstract only (403) |
| 22 | arXiv 2607.17842 | CaT-GS: inter-frame caching and tile scheduling | K |
| 23 | arXiv 2607.03390 | TemporalGS: training-free temporal acceleration | K |
| 24 | arXiv 2609.02352 | Atlas: on-device city-scale 3DGS in VR | K: memory offload, temporal LoD search |
| 25 | arXiv 2602.03207 | WebSplatter: WebGPU pipeline | K: Apple GPU timings, 16-byte projected record |
| 26 | HPG 2026, 10.1145/3820019 | Warp-Level Culling for Efficient Blending | k: exact sub-tile culling; abstract only |
| 27 | SIGGRAPH 2026, 10.1145/3799902.3811221 | Object-space contrast sensitivity for hierarchical 3D Gaussians | k: foveated level selection |
| 28 | VMV 2026, 10.2312/vmv20261013 | Fast Eye-Tracked 3D Gaussian Rendering for VR (VR-HTGS) | k: heterogeneous tile layout |
| 29 | arXiv 2610.02322 | SCION: instanced neural primitives | k: instancing representation; trained, no runtime numbers |
| 30 | arXiv 2611.15153 | MatrixSplat | D: order-independent blending on NVIDIA Tensor Cores |
| 31 | arXiv 2603.11531, ICLR 2026 | Mobile-GS | D: trained sort-free model + codebooks; mobile numbers noted |
| 32 | arXiv 2608.17969 | MetaSapiens v2: foveated pruning and stereo warping | D: foveation-aware training; abstract-level only |
| 33 | ICLR 2026 | MEGS2: spherical Gaussian lobes + unified pruning | D: trained; 50% static / 40% render VRAM noted |
| 34 | TCSVT 10.1109/tcsvt.2026.3670178 | Low-rank approximation for SH compression (SHAC-PCA) | D: SH only, we have none; post-hoc PCA noted |
| 35 | arXiv 2609.28997 | Observation-Gram compaction of view-dependent appearance | D: SH only, needs camera poses |
| 36 | arXiv 2606.30017 | Flux-GS: Monte Carlo energy aggregation (mobile) | D: SH reduction by training |
| 37 | arXiv 2609.03613 | TileGS: tile-local depth binning | D: rasteriser kernel, 1.07-1.09x end to end |
| 38 | arXiv 2610.09343 | TileSkipper: per-Gaussian cutoff policy | D: needs calibration renders; 1 byte/splat policy noted |
| 39 | arXiv 2606.16566 | Local-GS: tile-local warp coherence | D: NVIDIA warp-specific rasteriser tuning |
| 40 | arXiv 2610.13498 | Hybrid hierarchical ray tracing for Gaussians | D: ray tracing |
| 41 | arXiv 2605.13794 | BlitzGS: city-scale at lightning speed | D: training speed |
| 42 | arXiv 2605.20150 | TideGS: one billion primitives out-of-core | D: out-of-core training |
| 43 | arXiv 2611.22805 | DOOM-GS: out-of-core optimisation | D: training |
| 44 | arXiv 2604.20046 | Gaussians on a Diet: memory-bounded training | D: training |
| 45 | arXiv 2608.27735 | ABCD: constant-VRAM training | D: training |
| 46 | arXiv 2610.34233 | BoundedGS: memory-efficient high-res training | D: training |
| 47 | arXiv 2604.11401 | GS4City: hierarchical semantic GS | D: semantics |
| 48 | arXiv 2609.27868 | TopoGS: anchor feature aggregation, large scale | D: reconstruction quality |
| 49 | arXiv 2608.14136 | HiCo-GS: octree Gaussian splatting context | D: reconstruction |
| 50 | AAAI 2026 | CAG-GS: consistent anchors for large scenes | D: reconstruction |
| 51 | TPAMI 10.1109/tpami.2026.3709368 | TraGraph-GS: arbitrary large-scale rendering | D: training partitioning |
| 52 | ICAIBD 2026 | Hier-GS: memory-efficient hierarchical urban | D: trained octree + VQ; abstract only, low detail |
| 53 | Remote Sensing rs18101460 | StitchGS: seamless lightweight large-scale | D: reconstruction |
| 54 | ICME-W 2026 | FRAGS: fixed-budget adaptive delivery | D: server-ranked network streaming; fixed slot buffer noted |
| 55 | arXiv 2605.08699 | Thin-client adaptive streaming over HTTP/3 | D: network |
| 56 | arXiv 2609.18624 | MoQSplat: progressive streaming via MoQ | D: network transport |
| 57 | arXiv 2607.25971 | SplatStream: fine granular scalable streaming | D: dynamic scenes, codec |
| 58 | arXiv 2603.09718 | GSStream: volumetric scene streaming | D: network |
| 59 | ATDE 10.3233/atde260851 | Cross-device progressive streaming (ceramics) | D: three pruned tiers, frame-budget tier switch; engineering note |
| 60 | arXiv 2601.18475 | LoD-structured 3DGS for streaming video | D: dynamic video reconstruction |
| 61 | arXiv 2602.00671 | HPC: hierarchical latent for dynamic GS compression | D: dynamic, entropy codec |
| 62 | arXiv 2608.18285 | QuARC-GS: quantised residual coding, dynamic | D: dynamic streaming |
| 63 | arXiv 2610.05289 | Mobile-4DGS | D: dynamic, trained |
| 64 | arXiv 2605.02086 | GETA-3DGS: joint pruning and quantisation | D: training-time |
| 65 | arXiv 2603.28431 | LG-HCC: hierarchical context compression | D: entropy-coded storage, not GPU-decodable |
| 66 | arXiv 2608.22344 | Fast and compact 3DGS with polarised opacity prior | D: training |
| 67 | arXiv 2604.26799 | MesonGS++: post-training compression | D: file codec with search, CPU decode |
| 68 | arXiv 2607.12656 | SpeedyGS: content-aware compression | D: optimisation-based |
| 69 | arXiv 2608.26948 | KISS-GS: compression kept simple | D: storage codec; not read |
| 70 | arXiv 2608.28272 | Non-uniform quantisation for 3DGS compression | D: storage rate-distortion; possible quantiser idea, not read |
| 71 | arXiv 2609.30245 | Towards practical compression of 3DGS | D: storage codec |
| 72 | arXiv 2609.29041 | Dual-phase Morton sorting for GS coding | D: image-codec storage |
| 73 | arXiv 2607.26525 | AtlasLC: codec-ready compression, object-centric | D: video-codec storage |
| 74 | arXiv 2610.17605 | PLEDGE: progressive error-bounded compression | D: storage |
| 75 | arXiv 2603.09703 | ProGS: progressive coding | D: storage |
| 76 | TIP 10.1109/tip.2026.3696119 | Scene-adaptive lattice vector quantisation | D: entropy-coded storage |
| 77 | DCC 2026 | Voxel-GS: quantised scaffold + run-length coding | D: storage |
| 78 | C&G 10.1016/j.cag.2026.104763 | HMA-Gaussian: importance-aware storage compression | D: storage |
| 79 | TCSVT 10.1109/tcsvt.2026.3654794 | GSCodec Studio | D: codec framework |
| 80 | arXiv 2607.02721 | Provable pruning via coresets | D: pruning, not merging; theory |
| 81 | arXiv 2606.09074 | REFINE: rendering-free primitive importance | D: pruning score; image-free but removal only |
| 82 | arXiv 2610.13503 | SplatQ: interaction-aware pruning | D: needs views |
| 83 | arXiv 2611.30102 | LMnOP: leave-many-out pruning | D: needs views |
| 84 | arXiv 2609.10095 | LinearMask-GS | D: training-time pruning |
| 85 | arXiv 2606.02346 | VEDAL: pruning | D: training |
| 86 | arXiv 2601.00913 | CleanGS: post-hoc cleanup | D: floaters from photo capture; not our data |
| 87 | arXiv 2608.10712, BMVC 2026 | Saliency-guided primitive merging (feed-forward) | D: learned merger; its ablation says learned beats heuristic moment matching |
| 88 | arXiv 2610.38278 / 2611.06593 / 2610.27712 | BudSplat / BudgetSplat / RLSplat | D: feed-forward reconstruction under budget |
| 89 | arXiv 2604.10223, 2603.01158, ISCA 2026, DAC 2026 | 129 FPS accelerator; FLICKER; axis-shared rasterisation; sort-free architecture | D: custom hardware |
| 90 | ASPLOS 2026 | Nebula: infinite-scale 3DGS in VR | D: predecessor of Atlas (kept instead) |
| 91 | PRL 10.1016/j.patrec.2026.10.028 | Hierarchical rendering and parallel sorting via WebGPU | D: no abstract available; title relevant, unread |
| 92 | Zenodo 10.5281/zenodo.21600860 | Fast-Splat-Mobile | D: Unity engineering report, single author, unverifiable claims |
| 93 | HPG 2026 | Scalable training and rendering of 3D Gaussians for scientific data | D: scientific particle data; unread |
| 94 | KTH thesis; Archives journal | Gaussian splatted objects in game development; triangle splats in Unreal | D: user survey / engine port, no LOD or memory method |
| 95 | arXiv 2601.22026; 2607.12641 | Hybrid foveated path tracing; GeoFovea-GS | D: medical path tracing / wireless VR |

Also screened and dropped without individual entries: roughly 230 further 2026 titles on SLAM, feed-forward and generative reconstruction, avatars, semantics, dynamic/4D scenes, medical, driving, relighting, watermarking and benchmarks.

### Inferences

- The three image-free merge rules are the same rule with different bookkeeping: opacity-times-volume weights, weighted mean, and "average covariance plus spread of the centres". Any of them can be lifted in an afternoon for models loaded from files, which today have a single level in our renderer.
- A catch for our data: both mass definitions multiply all three extents. Our flat splats store zero extent along the normal, so the mass would be zero. The in-plane area (product of the two non-zero extents) is the natural substitute; this is my adaptation, not something either paper states.
- For flat coplanar neighbours the "spread of centres" term lies in the plane, so the merged splat stays flat and its normal survives. Across a crease the spread term has a component along both normals and the result is a fat, non-flat blob. NanoGS's cost function (geometry divergence plus squared colour distance) is the mechanism that would refuse such merges, and its colour term would equally stop merges across palette boundaries in hard-edged art.
- The two opacity rules disagree. NanoGS's 1 - (1 - a_i)(1 - a_j) treats the pair as stacked and saturates to opaque; Budgeted-GS divides total mass by the new volume. For opaque surface splats lying side by side both give about 1; for translucent splats side by side the NanoGS rule over-darkens. Worth testing on our own models before trusting either.
- Budgeted-GS's selection threshold t = c d / f is the same quantity as our `lodPixels` rule (object-space size against pixels at distance d). What it adds is granularity: the decision is per octree leaf and scale band, not per instance. Our rule uses the instance's nearest point, so a large or close instance is drawn entirely at its finest level. A per-cluster decision (per mesh chunk or per group of triangles) would fix that; the cost is one more indirection in the cull pass and possible density seams where two levels meet.
- FilterGS's test is the right shape for our GPU. Our performance notes say many threads each doing a short, independent piece of work is nearly free while one thread walking a long list is slow. "Keep me if I am small enough and my parent is not" needs only the splat's own level spacing and its parent's, which for doubling lattices is implicit (parent spacing = 2 x own), so no ancestor-path storage (their 20% overhead) would be needed. This could run inside the existing cull+project kernel.
- The Morton-stride fallback (draw every r-th splat, scale by sqrt(r), opacity 1 - (1 - a)^r) is the cheapest liftable item in this whole survey. For surface splats sqrt(r) is exactly the area-preserving factor. It needs only that a model's splats be stored in an order whose every stride is spatially even, and a per-instance stride in the instance record. It would give file-loaded models a continuous LOD with no preprocessing beyond a reorder, and give a hard splat budget for crowded scenes. Risk: on hard-edged, palette-coloured models, enlarging survivors smears colour boundaries.
- The prefix idea transfers to mesh-generated splats without any training, because we control generation: emit each triangle's lattice points in a progressive (coarse-first) order so that the first k splats of a model are evenly spread, then draw a per-instance prefix with the sqrt(N/k) scale compensation. LOD then changes a few splats at a time instead of swapping whole lattices, which should reduce popping. This is my synthesis of Matryoshka's prefix framing and Budgeted-GS's compensation rule; no paper found does it for mesh-bound splats.
- Atlas's 99% frame-to-frame cut stability says LOD selection does not need to be redone from scratch each frame, and also that hysteresis (which Budgeted-GS leaves as future work) should be cheap: few splats sit near a threshold at any time.
- Budgeted-GS's own numbers show frame rate nearly flat across a 20x change in splat count on a desktop GPU. Our notes say the opposite regime holds for us (camera-dependent passes scale with splat count), so LOD should pay more on our pipeline than it did in that paper; that expectation is untested.

### Gaps

- I found no 2026 paper that builds LODs for splats from a ground-truth mesh, or that treats flat/surface-aligned or opaque hard-edged splats specifically. Every merge paper assumes photo-trained, soft, overlapping Gaussians.
- No image-free method for smooth transitions: MorphGS and HLoD both train their hierarchies. MorphGS and HLoD full texts were not reachable (EG digital library and Wiley returned 403), so their operators and numbers are unknown to me.
- The Luxar supplement (the only source with a K-way merge and explicit hierarchy algorithm) could not be fetched; what is recorded comes from search-result snippets.
- NanoGS reports no run time, k or opacity threshold; Budgeted-GS reports no bytes per node and has no code link. The last 40% of the Budgeted-GS page was not read.
- No paper reports LOD results on Apple GPUs.

## Which give GPU-friendly culling for many instances or large worlds (cluster/meshlet-style culling, Hi-Z, visibility buffers)?

### Takeaway

2026 has little that is truly "meshlet-style" for splats; the usable culling results are (a) a baked per-node visibility table (SHLS: a median 32-81% of post-frustum nodes hidden, 13.27M to 3.96M splats drawn), (b) a same-frame two-stage occlusion scheme (Eurographics poster, abstract only), and (c) temporal reuse schemes whose measured quality losses (0.05-0.74 dB) echo the missing-splat problem already seen with our previous-frame occlusion culling. The strongest scalability ideas are about load balance rather than visibility: HiGS and CaT-GS both split dense tiles' work into depth-contiguous batches composited afterwards.

### Cited Findings

#### Kept papers for this question

| Paper | Authors | Venue / id | Date | Read depth |
| --- | --- | --- | --- | --- |
| Streaming Captured Towns into a Browser Tab: Level Selection, Rendering and Occlusion for Large Gaussian Splat Scenes on a 2018 Laptop (SHLS) | Harsh P | Zenodo preprint, DOI 10.5281/zenodo.24039875 (not peer reviewed) | 2026-11-07 | Full PDF read directly |
| Opacity-Based Occlusion Culling for 3D Gaussian Splatting | Matteo Giannone, Mohamed Assem Ibrahim, Yang Liu (Huawei Canada) | Eurographics 2026 Posters, DOI 10.2312/egp.20261015 | 2026-05 | Abstract only (403) |
| HiGS: A Hierarchical Rendering Architecture for Real-Time 3D Gaussian Splatting | Dawid Pająk, Martin Bisson, Rodolfo Lima (NVIDIA) | arXiv 2606.00352 | 2026-05-29 | Full text |
| CaT-GS: Efficient 3DGS Rendering for Large Scale Scenes via Inter-frame Caching and Tile Scheduling | Tingjia Zhang, Bo Chen, Shengzhong Liu, Fan Wu, Guihai Chen | arXiv 2607.17842 | 2026-07-20 | Full text |
| TemporalGS: Training-Free Plug-and-Play Acceleration for 3DGS Rendering via Temporal Priors | Yuhongze Zhou, Zihao Yang, Xinxin Zuo, Juwei Lu | arXiv 2607.03390 | 2026-07-03 | Full text |
| Atlas: Algorithm-Hardware Co-Design for On-Device City-Scale 3DGS in VR | He Zhu, Zheng Liu, Xingyang Li, Anbang Wu, Zihan Liu, Ruyang Li, Hui Wei, Yaqian Zhao, Jingwen Leng, Minyi Guo, Yu Feng | arXiv 2609.02352 (extends Nebula, ASPLOS 2026) | 2026-09-02 | Full text, first 100k of 153k characters |
| WebSplatter: Enabling Cross-Device Efficient Gaussian Splatting in Web Browsers via WebGPU | Yudong Han, Chao Xu, Xiaodan Ye, Weichen Bi, Zilong Dong, Yun Ma | arXiv 2602.03207; an ACM proceedings version is indexed (DOI 10.1145/3767308.3835220) | 2026-02-03 | Full text |
| Warp-Level Culling for Efficient Blending in 3D Gaussian Splatting | Kenneth Yang, George Drettakis, Gilbert Bernstein | HPG 2026, PACMCGIT 9(4) art. 54, DOI 10.1145/3820019 | 2026-06-29 | Abstract + search summary (ACM 403) |
| SCION: Scene Composition with Instanced Neural Primitives | William Koch, Amogh Joshi, Cyrus Vachha, Cheng Zheng, Felix Heide (Princeton) | arXiv 2610.02322 | 2026-10-01 | Full text |

#### Baked visibility and budgeted selection (SHLS)

- Built "for a browser game set in captured towns"; scenes of 4M to 33.2M splats; the author states that no part is new and the contribution is a measured combination — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Occlusion table: "Offline, for standing cells on a grid over the walkable ground, we record which tree nodes are visible from an eye at 1.6 m and ... at 6 m. At run time the camera's cell and height pick a row, and hidden nodes are neither drawn nor, where the runtime allows it, fetched." Each cell's row is widened to be safe for any eye in that cell — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Result: at 4 m cells the table hides a median 31.7% to 81.0% of the nodes that survive frustum culling, across 11 towns. On one town standing still, splats drawn fell from 13.27M to 3.96M and GPU time per frame from 4.0 to 2.8 ms on a GTX 1050, with on-screen error unchanged — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Stated limits: "The occlusion table is baked from standing cells and can be wrong for a flying camera"; the second eye height was checked at one position only — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Level selection: every frame, for every node in view, compute the on-screen error of the level it shows, weighted by pixels, and spend a splat budget greedily "on the upgrades that remove the most error per splat, from a heap". The exact error formula is not given — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Against PlayCanvas's streamed path (four releases/modes, 12 scenarios) it leaves 2.1 to 4.7 times less error-seconds; PlayCanvas's own error-driven mode (added in 2.22, removed in 2.23) was the worst of the four in nine of twelve rows — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Renderer: fixed pool of 32 bytes per splat in 64K-splat pages, compute-shader projection, CPU frustum culling of node boxes, 20-bit radix sort on log distance. 254K splats in 2.2 ms and 8.26M splats in 8.5 ms on a GTX 1050; 56.0 ms on Intel UHD 620 — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Caveat: single author, self-published, one laptop in a headless harness, system "available from the author on request" — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- Baselines it cites for baked/learned visibility (not 2026): OccluGaussian (arXiv 2503.16177) precomputes per-region visibility masks; NVGS (arXiv 2511.19202, first posted Nov 2025, revised Apr 2026) learns per-Gaussian visibility and uses an instanced renderer — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)

#### Same-frame occlusion culling (Eurographics 2026 poster)

- "Our two-stage framework combines a coarse stage — which uses an opacity volume and hierarchical occlusion maps to cull Gaussians invisible from the current viewpoint — with a fine stage that partitions Gaussians into depth-ordered batches and discards those projecting to fully opaque pixels. Early culling prior to sorting reduces the workload for downstream sorting, projection, and blending" — [EG 2026 poster abstract, DOI 10.2312/egp.20261015](https://doi.org/10.2312/egp.20261015)
- The abstract gives no numbers. A co-author's announcement (seen via search summary, not a primary technical source) claims roughly 2x fps on heavily occluded scenes — [EG digital library record](https://diglib.eg.org/items/e87f07bc-8702-4c07-aabf-b4bc205a75b1)

#### Temporal reuse (two papers, both lossy)

- TemporalGS keeps the previous reference frame's depth, depth deviation and image; forward-warps the depth to the new camera; culls Gaussians that were not contributing and lie behind the warped depth; and re-renders only tiles that are newly uncovered or fail a backward match, reprojecting the rest. If more than 40% of tiles need rendering, the next frame becomes a full reference frame — [TemporalGS HTML](https://arxiv.org/html/2607.03390)
- Its cost in quality: Mip-NeRF 360 298 to 372 fps for -0.52 dB; large scenes 122 to 287 fps for -0.74 dB (RTX 4090). The share of tiles needing re-render rose from 33.6% to 63.9% as camera motion per frame increased — [TemporalGS HTML](https://arxiv.org/html/2607.03390)
- CaT-GS processes frames in groups (window of 4): a key frame does full cull, sort and tile binning using each Gaussian's swept footprint over the predicted camera motion (a "Gaussian trail" tested against tiles with two half-ellipses and two tangent lines); the following sub-frames reuse the visible set and the sorted tile lists and redo only per-splat features and rasterisation. The window shrinks to floor(W x tile size / motion) when a Gaussian moves more than a tile, and speculation is skipped at 0 — [CaT-GS HTML](https://arxiv.org/html/2607.17842)
- CaT-GS numbers (RTX 5090, 1080p, 120 fps traces): Garden (4.23M) 201.1 fps FlashGS to 295.5 fps; UAV-1 (6.90M) 129.2 to 241.5 fps. Sub-frames lose 0.05-0.10 dB; lists are 2.5-10% longer than FlashGS's; removing caching drops Garden to 242.4 fps. List length grows quickly with window (11.2M at W = 4, 25.9M at W = 16) — [CaT-GS HTML](https://arxiv.org/html/2607.17842)
- Despite its abstract naming "viewpoint-based occlusion redundancy", CaT-GS has no explicit occlusion culling — [CaT-GS HTML](https://arxiv.org/html/2607.17842)

#### Load balance for dense regions

- HiGS separates the scale of partitioning from the scale of rasterising: binning and sorting per macro-tile (64x32 pixels = 8x4 render tiles of 8x8), a segmented sort per macro-tile on 32-bit depth keys, then each macro-tile's sorted list is cut into batches of 1,024 Gaussians and each (macro-tile, batch) is one unit of work, so a macro-tile with n Gaussians gets ceil(n / 1024) units. Partial results are combined afterwards as C = C0 + T0 C1 + T0 T1 C2 + ..., exact because front-to-back blending is associative over contiguous depth ranges — [HiGS HTML](https://arxiv.org/html/2606.00352v1)
- HiGS numbers (RTX PRO 6000 Blackwell; Mip-NeRF 360 pretrained models, 1.2M-6.1M Gaussians, SH degree 3): mean frame 0.52 ms at 1080p and 0.82 ms at 4K against gsplat's 2.49 / 6.92 ms; Gaussian-tile pairs fall from 10.1M to 1.51M at 1080p; frame time grows roughly linearly from 1.25 to 9.97 ms as a campus scene goes from 5M to 75M Gaussians; preprocessing is 37-42% of frame time on large scenes — [HiGS HTML](https://arxiv.org/html/2606.00352v1)
- HiGS limits: validated only on NVIDIA Blackwell, uses warp shuffles and a launch mechanism needing Hopper-class hardware; "per-pixel depth ordering is not directly composable with the scheme" — [HiGS HTML](https://arxiv.org/html/2606.00352v1)
- CaT-GS reaches the same place independently: about 10% of tiles can carry over 50% of the compute; tiles with more than twice the mean load are split into sub-tasks of about the mean load, blended per slice and composited in order — [CaT-GS HTML](https://arxiv.org/html/2607.17842)
- Warp-Level Culling (HPG 2026) subdivides a tile among the threads of a warp to discard splats with no geometric overlap before alpha evaluation, tunes batch sizes (multiples of 32) and rearranges data; "without changing the rendered output". It has been merged into the Faster-GS code base — [ACM DL abstract](https://doi.org/10.1145/3820019), [Faster-GS repository](https://github.com/nerficg-project/faster-gaussian-splatting), [HPG 2026 schedule](https://www.highperformancegraphics.org/2026/schedule/)

#### Large worlds: memory residency and LOD search

- Atlas keeps only light LOD metadata (positions, scales, tree links) on the GPU for active spatial blocks, and leaves rendering attributes and inactive blocks in CPU memory or on disk; a per-Gaussian table tracks residency with a reuse counter, evicting past 32 unused frames. Up to 7.0x less GPU memory, keeping scenes that need over 66 GB in full under 12 GB — [Atlas HTML](https://arxiv.org/html/2609.02352)
- Its LOD search reuses the last frame: the tree is pre-split into size-limited subtrees, and each frame only the subtrees containing last frame's cut are searched (one subtree per GPU warp), expanding to parents/neighbours when the cut is incomplete; claimed identical to full traversal and up to 8.1x faster than Octree-GS's search — [Atlas HTML](https://arxiv.org/html/2609.02352)
- Stereo: preprocess and sort once for a widened view; render the left eye; shift each surviving Gaussian to its right-eye tile by disparity B f / D, bounded to about 16 pixels; claimed bit-accurate; 1.4x on GPU — [Atlas HTML](https://arxiv.org/html/2609.02352)
- Headline numbers (70.9 fps at 2064x2208 per eye) are for a simulated custom accelerator, not a GPU — [Atlas HTML](https://arxiv.org/html/2609.02352)

#### Many instances

- SCION stores a vocabulary of reusable primitives (bundles of local-frame splats, 14 parameters per splat) and instances with 10 parameters plus a primitive index (position, quaternion, scalar log-scale, opacity); storage is 14 x (splats in vocabulary) + 10 x (instances). At render time it "materializes" all instanced Gaussians as transient tensors; no per-instance culling, LOD, frame rates or hardware are reported. Quality at about 1.2 MB is 22.01 dB on Mip-NeRF 360 against 26.25 dB for a compression baseline at 1.35 MB — [SCION HTML](https://arxiv.org/html/2610.02322)
- WebSplatter on Apple hardware (garden scene, 5,834,784 splats, median frame time, resolution not stated): MacBook Air M4 63.7 ms; MacBook Pro M1 112.0 ms; iPhone 15 Pro Max 38.5 ms on a 1.06M-splat scene. Disabling its opacity-aware radius r = sqrt(ln(255 x opacity)) cost 15% on the M4 (63.7 to 73.2 ms); disabling screen culling cost 5.8% — [WebSplatter HTML](https://arxiv.org/html/2602.03207)
- AbacusGS measured that adding box culling before a per-splat sort made its OpenGL 3DGS path slower (35.0 ms against 26.8 ms) — culling only paid once the per-splat sort was replaced by a per-box sort — [AbacusGS HTML](https://arxiv.org/html/2611.01534)

### Inferences

- A baked instance-visibility table is the one culling result here that applies to us almost unchanged. Our scenes are instances with bounding spheres; a game level with a walkable ground can precompute, per ground cell, which instances (or instance clusters) can be seen. Run-time cost is a table lookup before the per-instance frustum test, it is exact for cameras inside the baked cells, and it removes splats before the cull, sort and split passes that dominate our moving frames. It does nothing for moving occluders, and it needs an offline bake (our own renderer can produce it by rendering instance ids from sample points).
- The Eurographics poster's fine stage is the interesting alternative to our previous-frame scheme: it derives occlusion from the current frame's own nearest splats, so there is no one-frame-late error. A version for our pipeline would rasterise only the nearest depth slice at block resolution, record where blocks are already opaque, and cull the rest before tile lists are built. The radix sort's top-digit histogram already tells us which splats are nearest. The poster says its culling happens before sorting, which we could not copy exactly since we need depth order to choose the front slice; and I could not read how they avoid that circularity. Expected gain is bounded by what our notes already measured for the previous-frame version (20% with a tight margin on the galaxy scene), now without the artefact. Low-poly opaque models are a favourable case, since a few splats make a block opaque.
- TemporalGS is the published version of the trade-off our performance notes already record: warped previous-frame depth gives real speed and loses faint or newly uncovered content (they report -0.5 to -0.74 dB). Nothing in it removes the artefact; I would treat it as confirmation, not as a new option.
- CaT-GS attacks exactly the cost our notes identify ("camera-dependent passes scale with splats, not pixels"): it skips cull, sort and tile binning on three frames out of four. For us the obstacles are that instances move and animate (their reuse assumes a static scene), lists get longer, and the result is no longer exact. A conservative variant restricted to static instances is conceivable but would be a large change to the pipeline for an approximate result.
- HiGS and CaT-GS both replace "one thread walks a tile's whole list" with "many units each take a bounded slice, then composite". Our notes measure that weakness directly (about 15 million items a second for one thread on a long list), and our tile-list builder already uses fixed 256-entry chunks for the same reason; the rasteriser does not. Slicing the rasteriser's work the same way is the natural extension. Costs: a slice cannot stop early on the strength of earlier slices unless they are processed in rounds, an intermediate colour+transmittance buffer per slice is needed, and our reorder window (which holds splats back across what would be slice boundaries) may not compose, as HiGS itself warns for per-pixel ordering.
- Warp-level culling and HiGS's kernels rely on NVIDIA warp votes and shuffles. Our notes already rule out porting StopThePop's kernel for that reason; the same caution applies. Our exact ellipse tile test already delivers part of the benefit.
- SHLS's greedy "most error removed per splat" heap is a workable design for a frame-wide splat budget across instances: each instance's LOD step has a known splat cost and an error estimate (pixel spacing times covered pixels). It is CPU-side and per-instance, so cheap at our instance counts.

### Gaps

- No 2026 paper found does cluster or meshlet culling of splats with a depth pyramid in the usual game-engine sense; the closest are the Eurographics poster (unread beyond the abstract) and 2025 baselines (Virtualized 3D Gaussians, NVGS).
- No 2026 paper reports culling or LOD for many moving or skinned instances; SCION is a storage representation with no run-time evaluation.
- The poster's opacity-volume resolution, occlusion-map construction, batch count and all numbers are unknown to me. The warp-level culling paper's speedups are unknown to me (only an unlabelled table fragment surfaced).
- SHLS does not give its error formula or its table's size, and is not peer reviewed.

## Which give compact runtime representations that decode in the shader, and what are the bytes-per-splat and decode cost?

### Takeaway

The concrete 2026 data points are: 13 bytes per splat plus a 16-byte header per box of up to 128 (17.3 bytes average including view-dependent colour codebooks) in AbacusGS, decoded inside the projection kernel; a 16-byte geometry+colour record (the Spark layout, as reported by Hahlbohm et al.); 16 bytes per projected splat in WebSplatter; and for view-dependent colour only, 8-32 bytes instead of 192 (HiGS, Said and Rauwendaal, Hahlbohm et al.). Decode cost is reported once: HiGS found inline decoding made the projection kernel 23% faster than reading uncompressed half floats, because memory traffic fell.

### Cited Findings

#### Kept papers for this question

| Paper | Authors | Venue / id | Date | Read depth |
| --- | --- | --- | --- | --- |
| AbacusGS: Gaussian Splatting without Per-Splat Sorting | Jiacheng Ding, Yanliang Qi, Cong Guo, Peihua Mai | arXiv 2611.01534 | 2026-11-01 | Full text |
| Compact Neural Appearance Models for Efficient Gaussian Splatting | Florian Hahlbohm, Jorge Condor, Linus Franke, Martin Eisemann, Marcus Magnor | arXiv 2609.05255 | 2026-09-04 | Full text, first 100k of 120k characters |
| Compression of 3D Gaussian Splatting Data Using GPU-friendly Graphics Texture Coding | Amir Said, Randall Rauwendaal (Qualcomm) | arXiv 2607.14513; related HPG 2026 poster "Leveraging Hardware-Based Compression for Gaussian Splatting" | 2026-07-16 | Full text |
| HiGS (see previous section) | Pająk, Bisson, Lima | arXiv 2606.00352 | 2026-05-29 | Full text |
| SHLS, WebSplatter (see previous section) | | | | |

#### Whole-splat records

- AbacusGS splat record, 13 bytes: position 10 bits per axis relative to the box's octree cell (30 bits); opacity, three base-colour values and mean log-scale at 8 bits each (40 bits); a 16-bit index into a shape codebook (scale anisotropy and rotation together); a 16-bit index into a colour codebook (SH bands 1-3). Two codebooks of 65,536 entries, built by sensitivity-weighted k-means; isotropic splats share one shape code. Box header 16 bytes (start offset, octree cell, culling radius, an axis). Boxes hold at most 128 splats and average 31 — [AbacusGS HTML](https://arxiv.org/html/2611.01534)
- Average 17.3 bytes per splat in GPU memory including codebooks and headers, against 236.5 bytes for a standard 3DGS model with SH; file 17.1 bytes per splat; load to first frame 69 ms against 293 ms — [AbacusGS HTML](https://arxiv.org/html/2611.01534)
- Decode: the CUDA renderer decodes "inside its projection kernel, with no separate decompression pass"; the OpenGL renderer still uses decoded floats (shader decode not implemented). CUDA frame time with compact data vs floats, same ordering: 1.33 vs 1.41 ms at 1x, 4.49 vs 5.06 ms at 4K (RTX 6000 Ada) — i.e. compact data was faster — [AbacusGS HTML](https://arxiv.org/html/2611.01534)
- Quality of the compact model needs 10,000 fine-tuning steps: Mip-NeRF 360 27.26 dB against 27.49 dB retrained 3DGS — [AbacusGS HTML](https://arxiv.org/html/2611.01534)
- Its headline idea (sort boxes only; each box's splats are pre-sorted along a fixed axis and read forwards or backwards) loses 1.27 dB without order-aware fine-tuning, 0.13 dB with it — [AbacusGS HTML](https://arxiv.org/html/2611.01534)
- Reference points it cites: PlayCanvas compressed PLY at 16 bytes per splat with bounds per 256-splat chunk — [AbacusGS HTML](https://arxiv.org/html/2611.01534)
- The 16-byte layout used in Hahlbohm et al.'s WebGL viewer ("Spark-style"): half-float mean (6 bytes), 8-bit log-scale codes (3 bytes), 24-bit octahedral-folded quaternion (3 bytes), 8-bit base colour (3 bytes) and 8-bit opacity (1 byte) — [Compact Neural Appearance Models HTML](https://arxiv.org/html/2609.05255)
- SHLS: 32 bytes per splat on the GPU, in a fixed pool of 64K-splat pages sized once — [SHLS PDF](https://zenodo.org/records/24039876/files/paper.pdf)
- WebSplatter's projected-splat record: two ellipse axes as half-float pairs (8 bytes), depth (4 bytes), RGBA8 (4 bytes), about 16 bytes; peak VRAM 1.20 GB for a 5.8M-splat scene — [WebSplatter HTML](https://arxiv.org/html/2602.03207)

#### View-dependent colour (not used by our renderer; recorded for completeness)

- HiGS packs degree-3 SH from 192 to 32 bytes per Gaussian: YCoCg-R decorrelation, square-root gamma quantisation at 6 bits luma and 4 bits chroma, per-basis percentile scaling. About 55.6 dB against the float reference. Inline decode cut projection-kernel time by 23% on average against streaming uncompressed half floats; total frame time fell about 7% at 1080p — [HiGS HTML](https://arxiv.org/html/2606.00352v1)
- Said and Rauwendaal store SH coefficients (pre-multiplied by opacity, scaled so 99.5% fall in range, 8 bits) in block-compressed textures and let the GPU's texture hardware decode them: BC1 at 8 bytes or BC7 at 16 bytes per primitive for all 16 SH vectors, or about 9 bytes with BC7 for the base colour and BC1 for the rest (38-40 dB against float rendering on three scenes). Primitives are reordered by a bit-interleaved key of their base colour to make blocks coherent. No decode timings; positions, shape and opacity are left as 32-bit floats — [Said and Rauwendaal HTML](https://arxiv.org/html/2607.14513v1)
- The same page's table and text disagree about whether colour sorting helps (some sorted rows are lower than unsorted) — [Said and Rauwendaal HTML](https://arxiv.org/html/2607.14513v1)
- Hahlbohm et al. replace 48 SH floats (192 bytes) with a base colour plus eight latent features (28 bytes) decoded by one small shared network (two hidden layers of 16, 816 weights, 560 multiply-accumulates per Gaussian in WebGL). WebGL frame times at 1280x720: MacBook M1 Pro 13.2 ms for 6M splats and 6.4 ms for 1.5M; iPhone A18 Pro 45.1 ms and 18.5 ms. The decoder cannot be analytically rotated, which the authors note complicates scene composition — [Compact Neural Appearance Models HTML](https://arxiv.org/html/2609.05255)
- SHIN's record sizes for the standard format, by retained SH degree 0 to 3: 68, 104, 164, 248 bytes; it assigns a degree per Gaussian by score per byte — [SHIN HTML, arXiv 2611.10652](https://arxiv.org/html/2611.10652)
- Mobile-GS reaches 4.6 MB models (from 839.9 MB) and 127 fps cold / 74 fps thermally settled on a Snapdragon 8 Gen 3 at 1600x1063, but through training: first-order SH distilled from a teacher, sub-vector codebooks of 1,024 entries, Huffman coding, and a sort-free blend — [Mobile-GS HTML, arXiv 2603.11531](https://arxiv.org/html/2603.11531)
- MEGS2 (ICLR 2026) replaces SH with spherical Gaussian lobes and prunes lobes and primitives jointly: "50% static VRAM reduction and a 40% rendering VRAM reduction", by training — [ICLR 2026 abstract](https://proceedings.iclr.cc/paper_files/paper/2026/hash/8142f95bd82ae1693e7afccd034b78be-Abstract-Conference.html)

### Inferences

- Our 32-byte record is already at the level of the lean deployed formats (SHLS uses 32; Spark and PlayCanvas use 16). The 2026 evidence says a further halving to 16 is routine and to about 11-13 is possible with a shape codebook, and two independent measurements (HiGS, AbacusGS) found that decoding in the projection kernel was faster than reading wider data. That matches our own finding that the number of bytes fetched per splat matters.
- A plausible 16-byte layout for us, combining the pieces above: position quantised relative to the model's bounding box (instancing already gives us a local frame, so half floats or 16-bit fixed point per axis, 6 bytes); two in-plane log-extents at 8 bits (our flat splats need no third); octahedral rotation in 24 bits; and colour. For palette art the colour could be a one-byte palette index, which no paper here does but which follows directly from our content. This is my proposal, untested.
- Risks of quantising: 8-bit log scales and 24-bit rotations were validated on soft photo-trained splats; on hard-edged flat splats a rotation error tilts a visible plane and could show as lighting noise when `--lit` is on, since our normals come from the splat's thinnest axis. Position quantisation on a regular lattice could produce visible beating between the lattice and the quantisation grid.
- AbacusGS's shape codebook suits mesh-generated lattices well in principle: splats of one triangle share one rotation and one footprint, so "shape" is nearly per-triangle. Our `BoundSplat` already stores the triangle index; a per-triangle shape with a per-splat (u, v) would shrink bound splats far below 32 bytes without any codebook training. Again my inference.
- The mesh-bound path regenerates all splats each pose, so the 32-byte output record there is a transient GPU buffer; its size affects memory traffic in the cull pass but not asset size.
- The view-dependent colour work (HiGS packing, BC1/BC7, neural decoders, spherical Gaussians) does not apply while we use base colour only. If view-dependent colour were ever added, HiGS's 32-byte scheme is the only one with a measured decode win and no training; on Apple GPUs the hardware block format would be ASTC rather than BC, which the Qualcomm paper mentions but did not test.
- AbacusGS's sort-avoidance needs fine-tuning against photos to hide its ordering errors, and our opaque hard-edged splats would show wrong-order errors more plainly than soft ones. I would not lift it.

### Gaps

- No 2026 paper measures shader-side decode cost on Apple GPUs or in Metal; all decode timings are CUDA on NVIDIA.
- No paper gives a compact format designed for flat (2D) or mesh-bound splats, or one using a colour palette.
- AbacusGS has no released code yet ("will be released"), and its shader decode path is not implemented. The Spark and PlayCanvas layouts are software releases, cited here second-hand through 2026 papers; I did not read their own documentation.
- Said and Rauwendaal give no decode or frame timings at all, and their table is internally inconsistent on sorting.
- About 20% of the Hahlbohm et al. page (the end) was not read.

## How do these apply to splats generated from meshes, where a ground-truth surface exists to regenerate LODs from?

### Takeaway

No 2026 paper addresses this case directly, so everything here is inference from the papers above: with a mesh we do not need merging to build levels (regenerating from the surface is exact and avoids fat cross-crease blobs), and what is worth lifting is the selection and budgeting machinery — per-cluster screen-size tests evaluated in parallel, prefix-ordered buffers with area-preserving scale compensation, a frame-wide splat budget, and baked instance visibility — plus the merge formulas for the one place we lack a mesh, models loaded from files.

### Cited Findings

- Every post-hoc LOD method found starts from a photo-trained model and has no surface to consult: Budgeted-GS "turns any trained 3DGS model into a factoring tree" — [arXiv 2610.03162](https://arxiv.org/abs/2610.03162); NanoGS operates "without requiring source images, camera poses or retraining" on an existing splat set — [NanoGS HTML](https://arxiv.org/html/2603.16103v1)
- Budgeted-GS's theory predicts, and its synthetic cartoon control confirms, that for surface scenes error falls as the inverse square root of the primitive count (measured slope -0.549 to -0.551) — [Budgeted-GS HTML](https://arxiv.org/html/2610.03162)
- KoalaGS's pilot study: "simple regions contain too many Gaussians and degrade as much as complex ones at lower budgets, despite being inherently cheaper to represent" — [arXiv 2610.28615](https://arxiv.org/abs/2610.28615)
- A learned merger beat heuristic moment matching on all metrics in one 2026 ablation (feed-forward reconstructions, BMVC 2026) — [Faasch, Kall, Stachniss, BMVC 2026 PDF](https://www.ipb.uni-bonn.de/wp-content/papercite-data/pdf/faasch2026bmvc.pdf) (search summary only)
- HLoD's hierarchy uses a scale ratio of 2 between levels and two children per expansion by default — [hlod-gs README](https://github.com/serio42/hlod-gs); our levels also double in spacing — `/Users/stefanwebb/Code/misc/gaussian-splat-pixels/README.md`
- Luxar's level rule (coarsest level whose median splat projects within 1.5 CSS pixels) and FilterGS's (projected 3-sigma radius at most 3 pixels) bracket our default of 3 pixels between splats — [Luxar on bioRxiv](https://www.biorxiv.org/content/10.64898/2026.09.22.753676v1.full) (snippet), [FilterGS HTML](https://arxiv.org/html/2603.23891)
- Mesh-related 2026 work found is about the opposite direction or about rendering, not LOD: UniMGS (arXiv 2601.19233) unifies mesh and splat rasterisation with proxy-based deformation (title and abstract listing only) — [arXiv 2601.19233](https://arxiv.org/abs/2601.19233)
- Hahlbohm et al. note that a shared learned decoder "cannot be analytically rotated", complicating composition of instances — [Compact Neural Appearance Models HTML](https://arxiv.org/html/2609.05255)

### Inferences

Ranked by my estimate of value for effort on our renderer. None of these has been tried.

1. **Finer-grained selection for mesh-bound models (from FilterGS, HLoD, Budgeted-GS).** Keep the doubling lattices, but decide the level per cluster of triangles (or per triangle) instead of per instance, with the test evaluated independently per splat or per cluster in the cull kernel: draw a level-l splat when its lattice spacing projects to at most `lodPixels` and the next coarser spacing does not. Cost: the cull pass must look at all levels' splats of a visible instance (or a per-cluster range table), where today it looks at one level. Benefit: large or close instances (terrain, buildings, a character filling the screen) stop being drawn entirely at the finest level. Risk: where two levels meet on one surface, splat density and footprint size change abruptly; with soft footprints this is mild, with hard-edged opaque splats a seam may be visible. Overlaps what we do (same threshold), extends its granularity.
2. **Prefix-ordered lattices with scale compensation (from Matryoshka/KoalaGS framing plus Budgeted-GS's sqrt(r) rule).** Generate each model's splats in a coarse-first progressive order and draw a per-instance prefix, enlarging in-plane extents by sqrt(N/k). One buffer instead of several lattices (the lattices at doubling spacings cost about a third more splats than the finest alone), continuous LOD, small steps. Risk: a prefix of a per-triangle lattice is only even if the ordering is progressive across the whole model, which needs care for triangles of very different sizes; the enlarged survivors blur colour boundaries inside a triangle; skinned models still pay to rebuild whatever prefix is drawn.
3. **Frame-wide splat budget (from SHLS and Budgeted-GS).** Choose per-instance levels by spending a global budget on the upgrades that remove most screen error per splat. This turns `lodPixels` from a fixed quality setting into a guarantee on the splat count reaching the sort, which is what our frame time depends on. Cheap (CPU, per instance). Risk: levels flicker when the budget is tight unless hysteresis is added.
4. **Baked instance visibility (from SHLS).** See the culling section. Independent of how splats are made; fits game levels.
5. **Moment-matched merging for file-loaded models (NanoGS / Budgeted-GS formulas).** These models have one level today. Build levels offline by Morton-bucket or kNN-pair merging, using in-plane area as the mass for flat splats and a colour term in the cost so palette regions do not bleed. NanoGS's reported quality at a 10x reduction (a 3.3 to 7.9 dB drop on photo scenes) says to expect clearly visible loss at strong ratios; mild ratios used only at distance are the realistic target. For mesh-generated models this is unnecessary — regenerate from the mesh.
6. **Budget allocation by content (from KoalaGS and the N^(-1/2) law).** When generating splats from a mesh, flat single-colour regions need far fewer splats than regions with colour detail or silhouette edges. Our lattice density is chosen from triangle size alone. The square-root law suggests halving error needs four times the splats, so density is better spent where error is visible (silhouettes, colour boundaries) than uniformly. This is a generation-time idea, at the edge of this note's scope.
7. **Cross-fading between levels (from MorphGS and CLoD-GS).** With a mesh, parent and child lattices are exactly aligned, so a short opacity cross-fade over a band of the LOD parameter is well defined. It costs drawing two levels inside the band. Whether it is wanted is a style question: under the pixel-art post effect (low resolution, palette quantisation) a soft cross-fade may itself dither or flicker, and a hard switch with hysteresis may look better. Worth an experiment before any implementation.

Where a ground-truth mesh changes the conclusions of the papers:

- Merging error disappears as a concern for mesh-bound models; the papers' main difficulty (which neighbours to merge, how to keep appearance) is replaced by a sampling question we already solve with lattices.
- Normals and exact depth planes survive LOD changes for free when levels are regenerated, which matters for our lighting and G-buffer; a moment-matched merge across a crease would produce a normal belonging to neither face.
- Skinning: every 2026 hierarchy is static. Ours must hold under deformation, which the mesh binding gives us (levels are defined in triangle coordinates) and which none of the tree-based methods provide.

### Gaps

- No 2026 paper was found on LOD for mesh-bound, skinned or procedurally generated splats, nor on LOD under a pixel-art or other stylised post effect; the applicability claims above are untested inferences.
- No evidence on how popping at LOD switches is perceived for opaque, hard-edged splats; all perceptual work found (the SIGGRAPH 2026 contrast-sensitivity paper, VR-HTGS) concerns photo captures and foveated VR. For reference, the SIGGRAPH paper stores a precomputed eccentricity threshold per upper-level Gaussian and reports 40% fewer primitives — [project page](https://csf-3dgs.github.io/csf-3dgs/), [ACM DL](https://doi.org/10.1145/3799902.3811221) (search summary and abstract only); VR-HTGS adapts the tile rasteriser to "a heterogeneous tile layout following the gaze position" and reports 120+ Hz for scenes of millions of Gaussians — [VMV 2026 abstract, DOI 10.2312/vmv20261013](https://doi.org/10.2312/vmv20261013), [code](https://github.com/nerficg-project/VRHTGS) (abstract only). Neither is relevant to a monitor game without eye tracking.
- Venue coverage is uneven: SIGGRAPH Asia 2026 (December) papers are mostly not yet indexed; the SIGGRAPH 2026 and ECCV 2026 programmes were sampled through search and OpenAlex, not read in full; I3D 2026 was not checked separately. Thirteen further arXiv topic queries (compression, foveated, mobile, spherical harmonics, instancing and others) failed with HTTP 429 and were replaced by OpenAlex queries, which index arXiv less completely.
