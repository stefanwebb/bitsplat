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

## Smaller findings

- Laying the radix sort's count table out group by group, not digit by digit, saved 0.6 to 1.4 ms per moving frame.
- Sorting the tile-list entries themselves by depth, instead of sorting slot numbers and gathering boxes afterwards, removed a 1.9 ms random-access pass.
- Folding the tile-size measurement into the cull pass saved about 1 ms.
- Recording each tile's range during the final split, instead of writing a tile number per entry and scanning for boundaries, saved about 0.7 ms.
- At low resolution the galaxy's moving frames cost almost as much as at full resolution: the camera-dependent passes scale with splats, not pixels.
