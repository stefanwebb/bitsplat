# Changelog

## 0.2.0 — 2026-11-29

### New features

- **Deferred pipeline.** `--pipeline deferred` (the `` ` `` key now goes round tiles, texels, deferred) draws 3D as pixel art the way t3ssel8r's renders are drawn: full colour, a few flat steps of light, shadows that end on a pixel's edge, a darker line one pixel wide round every form and a lighter one along its outward edges. The splats keep their own colours, the rasteriser takes one surface per art pixel, and one pass then lights and outlines every pixel; sky, water, fog, bloom and the other effects on the drawn image follow as before. Choosing it sets up its look, as `--pixel-art` does: a pixel size of 4 if none was asked for, the orthographic camera, `--snap`, `--shadows`, no palette, and an ambient level of 0.35 unless one was given. Any scene or show can be drawn with it (`--show tavern --pipeline deferred`). See `docs/pipeline/deferred.mdx`.
- **Light in steps.** `--bands N` (3): sunlight is rounded up to the next of N even steps, so a form's terminator and a cast shadow's edge are one boundary. The sun's shadow map and the sky's clouds each answer yes or no for a pixel, so their shade has an edge. `--lamp-bands N` (4): each lamp's light falls off in steps, as rings on the floor round it, and `--lamp-shadows` are hard too. `--shade-color R,G,B` tints the light in shade and `--shade-form S` keeps faces in shadow apart. 0 for `--bands` or `--lamp-bands` shades smoothly.
- **Lines.** `--edge-shade S` (0.4) darkens outlines: a pixel whose neighbour shows nothing, or a surface that is both deeper and off the plane of the pixel's own surface, so a floor running away from the camera is not outlined row by row. `--edge-light S` (0.3) lightens the edge where two faces meet in an outward corner, and `--crease-shade S` (0.15) darkens an inside one, on one of the two pixels only, so every line is one pixel wide.
- **Smooth present.** `--smooth-pixels` enlarges the art grid with every art pixel flat inside and blended over one screen pixel at its border, so that the slide a snapped pan leaves over is smooth instead of changing the pixels' widths on screen. On in the deferred pipeline (`--no-smooth-pixels` turns it off), off in the tile pipeline, where existing pictures are unchanged. Lined up with the screen it gives the same picture as before.
- **Shows.** `--show deferred` (the market), `cloud-shadows` (clouds drifting over the castle), `lamp-rings` (the forge by lamplight) and `cel` (the same pass at the screen's own resolution: cel shading with ink lines). 58 shows in all.

### Improvements

- **Cost.** The deferred pipeline is cheaper than the pixel-art preset, since nothing is lit per splat, one surface is taken per pixel and no pixel is matched against a palette. On an Apple M5 at 960 x 720, `--benchmark`'s moving frames sum to 6.5 ms against 9.5 on the castle, 6.7 against 7.8 on the market and 13.4 against 14.8 on the tavern.
- **Steadiness.** In a slow turn the pixels that change and change straight back (`--flicker`) are 0.060% of the castle against the preset's 0.082%, and 0.56% of the market against 1.00%.

### Infrastructure / Documentation

- **Documentation.** A page for the deferred pipeline, with what it does not do (grass and leaves lit as the ground beneath them, a palette per material, steps for turning the camera and for moving objects), and the new pass, present and options on the pages that list them.
- **Research.** `reports/t3ssel8r pixel art rendering.md`, with its notes in `research_notes/`: what t3ssel8r has said of his method, how the public recreations build each part, and which parts are passes that suit any scene and which need geometry authored for them.

## 0.1.0 — 2026-11-29

### New features

The first release. bitsplat is a real-time Gaussian splat renderer for macOS, written in Swift directly against Metal, that draws 3D scenes and can finish them as pixel art. Its executable is `SplatViewer`.

- **Renderer.** A tile-based rasteriser made of Metal compute kernels: splats are projected, culled, depth-sorted and split into a list per screen tile, and each pixel blends its list front to back and stops when it is opaque. The lists are rebuilt only when the camera, the scene or an option changes.
- **Formats.** `.ply` (binary 3DGS layout), `.splat`, `.spz` versions 1 to 3, with spherical harmonics up to degree 3; and `.glb` meshes, which are covered in splats bound to their triangles (`--mesh-splats`, `--spacing`), with vertex colours, material colours and base colour textures.
- **Mesh-bound models and animation.** Splats bound to a skinned mesh follow its bones, and are rebuilt on the GPU each time it is posed. Models carry levels of detail chosen per cluster of triangles (`--lod-pixels`, `--splat-budget`). A scene is any number of instances of its models.
- **Pixel-art look.** `--pixel-art` and the options under it: a coarse art grid (`--pixel-size`, `--pixels-high`, `--pixel-aspect`), hard-edged splats, palettes (`--palette model`, `pico8`, `sweetie16`, `gameboy`, `hercules`, `cga`, `ega`, `ega64`, `u7`, `vga`), seven dither patterns fixed to the screen, the world or the object, colour ramps, outlines, creases and part lines, supersampled edges, and snapping, hysteresis and surface history to keep pixels steady in motion.
- **Texel pipeline.** `--pipeline texels` draws the scene into cube maps round fixed points and puts their texels on screen as quads standing in the world (Texel Splatting, Ebert 2026), for a perspective view whose pixels stay on their surfaces as the camera moves.
- **Lighting.** A sun with shadows (`--shadows`), point, spot and area lamps with shadow maps of their own (`--lamp`, `--spot`, `--area`, `--lamp-shadows`), bounce light, subsurface scattering, physically based highlights, and a day cycle (`--day-length`).
- **Effects.** A procedural sky with clouds, fog and sunbeams, water with refraction and caustics, glass, ambient occlusion, contact shadows, bloom and halation, colour grading with `.cube` look-up tables, depth of field, and on the finished pixels chromatic aberration, glitches, pixel sorting, letterbox bars, colour-vision repair and simulation, and ASCII output.
- **Scenes and shows.** 43 scenes generated in code (`--demo NAME`), many of them animated, and 54 shows (`--show NAME`, `--shows`), each a scene with the options and camera that bring out one group of features.
- **Viewer and output.** A window with an orbit camera and a key for most options (`H` lists them); `--snapshot FILE.png` for one frame without a window; `--record FILE.mp4` for a video, with ffmpeg; an orthographic camera, lens shift, and camera options that bring a view back (`--yaw`, `--pitch`, `--zoom`, `--target`).
- **For a host engine.** `Renderer.draw` encodes a frame into a command buffer and can fill depth and normal textures alongside the image.
- **Diagnostics.** `--verify-sort`, `--verify-gbuffer`, `--benchmark`, `--profile`, `--walk-stats`, `--sort-error`, `--shimmer`, `--flicker` and `--popping`.

### Infrastructure / Documentation

- **Documentation.** The render pipeline pass by pass, every option, and what was measured and ruled out, as a Mintlify site in `docs/` (`cd docs && mint dev`).
- **Requirements.** macOS 13 or later and Xcode with the Metal toolchain, which compiles the shaders at build time. `swift run -c release SplatViewer Samples/toadstool.ply` builds and opens the sample model.
- **Claude Code skills** in `.claude/skills/`: `blender-to-bitsplat`, `retro-pc-render` and `sierra-ega-art` for making pictures, and `patch`, `release` and `major-release` for cutting versions.
