## New features

- **Triangle pipeline.** `--pipeline triangles` (the `` ` `` key now goes round tiles, texels, deferred, triangles) draws no splats: the meshes the splats are made from go through Metal's ordinary vertex and fragment stages, and the frame from there on is the deferred pipeline's, with the same steps of light, hard shadows and lines. It is there so that the two ways of getting a surface onto the art grid can be compared from one camera. Sun shadows, lamp shadows and bounce light are made from the triangles too, so nothing in the path reads a splat. Every built-in scene and every `.glb` can be drawn this way; a `.ply`, `.splat` or `.spz` cloud and the `opal` and `galaxy` scenes have no mesh, so the command line says so and the key skips the pipeline. See `docs/pipeline/triangles.mdx`.
- **Side by side.** `--compare PIPELINE` draws a second pipeline in the right half of the window from the same camera, with the chosen one in the left (`--pipeline deferred --compare triangles`). The `'` key turns it on and off in the window.
- **Thin geometry.** `--triangle-samples 1|2|4` (4): a rope, an oar or a chain narrower than an art pixel misses most pixel centres and comes out dotted, so the meshes are drawn a second time with several samples a pixel, and a pixel takes a sample only where it is clearly nearer than the surface at its centre. Lines are completed and the edges of walls stay as they were. 1 turns it off.
- **Closed floors.** The scenes were modelled to be covered in splats, which overlap: flagstones and planks are separate quads with nothing beneath, and rings of ground do not share corners. In the triangle pipeline floors are drawn with a backing face beneath them, and cracks one pixel wide are closed. `--open-cracks` leaves the cracks. The splat pipelines' pictures are unchanged.
- **Shows.** `--show triangles` (the market), `side-by-side` (the shrine, splats left, triangles right) and `thin-lines` (the trireme's rigging). 61 shows in all.

## Improvements

- **Cost, measured.** On an Apple M5 at 960 x 720, `--benchmark`'s moving frames sum to 1.4 ms as triangles against 6.9 to 8.3 for the deferred pipeline on the castle, 1.8 to 2.4 against 6.6 to 7.2 on the market, 2.0 against 13.5 to 14.0 on the tavern and 2.0 against 8.6 on the shrine. The scenes hold 56 to 555 splats for each triangle (the castle 3,278,740 and 18,854), so this is the cost of covering a low-poly mesh in splats, not a comparison of the two methods in general.
- **Steadiness, measured.** In a slow turn (`--flicker`) the castle is steadier as triangles, 0.043% of pixels against 0.057%, and the market less steady, 1.11% against 0.58%, since its small flags and thin posts are narrower as triangles. In a snapped pan (`--shimmer`) triangles are steadier on both: 0.01% against 0.08% on the castle, 17.2% against 24.7% on the market.
- **Readouts.** The window's readout and `--benchmark` give the number of triangles drawn when the triangle pipeline is on.

## Infrastructure / Documentation

- **Documentation.** A page for the triangle pipeline, with what it does not do: glass is blended unsorted with no refraction or coloured shadows, `--motion` has no effect, there are no levels of detail or culling, and a `.glb` with a texture has not been tried. The new options, keys and shows are on the pages that list them.
