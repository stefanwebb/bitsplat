# Experiments from the flagged papers

`relevant.md` flags 1,367 papers. This file records what was done with them: the ideas drawn out, which were built and measured in the renderer, and what happened to each. An idea is kept only if a measurement says it wins; the rest are written up so they are not walked twice. Timings are GPU time on an Apple M5 (10-core GPU); the options named are the ones that switch each kept idea off again for comparison.

Each entry names the papers the idea came from by their citation keys in `index.jsonl`. The papers were read as abstracts only, so "from" means the abstract suggested the experiment, not that the paper's method was ported.

## Kept

### A profile of the moving frame (`--profile`)

- **From:** `luo2026u` (RoofGS: a roofline analysis decides where to work), `tan2026i` (TileGS: profile first), `feng2024f` (FlashGS: a pipeline rebuilt after profiling).
- **Built:** frames cut off after successive stages and timed; a stage's cost is what its frame took beyond the one before.
- **Found:** on the authored scenes the rasteriser and the tile lists are not where a moving frame goes. The market at 1920x1200 in the pixel-art preset spends 1.9 ms rebuilding every posed splat and 1.4 ms on the shadow map, out of 6.2 ms, and neither depends on what is on screen. On the galaxy and the graveyards the split rounds and the rasteriser dominate as before.
- **Verdict:** kept, as a diagnostic. It is what pointed at the next four entries.

### The shadow map and bounce probes kept between frames (`--no-light-cache` turns it off)

- **From:** `zhang2026dl` (CaT-GS: repeated preprocessing across frames, inter-frame caching), `tao2026c` (GSReuse) and `zhou2026am` (TemporalGS), which reuse earlier frames' buffers.
- **Built:** the map and the probes are remade only when the scene, the sun, the glass threshold or procedural motion has changed. The camera is not among the things they depend on.
- **Measured:** summed moving frames at 1920x1200, camera turning in a still scene: market 22.4 to 17.5 ms, tavern 25.1 to 20.7 ms, desert 14.5 to 12.7 ms. Images identical (the market differs by its usual run-to-run noise, 0.05% of pixels, with or without the cache).
- **Verdict:** kept, on by default. No gain while the scene animates.

### The shadow map stamped from a matched level of detail (`--no-shadow-lod` turns it off)

- **From:** the level-selection papers, which pick a level by projected size: `kerbl2024`, `yang2025w` (virtualised Gaussians), `wang2026fy` (Budgeted-GS). Here the projection is the sun's.
- **Built:** each instance is stamped from the coarsest level whose splats are at most 1.5 texels of the map apart.
- **Measured:** the desert stamps 60,905 splats in place of 2,226,677; the stage falls from 1.18 to 0.57 ms and animated frames from 5.10 to 4.65 ms at zoom 1. Its picture differs from the finest level's in 6.8% of pixels (31.6 dB), all dither along shadow edges. Market, tavern, shrine, throne and pass choose their finest level anyway (it is already 1.1 to 2.5 texels apart) and are unchanged. A looser threshold of 2.5 texels took a further 0.4 ms off the market but changed 3% of its pixels, so 1.5 stays.
- **Verdict:** kept, on by default.

### Only the splats whose bones moved are rebuilt (`--rebuild-all` turns it off)

- **From:** the split of a scene into a static and a moving part: `zhang2026dl` (CaT-GS caching), and the animation papers that keep splats in face-local coordinates so that only what deforms is touched (`song2026i` ProgressiveAvatars, `wang2025bo` 3DGM). The earlier report's row 9 (static and dynamic sort streams, Mobile-4DGS) was the same thought applied to the sort, where it did not pay.
- **Built:** a posed model rebuilds the splats of the clusters whose bones changed since the last pose, as a few runs of the buffer.
- **Measured:** the rebuild pass at 1920x1200: tavern 1.55 to 0.08 ms, market 1.9 to 0.6 ms, forge 1.0 to 0.19 ms; meadow and trireme unchanged (every cluster has a moving bone). Animated frames at zoom 1: market 6.23 to 4.88 ms, tavern 6.76 to 5.12 ms, forge 5.32 to 4.48 ms. Images match a full rebuild to within run-to-run noise on eight animated scenes posed over nine frames (`--animate 8`).
- **Verdict:** kept, on by default.

### A shadow map of the still casters (`--no-shadow-split` turns it off)

