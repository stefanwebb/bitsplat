# Performance notes: what was tried and ruled out

Findings from optimising the renderer, kept so that dead ends are not walked twice.
All timings are GPU time from `--benchmark` on an Apple M5 (10-core GPU), mostly on the 3-million-splat galaxy stress scene (`tools/make_stress.py`) at 3024x1890.
They are specific to this GPU and to this pipeline; a different architecture could change the answers.

## What this GPU is fast and slow at

These measurements explain most of the results below.

| Operation | Measured | Consequence |
| --- | --- | --- |
| One thread walking a long list | About 15 million items a second: 1 million items took 68 ms on one thread | Anything where a single thread handles a whole tile's or region's list stalls on dense regions |
| Many threads each scanning a short chunk | 65,536 threads x 1,000 items in 0.56 ms, roughly 100 billion tests a second in total | Reading the same data many times over is nearly free if every thread's share is short |
| One radix-sort pass | 0.33 to 0.47 ns per element (about 1.4 ms for 3 million) | The baseline any alternative has to beat |
| Scattering to random positions | 3.8 ms for 3 million (key, value) pairs, 2.7 times a radix pass | "Claim the next free slot" designs lose to the radix sort |
| A random read by index | About 0.6 ns each (1.9 ms to fetch 3 million 8-byte boxes in depth order) | The number of scattered reads matters, not their size |
| One thread writing to 16 places at once | 11 ms for 9 million entries, against 2.4 ms when each thread writes one contiguous run | Give every thread a single output run, even if that means reading the input 16 times |
| Per-thread arrays indexed at run time | The reorder window was 5 to 20 times slower with arrays than without it; as vectors in registers it costs about 2 times | Keep per-thread state in scalars or vectors, with loops of fixed length |

## Ruled out

### Counting sort for the depth sort

Replace the first radix passes with one counting sort over the low 16 bits of the key: count per bucket while culling, prefix-sum, then let each splat claim the next free position in its bucket with an atomic add. Followed by one radix pass on the top 8 bits, this kept 24-bit precision in "two" passes.

It produced an identical image but was slower: 22.9 ms per moving frame against 21.3 ms for three radix passes. The atomic scatter alone took 3.8 ms, against 1.4 ms for the radix pass it replaced.

### Building tile lists by atomic scatter

Count entries per tile with atomic adds, prefix-sum over tiles, then write each entry to its tile's next free position. This is the usual sort-free binning.

Not built. The counting-sort result above put scattered writes at 2.7 times the cost of a radix pass per element, and the tile lists would have many more write fronts than 65,536 buckets. The entries would also arrive in no particular order within a tile, which needs the per-tile sort below.

### Sorting each tile's list separately

Any design that bins first and orders afterwards needs every tile's list sorted by depth. One thread per tile doing an in-place sort has a bounded amount of work in total, but a single thread manages about 15 million simple steps a second, so the frame waits for the densest tile: a tile holding 50,000 entries needs tens of milliseconds, and a zoomed-out model that lands in a few tiles needs seconds. The same applies to StopThePop's per-tile re-sort.

### Building lists with one thread per region

Sort the splats into coarse regions, then let one thread per fine tile (or per region) walk its region's list and pick out what touches it. Order is preserved for free and no atomics are needed.

Measured with a stand-in kernel: 16 threads each walking 1 million items took 68 to 115 ms, and 256 threads each walking 200,000 took 13 to 23 ms. The galaxy's core puts that many splats in one region. The splitting rounds now in use avoid this by giving each thread a fixed 256-entry chunk, whatever region it belongs to.

### The exact tile test on every scene

Testing each tile entry against its splat's ellipse costs a footprint fetch per entry, a random read. Forced on, it made the galaxy's moving frames 0.6 to 2.4 ms slower while shortening the lists by 13%. It pays where splats span many tiles, so the GPU enables it only when the chosen tile size needs 8 or more entries per visible splat.

### Carrying each splat's shape in its tile entries, to run the tile test without the fetch

