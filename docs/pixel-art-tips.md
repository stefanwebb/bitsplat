# Tips for good-looking pixel art

The biggest lever is designing the scene for a small grid and a small palette, then letting the renderer's pixel-art options do less work, not more.

These tips come from reading the README and the show presets in `Sources/SplatViewer/Shows.swift`; the option values are starting points, not measured optima.

## In the renderer

- **Start from `--pixel-art`, then add `--ramps`.** Ramps reduce the model to a few base colours with stepped shades, so light produces flat bands instead of gradients, and lamps step shades up rather than tinting them.
- **Fit the palette to the scene.** `--palette model --palette-size 24` to `32` suits lamp-lit scenes better than the default `u7`; the `tavern-pixels` and `adventurer-pixels` shows both do this. Use fixed palettes (`sweetie16`, `pico8`) when you want a recognisable style.
- **Fix the resolution to the subject.** `--pixels-across 110` keeps a sprite-like pixel count however you zoom; small characters get muddy on a plain `--pixel-size 4`.
- **Clean up edges.** `--supersample --fill-holes --clean-pixels --part-lines` is the `clean-edges` recipe. Add `--outlines` for characters, but skip `--creases` on foliage, where it is busy.
- **Keep dither low or structured.** On small palettes try `--dither 0.25`, or `--dither-pattern blue --dither-space object` so the pattern sticks to surfaces instead of the surfaces sliding through it.
- **Make motion look hand-drawn.** Use `--step-fps 8` to `12` with `--surface-history` and `--snap`, and check with `--shimmer` and `--flicker` rather than by eye.
- **Stylise the atmosphere too.** `--sky-bands`, `--fog-bands` and `--bloom` all run before the palette, so they are quantised and dithered like everything else.

A starting point that combines these:

```sh
swift run -c release SplatViewer --demo adventurer --pixel-art --ramps \
  --pixels-across 110 --palette model --palette-size 24 \
  --supersample --fill-holes --clean-pixels --part-lines \
  --surface-history --step-fps 12
```

## Working with Claude (Fable 5.2)

- **Give it a visual loop.** Claude can run `--show NAME --snapshot out.png`, look at the PNG and iterate. Find a camera in the window, press `Cmd+C`, and paste the options so both of you are judging the same view.
- **Critique in pixel-art terms.** "The moss is noisy", "the silhouette is unreadable at 110 px across" or "too many mid-greens" each map onto a scene or option change.
- **Ask for scenes built for the look.** That means large flat faces, a few hues per material, exaggerated silhouettes and lamps as the main light. The props in `Sources/SplatViewer/Scenes/Kit.swift` and each scene's `SceneDefaults` make that cheap.
- **It cannot judge video directly.** For recordings, have it snapshot frames at several `--time` values, or use the `--shimmer` and `--flicker` measurements.

## Working with other AI models

- **Image models work best for references.** Generate a target mock-up, then match its palette size, value structure and outline style in the renderer. Running an image model over the output as a "pixelate" step breaks the grid and the palette.
- **Text-to-3D mesh models need conversion.** `GLB.swift` reads vertex colours only (no textures, skins or compressed buffers), so bake textures to vertex colours in Blender first. Low-poly, flat-coloured outputs convert best.
- **Splat generators and captures load directly** as `.ply` or `.spz`, but trained clouds are soft and translucent. Use `--top-k 3` rather than winner-takes-all, add `--min-splat-pixels`, and expect `--lit` to look wrong unless the splats are flat and surface-aligned.

## Possible addition

The README lists only built-in palettes. A `--palette file.hex` option, loading a palette taken from a reference image, would let a scene be matched to a mock-up's exact colours.
