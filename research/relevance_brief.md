# Relevance review: what counts, and how to record it

This is the brief every reader of the index works from. `relevant.jsonl` and `relevant.md` hold the judgments made under it.

## The task

`research/index.jsonl` lists about 9,000 papers on Gaussian splatting and nearby topics, each with its abstract. Most are about applications (SLAM, avatars from video, driving, medical imaging, text-to-3D) and have nothing to offer us. We want the minority that could help this project found and flagged, each with a note saying why.

You judge each paper in your batch from its title and abstract alone. Do not fetch papers or search the web.

## The project

Splat Viewer is a Gaussian splat renderer for macOS, written in Swift directly against Metal, running on Apple GPUs. Its three aims are to be highly performant, to support advanced rendering effects, and to be well suited to pixel-art style Gaussian splatting.

**How it draws.** Compute kernels only; nothing goes through the hardware rasteriser. When the camera moves it projects every splat to a screen-space ellipse, culls, radix-sorts by 16-bit view depth, and builds a list per screen tile by splitting the sorted list top-down (four rounds of 4 x 4), not by a second sort. Each pixel then blends its tile's splats front to back and stops when opaque. A splat is 32 bytes: position, rotation, three extents, colour.

**What it draws.** Mostly authored content, not scenes trained from photographs: procedurally generated models, and mesh-bound models whose splats are tied to triangles (face index, barycentric weights, footprint in the triangle's frame) so they animate with the mesh. Splats are usually flat, opaque, surface-aligned discs with normals. Scenes are built from instances. It also loads trained `.ply`, `.splat` and `.spz` files, with spherical harmonics.

**What it already has.** Knowing this stops you flagging a paper as new when it is not, and lets a note say "overlaps the existing ...".
- Rasteriser: Mip-Splatting's 2D filter with opacity compensation; StopThePop's exact tile test and opacity-aware cut-off; linear and quadratic kernels that reach zero at the cut-off; a per-pixel reorder window of four splats against popping; radial sort; stable ordering for coplanar layers; exact per-ray evaluation of the 3D Gaussian; an orthographic camera.
- Scale: level-of-detail lattices per mesh-bound model and per cluster, a per-frame splat budget, instance, back-face and (optional) occlusion culling.
- Lighting: a sun and point, spot and area lamps; a shadow map from the sun; subsurface scattering; bounce light from a grid of spherical-harmonic probes; GGX specular with clearcoat and anisotropy; rim light.
- Effects: procedural sky and clouds, height fog, sunbeams, a water plane, glass (faint splats gathered separately), bloom, colour grading, screen-space ambient occlusion, contact shadows.
- Pixel art: a coarse art grid enlarged without smoothing; hard-edged splats; winner-takes-all and top-k blending; square and other splat shapes; a small texture tile per splat; colour ramps; palette matching in OKLab with fixed retro palettes (CGA, EGA, VGA) or one fitted to the model; ordered dithering, blue noise and error diffusion, with the pattern fixed to the screen, world or object; camera and splat snapping to the grid; one-pixel outlines from depth and normals; palette hysteresis and reprojected surface history against flicker; pinhole filling; stray-pixel clean-up; supersampling; palette cycling.

**What still hurts.** Shimmer and flicker of art pixels under slow camera motion; popping where splats overlap; long tile lists in dense tiles; the cost of the sort and of list building; keeping pixel art stable under a perspective camera.

## What is relevant

A paper is relevant when it offers something this renderer could adopt, test, or learn from. The topics, which are also the tags you use:

- `rasteriser`: the speed of the drawing pipeline itself. Projection, culling, sorting, tiling or binning, blending, early exit, compute or GPU design, and measurements on Apple, mobile or web GPUs.
- `ordering`: popping, per-pixel sorting, order-independent or stochastic transparency, sort-free blending.
- `antialiasing`: aliasing, filtering, behaviour across zoom levels, temporal stability, shimmer, flicker, supersampling.
- `primitives`: kernel shapes and alternative primitives. Surfels and 2D Gaussians, triangles, convex shapes, textured splats, hard-edged or opaque splats.
- `lod`: level of detail, hierarchies, merging and simplification, budgets, visibility, streaming of large scenes.
- `compression`: compact splat records, quantised attributes and file formats, where they bear on memory or decoding at render time or on what the loaders read.
- `lighting`: normals, shadows, relighting, physically based materials, global illumination, reflections, ray tracing of splats, transparency and refraction, fog and other volumetric effects, water, depth of field, motion blur, HDR.
- `mesh-authoring`: turning meshes into splats, building splats without training, mesh-bound splats, drawing meshes and splats together, instancing, procedural and tiled content.
- `animation`: deforming, skinning or rigging splats, physics, moving splats at render time.
- `stylisation`: non-photorealistic rendering, pixel art, palettes, colour quantisation, dithering, outlines, toon shading, and keeping a style consistent across views and frames. Papers on pixel art or stylised rendering count even when they do not involve splats.
- `camera`: projection models. Orthographic, exact or perspective-correct projection, wide-angle.
- `engine`: game-engine and VR integration, compositing, editing tools.
- `survey`: surveys and benchmarks that cover the rendering side.

**Not relevant** unless the abstract describes a render-time technique that would transfer: better reconstruction from photographs (densification, sparse views, pose-free, deblurring), SLAM and localisation, avatars reconstructed from video, generation from text or images, segmentation and language features, medical, driving, robotics and remote-sensing applications, watermarking and security. Faster or lighter *training* is not relevant by itself; it is when the saving is in the forward rasteriser, which rendering shares.

## The four grades

- `high`: a technique we could implement or measure against directly, or a result that bears directly on a design decision here. Aimed at the rendering side, and specific. Expect only a few in every hundred papers.
- `medium`: a related idea that would need adapting, or a neighbouring area worth reading when we work on that feature. A training-centred paper whose render-time piece might carry over belongs here.
- `low`: tangential, but worth knowing it exists. An application paper with one rendering detail of interest; a general survey.
- `none`: nothing for this project. Most papers.

Do not grade to a quota. If a batch has no `high` papers, it has none. When torn between two grades, pick the lower one and let the note say what might raise it.

## The note

For every paper graded `low` or better, write a note of one or two sentences, at most 45 words, that says:
1. what the paper does that matters to us, as the concrete mechanism the abstract describes, and
2. where it would apply in this renderer, or what it would tell us. If the renderer already has something like it, say so ("overlaps the existing exact tile test").

Rules for notes:
- Report only what the abstract says. No figures unless the abstract gives them. Do not guess at details the abstract leaves out; "the abstract does not say how" is a fine thing to write.
- Be specific. "Could improve rendering performance" is useless; "culls splats per sub-tile inside the blend loop, which would shorten the walk in dense tiles" is the standard.
- British spelling (colour, rasteriser), as the project's docs use.
- Plain prose, no double-quote characters (they break the JSON), no line breaks.
- If a paper has no recorded abstract, judge from the title, grade no higher than `medium`, and begin the note with "Title only:".

## Output

One JSON object per line, one line per paper, in the order of the batch:

```
{"key": "kerbl2023", "relevance": "high", "topics": ["rasteriser", "primitives"], "note": "..."}
{"key": "wang2026ab", "relevance": "none"}
```

`topics` lists one to three tags from the list above, most important first. Papers graded `none` get only `key` and `relevance`.
