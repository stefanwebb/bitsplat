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

## Not kept

## Not tried, and why