- **From:** the same static and dynamic split, applied to shadows: `zhang2026dl` (CaT-GS inter-frame caching), `mir2026a` (shadow maps for animated splat avatars set in static scenes).
- **Built:** casters that have not moved are stamped once into their own map; each frame it is copied and the moving clusters and instances stamped over it. The moving set is found as it happens and only grows.
- **Measured:** the shadow stage at 1920x1200: market 1.23 to 0.84 ms, tavern 1.11 to 0.67 ms, forge 0.65 to 0.41 ms, throne 0.90 to 0.56 ms. Animated frames at zoom 1: market 4.81 to 4.45 ms, tavern 5.25 to 4.76 ms, forge 4.49 to 4.29 ms, throne 4.38 to 4.15 ms. Images match full stamping to within run-to-run noise on nine scenes.
- **Verdict:** kept, on by default.

### The eye is snapped, not the image, under a perspective camera (`--no-eye-snap` turns it off)

- **From:** `ebert2026` (Texel Splatting: render from a fixed, grid-snapped world point so that translation does not re-sample the picture).
- **Built:** the translation half of it. With `--snap` and a perspective camera the eye is moved sideways by the leftover at the centre's depth, where before the image was shifted, which only puts one depth on the grid. The cube map and the re-splatting of texels as world-space quads were not built: they give up the screen-aligned pixel grid, which this project wants kept.
- **Measured:** `--shimmer` at 960x600 on a slow pan, pixels changing in frames between whole-pixel steps: fox 0.24% to 0.00%, castle 0.86% to 0.01%, meadow 1.32% to 0.08%, market 10.1% to 0.20%, desert 12.8% to 0.02%. Over all frames: fox 0.24% to 0.20%, market 14.6% to 12.4%, desert 16.3% to 14.0%, castle and meadow level. The tool gained the second figure for this.
- **Verdict:** kept, on by default with `--snap`. The picture now holds still between steps and re-samples on them; parallax is stepped. Turning the camera is untouched.

### Shadows from lamps (`--lamp-shadows`)

- **From:** `mir2026a` (deep shadow maps for splats, tabulated in octahedral atlases round each light and sampled per splat), `du2026b` (variance soft shadows from light-space depth moments, with no ray marching).
- **Built:** an octahedral map of nearest distances per lamp, for the first eight; blurred into the mean and mean square; each lit splat reads one texel and applies Chebyshev's bound. Transmittance through translucent casters (the "deep" part) was not built: casters are opaque or not there.
- **Found on the way:** stamping each splat's centre distance, as the sun's map does, covered grazed floors in self-shadow; each texel now takes the distance at which its own direction meets the splat's plane. Glowing splats and anything within 6% of a lamp's range must not cast, or lamps are shut in by their own flames and fittings.
- **Measured:** animated frames at 1920x1200 with the still and moving casters split as for the sun: tavern 4.69 to 4.84 ms, crypt 2.72 to 2.84 ms, adventurer (whose lantern moves, so everything is stamped again) 3.05 to 3.16 ms. Without the split the crypt's went to 4.51 ms. Camera moves in a still scene cost nothing measurable.
- **Verdict:** kept, as an option; the `torchlight` show uses it.

### Depth of field (`--dof APERTURE[,FOCUS]`)

- **From:** `dai2026j` (closed-form defocus inside the rasteriser), `lee2026a` (focal length and depth of field as style controls for cartoon rendering of splats). The subagent's read of the medium and low papers confirmed the renderer had no depth of field.
- **Built:** first the paper's way, see "Not kept" below. Then a gather on the drawn image and its depth: every pixel's signed blur disc is kept beside its colour, and each pixel gathers what neighbours spread onto it, exactly over the 5 x 5 round it and on rings beyond. Also `--dof-reference N`, which averages N pinhole pictures from all over the lens, to score either against.
- **Found on the way:** soft fringes have no depth (no splat carries them past half opacity) and were blurred as background until each took the depth of the nearest surface; that alone took the T-Rex from 36.1 to 41.1 dB. A spiral with one tap per ring left rings round silhouettes; evenly spread ring taps removed them. Per-tap sines and cosines were a third of the cost.
- **Measured:** PSNR against 256 lens samples at 960x720, sharp picture then with `--dof`: castle 28.8 and 36.6 dB, nine graveyards 24.5 and 32.0, tavern show 35.6 and 40.2, market 21.5 and 26.0, T-Rex at aperture 0.2 27.7 and 33.2. About 4 ms at 1920x1200, 0.5 ms on the pixel-art grid.
- **Verdict:** kept, as an option; the `miniature` show uses it.