The fetch can only be avoided by having the shape travel with the entry through the depth sort and every splitting round, which means entries of 16 bytes instead of 8 (an entry keeps only a box clipped to its current region, so the splat's own extent has to be stored again). Measured before building the test itself, by padding entries to 16 bytes with nothing in the extra half: the galaxy's moving frames went from 15.1, 18.2, 15.2, 12.3 ms to 18.7, 21.7, 17.5, 13.7 ms, and 25 graveyards lost 1.6 ms a frame. That is more than the fetch costs (0.6 to 2.4 ms on the galaxy), for the same 13% shorter lists. Not built.

### A wider reorder window, and the window as arrays

An eight-entry window cut depth-order error further than four (graveyard: 0.0084% of the depth range with none, 0.0028% with four, 0.0012% with eight, in the array version) but rasterising took 10 to 20 times as long. The four-entry window held in vector registers costs about twice the plain rasteriser. An eight-entry register version was not tried.

### Keeping the depth plane in the footprint record for the window

The reorder window needs each blended splat's depth at the pixel, which comes from a plane stored in a separate per-splat record, so it looked as if a second scattered read per blended splat was what made the window expensive. Moving the plane into the footprint record the rasteriser already reads (32 bytes growing to 48) changed the window's cost by nothing measurable (galaxy still frames 4.4 to 12.6 ms either way; graveyard 3.4 to 8.5 ms) and made the cull pass, which writes that record, about 1.2 ms slower per moving frame on the galaxy. The window's cost is the work per blended splat (the depth, and re-sorting four held fragments), not the read. Not kept.

### 24-bit depth keys for ordering accuracy

24-bit keys leave the measured depth-order error unchanged: the error comes from sorting by centre depth, not from key precision. They are still worth having for another reason: they remove the run-to-run differences between renders that 16-bit ties cause.

### The opacity-aware cut-off as a speed-up

Ending a faint splat's footprint where its alpha reaches 1/255 only shortens splats with opacity below about 0.21. Tile entries and frame times were unchanged on every test model. It stays in because it is free and correct.

### Porting other papers' kernels as published

From the research in `reports/`: 3D Convex Splatting renders 4.6 to 5.4 times slower than standard splatting in its own results; StopThePop's three-level queue kernel depends on NVIDIA warp intrinsics and fixed 16x16 tiles; the 2D Gaussian Splatting ray-splat intersection runs at 40 to 60% of standard speed in third-party measurements. None was ported as is.

### Occlusion culling on by default

The rasteriser records, per 16-pixel block, the depth by which the frame was opaque; the next frame's cull pass drops splats that lay behind that in every block they touched, plus a margin. It is implemented and can be switched on (`--occlusion-culling`), but stays off by default.

With a fixed margin of one block it made the galaxy's moving frames 20% faster (63.2 to 50.6 ms summed over four zoom levels), but a splat uncovered by the camera's own movement could go missing for a frame. Widening the margin with the splat's on-screen motion removed nearly all of those and most of the gain with them: 6% on the galaxy at the benchmark's turning speed (0.02 rad per frame), nothing on the authored models, and one faint blob still differed in one of 48 test images. The gain would be larger for slow camera moves, which nothing here measures.

A side effect worth keeping: making each rasteriser thread group one 16x16 block, which this needed, sped the rasteriser up by about 10% on its own.

### Skipping a splitting round

Tile lists are built in four rounds, each dividing regions 4 x 4, which reaches 256 tiles a side. Three rounds reach 64, enough whenever the chosen tile is at least four times the smallest allowed. Since the GPU chooses the tile size inside the same pass, the CPU picked the round count from the size wanted on the previous frame and capped the grid to match.

It worked (every tile list still checked out), but it never applied in any benchmark case: across the galaxy and graveyard at 3024x1890, 1920x1440 and 960x720, the chosen tile was always between one and three times the smallest, because the smallest is already sized to give about 250 tiles a side. It would only help extreme close-ups of very large splats. The frame-to-frame feedback it needs was not worth carrying for that, so it was not kept.

The top two rounds are still the least productive: they copy nearly every entry while multiplying few. Replacing them needs a different idea, not fewer of the same.

### Choosing the tile size by estimated cost

The tile size is the smallest that fits the entry buffers. The alternative tried: estimate each candidate size's cost as entries x (build cost per entry + tile area x rasterising cost per entry and pixel), and take the cheapest that fits.

With the build cost set from the galaxy's measurements (worth 175 pixels of rasterising), it chose larger tiles for big splats and was slower or no faster in every case: for example 25 graveyards at one zoom level went from 13.2 to 15.8 ms per moving frame, because entries fell from 7.0M to 4.3M (saving about 0.9 ms of building) while rasterising rose by 3.5 ms. Rasterising costs more per entry and pixel on opaque models than on the galaxy, by about 3.5 times, so no single constant is right; and with a constant small enough to be safe the rule picks the smallest size anyway. The smallest size that fits is already the best simple rule here.

### Chunked blending of dense tiles

Three 2026 papers (HiGS, Ryu and Yoo, CaT-GS; see `reports/Gaussian splatting 2026 papers.md`) split a long tile list into chunks blended in parallel and composited in order. Measured first with `--walk-stats`, which reports per-pixel walk lengths at the benchmark's zoom levels:

| Scene, framed (zoom 1) at 3024x1890 | Mean entries walked | Longest | Steps past each pixel's 256th | Block time in the top 1% of 16x16 blocks |
| --- | --- | --- | --- | --- |
| 25 graveyards (`halloween-wraith.ply --grid 5`) | 41.8 | 12,089 | 64.9% | 38.3% |
| galaxy | 15.6 | 2,690 | 23.8% | 31.5% |
| meadow, plain render | 22.5 | 1,954 | 22.3% | 19.9% |

So there is a tail on game content, not only the galaxy, and it is costly: capping every walk at 256 entries (a wrong image, as an upper bound on any gain) took the graveyards' still frame from 8.89 to 1.89 ms and the galaxy's from 2.52 to 1.48 ms. But the tail is total work, not imbalance: two thirds of all steps on the graveyards come after a pixel's 256th, and pixels walk them because almost nothing they meet covers them (a mean of 2 overlapping splats per pixel against 42 entries walked; at most 319 overlapping against 12,089 walked). They are pixels in gaps and at silhouettes, which never become opaque and so walk the whole list of their tile. Chunking moves that work to other threads without removing any of it, and the GPU is already full, so it was not built. Two attempts to make each wasted step cheaper failed:

- **A sub-tile mask per entry**: the last splitting round recorded which of the tile's 4 x 4 sub-cells each entry's ellipse reaches, so a pixel could skip an entry with one 16-bit load instead of fetching its footprint. Still frames barely moved (graveyards 8.89 to 8.07 ms) and computing the masks, a footprint fetch and 16 tests per finished entry, doubled moving frames (galaxy 61.7 to 123.5 ms summed). The step itself, not the fetch, is what costs.
- **Fetching the next entry while blending this one** (a one-deep software pipeline in the raster loop): much slower (graveyards' still frame 8.89 to 14.97 ms), presumably because the extra live registers cut occupancy, which is how this GPU hides load latency in the first place.

What would remove the work is smaller tiles (fewer entries that miss a pixel), which at 3024 pixels wide needs a fifth splitting round; that was not tried.

### A cheaper exponential

RoofGS and SHARP-GS (2026) both replace the per-pixel exponential, by a bit-level approximation or by forward differencing along a row. Tried here as `max(0, 1 − r²/16)^16`, four squarings and within 0.012 of `exp(-r²)`: still frames at 3024x1890 were 5% faster on the galaxy framed, 4% slower on it close up, and 17% slower on the T-Rex (3.86 to 4.51 ms). The exponential is not what a blended splat costs here. Forward differencing has no row to run along when every pixel is its own thread. Not kept.

### Depth of field by widening each splat

The splatting literature's defocus is closed-form: a splat seen through a lens is its footprint convolved with the lens's disc, so each projected Gaussian is widened by the disc it has at its depth and its opacity scaled down to carry the same light (Dai et al., 2026, with the error function for a true disc; tried here with a Gaussian of the disc's variance). Measured against the average of 256 pinhole pictures from all over the lens, it was barely better than no blur on the castle (29.8 dB against 28.8) and the T-Rex (42.0 against 41.6) and worse on the toadstool (33.7 against 37.1) and the tavern (32.9 against 35.6).

The reason is that this content is surfaces of overlapping opaque splats. Blurring is linear, and blending front to back is not: many faint, widened splats one over another close up again, so a blurred edge stays nearly solid out to where it should have faded, and things in front of the focus come out as fat blobs. A trained scene has that built into its opacities; an authored one does not. The effect that was kept gathers on the drawn image instead (`--dof`), which scored 4 to 8 dB above no blur on the same test.

### A Kuwahara filter before the palette

A 2026 non-photorealistic pipeline for splats abstracts the picture with a Kuwahara filter (each pixel takes the mean of whichever of the four square regions meeting at it varies least) before finding edges. Tried as a scene effect before the palette, hoping the flattening would also steady the palette match: it doubled flicker instead (pixels changing and changing straight back: castle 0.028% to 0.063%, meadow 0.090% to 0.183%, market 0.54% to 1.12%, at a radius of one art pixel). Which region varies least is a discontinuous choice, and it flips as the picture moves. Not kept.

### Averaging the splats of one surface instead of blending them in order

Two 2026 papers (3DSS, Gala) group the splats that meet a pixel's ray at one depth into a surface layer, average them by their weights, which does not depend on their order, and blend layer over layer. Built as an option in the rasteriser, with a layer as thick as a splat's surface can stray from its centre. By `--popping` it made four of five models jump more, not less (toadstool 0.008% of pixels to 0.080%, T-Rex 0.009% to 0.035%, soft castle 0.051% to 0.097%, graveyard 0.029% to 0.064%) and helped only the opal (0.029% to 0.004%). The order inside a layer no longer matters, but whether a splat is in the layer is a threshold, and splats cross it as the camera turns. Not kept.

The same measure says the existing reorder window makes most models jump more as well (see the README's `--window` row): its hard lines where planes cross move with the camera.

### Fading detail tiles out as they shrink

Detail tiles raise flicker on the pixel-art preset (castle 0.028% to 0.098%, fox 0.005% to 0.063%). Textured-splat papers choose a coarser texture level as a splat shrinks, so the tiles were faded out as their cells fell below a pixel. A fade strict enough to bring the flicker back down (cells under 1.5 pixels) removed the tiles at every scale they are used at, the close-up show included; a looser one (under 0.7) kept them and the flicker. Their cells are about a pixel across wherever the feature is on. Not kept.

### Choosing each splat's palette colour in the cull pass

The 2026 pixel-art material suggests deciding palette colours per splat, with a dither threshold of each splat's own, so that colour decisions ride on the surface and cannot crawl per pixel. Implemented (each splat took its nearest entry, or its second nearest by a hashed threshold, before rasterising) and measured with `--flicker` on the pixel-art preset at 960x600: it made pixels that change and change straight back more common, not less (fox 0.005% to 0.016%, castle 0.028% to 0.076%, tavern 0.208% to 0.259%, meadow 0.091% to 0.128%), and with dithering off it was neutral on the fox and still worse on the castle (0.004% to 0.008%). The splat-sized dither patches change with coverage, and the per-pixel path, with the orthographic camera, snapping and hysteresis, is already very stable. Not kept.

## Smaller findings

- Laying the radix sort's count table out group by group, not digit by digit, saved 0.6 to 1.4 ms per moving frame.
- Sorting the tile-list entries themselves by depth, instead of sorting slot numbers and gathering boxes afterwards, removed a 1.9 ms random-access pass.
- Folding the tile-size measurement into the cull pass saved about 1 ms.
- Recording each tile's range during the final split, instead of writing a tile number per entry and scanning for boundaries, saved about 0.7 ms.
- At low resolution the galaxy's moving frames cost almost as much as at full resolution: the camera-dependent passes scale with splats, not pixels.
- A polynomial kernel that reaches zero at its own edge (`--kernel linear`) cut the toadstool's tile entries from 2.88M to 1.20M at the verifier's worst view and summed moving frames by 13 to 40% on soft models (see the README). The gain is from the smaller footprint, which matches the 2026 paper's finding that tighter culling, not the cheaper function, is what pays.
- Choosing levels of detail per cluster of triangles adds a few hundred instance records per frame and some CPU work on posed models (a sphere per cluster round every bone that moves it); neither showed in frame times.
- `--profile` cuts frames off after successive stages to time each one. On the authored scenes it showed that moving frames were not going where the galaxy's go: the market spent 1.9 ms of 6.2 rebuilding every posed splat and 1.4 ms on the shadow map.
- The sun's shadow map and the bounce probes do not depend on the camera. Keeping them while the scene and the sun are unchanged took 18 to 22% off moving frames in still scenes with shadows (market 22.4 to 17.5 ms summed, tavern 25.1 to 20.7).
- Stamping the shadow map from the level of detail whose splats are 1.5 texels apart, not the finest, cut the desert's stamp from 2.2 million splats to 61,000 and its animated frames by 9%. Most scenes already have their finest level a texel apart and gain nothing. At 2.5 texels the market's shadows changed 3% of its pixels for 0.4 ms, which was not worth it.
- Rebuilding only the clusters whose bones moved since the last pose, instead of every splat of a posed model, took the rebuild from 1.55 to 0.08 ms in the tavern, 1.9 to 0.6 ms in the market and 1.0 to 0.19 ms in the forge: 16 to 24% of an animated frame. Nothing on the meadow or the trireme, where wind or swell bones touch every cluster.
- Keeping a shadow map of the casters that stand still, copying it each frame and stamping only the moving clusters over it, took the shadow stage from 1.23 to 0.84 ms on the market and 1.11 to 0.67 ms in the tavern, 5 to 9% of an animated frame. The copy costs what the clear did, so nothing is lost when everything moves.
