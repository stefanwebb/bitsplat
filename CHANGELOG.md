# Changelog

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