### A measure of popping (`--popping`)

- **From:** the ordering papers measure popping before treating it: `radl2024` (StopThePop), `younes2026` (3DSS), `gendrin2026` (Gala), `na2026c` (which measures temporal stability of hatching).
- **Built:** a very slow turn (0.0005 rad a frame), and per pixel the second difference in time: how much a frame's change differs from the changes before and after it. A pixel jumps when that exceeds four levels a channel.
- **Found:** popping is already rare on the test models with plain blending (0.007% to 0.05% of pixels a frame). The existing reorder window (`--window`), which cuts depth-order error 4 to 10 times, makes four of five models jump more: toadstool 0.008% to 0.093%, T-Rex 0.007% to 0.020%, soft castle 0.052% to 0.193%, opal 0.030% to 0.058%; graveyard 0.029% to 0.019%.
- **Verdict:** kept, as a diagnostic, and the window's documentation now says what it measured.

## Not kept

### Surface layers: averaging the splats of one surface

- **From:** `younes2026` (3DSS: surfels grouped into surface layers by overlap in depth, each composited with a coverage opacity from its accumulated weight), `gendrin2026` (Gala: overlapping Gaussians of one surface accumulated by weighted average, alpha blending kept between surfaces).
- **Built:** in the rasteriser, a layer gathers the splats whose surfaces meet the pixel's ray within one thickness of the layer's first; their colours are averaged by alpha and the layer blended over what is behind with their summed alpha.
- **Measured:** `--popping`, pixels that jump, plain blending then layers: toadstool 0.008% and 0.080%, T-Rex 0.009% and 0.035%, soft castle 0.051% and 0.097%, graveyard 0.029% and 0.064%, opal 0.029% and 0.004%.
- **Verdict:** not kept. Order within a layer stops mattering, but membership of the layer is a threshold that splats cross as the camera turns, which jumps more often than the order flips it removed. A soft membership might do better; the abstracts do not say how either paper decides it.

### A Kuwahara filter before the palette

- **From:** `na2026b` (a three-stage non-photorealistic post-process for splats: a Kuwahara filter abstracts colour into painterly regions before edges are found).
- **Built:** the classic filter as a scene effect before the palette: each art pixel takes the mean of whichever of the four square regions meeting at it varies least. The hope was that flattening detail would also steady the palette match.
- **Measured:** `--flicker` on the pixel-art preset at 960x600, pixels changing and changing straight back, without and with a radius of 1: fox 0.005% to 0.013%, castle 0.028% to 0.063%, meadow 0.090% to 0.183%, market 0.54% to 1.12%. A radius of 2 was no better.
- **Verdict:** not kept. Which region varies least is a choice, and it flips from frame to frame as the picture moves, taking a whole patch's colour with it. The existing clean-up (`--clean-pixels`) and hysteresis do the steadying without that.

### Depth of field by widening each splat's footprint

- **From:** `dai2026j`.
- **Built:** in the projection, each splat's covariance widened by the variance of the lens disc at its depth, and its opacity scaled by the ratio of areas.
- **Measured:** against the same 256-sample reference: castle 29.8 dB (sharp 28.8), T-Rex 42.0 (41.6), toadstool 33.7 (37.1), tavern 32.9 (35.6). Worse than no blur on two of four.
- **Verdict:** not kept. On surfaces of overlapping opaque splats, many widened faint splats blended front to back close up again, so blurred edges stay solid. The gather above replaced it.

### A cheaper exponential in the blend loop

- **From:** `luo2026u` (RoofGS: a bit-level fast exponential with an error bound), `ding2026j` (SHARP-GS: forward differencing in place of per-pixel exponent evaluation), `mueller2026` (polynomial kernels).
- **Built:** `exp(-r²)` replaced by `max(0, 1 − r²/16)^16`, four squarings, which is within 0.012 of it everywhere.
- **Measured:** still frames at 3024x1890. Galaxy 2.93, 6.04, 5.86, 6.11 ms became 2.79, 5.80, 6.06, 6.43 (faster framed, slower close up); the T-Rex's 0.69, 2.04, 3.86, 3.77 ms became 0.79, 2.44, 4.51, 4.41, 17% slower.
- **Verdict:** not kept. The exponential is not what a blended splat costs on this GPU; the earlier kernel result (the gain is the smaller footprint, not the cheaper function) holds. Forward differencing needs a thread to walk a row of pixels, and here every pixel is its own thread.

## Not tried, and why
