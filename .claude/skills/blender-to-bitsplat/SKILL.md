---
name: blender-to-bitsplat
description: Bring a Blender scene or model into bitsplat - bake its materials into textures (or vertex colours), export a .glb that SplatViewer opens as a mesh-bound model, check it, and give the SplatViewer command (camera included) that shows it. Use this whenever the user wants to view, render or pixel-art a Blender scene, .blend file or Blender model in SplatViewer or bitsplat, export Blender to .glb for this repo, or asks why a .glb from Blender comes out white, black, inside-out, blurry or too coarse - even if they don't say "glb".
---

# Blender to bitsplat

SplatViewer opens a `.glb` as a mesh-bound model (`BoundModel(glb:)` in `GLB.swift`), keeps the file's units, and culls faces from behind unless a material is double-sided. `GLBScene` reads triangles, `COLOR_0`, each material's `baseColorFactor`, base colour texture (with its `TEXCOORD`, wrapping, alpha mode and `KHR_texture_transform`) and `doubleSided`, and the tree of named nodes - no other texture maps, normals, skins or compressed buffers.

It covers the triangles with 2 million splats at the finest level. With `NAME.camera.json` beside the `.glb` (the export writes it), the spacing grows with distance from that camera, so the foreground gets centimetres and the backdrop metres; without it the spacing is even. That file is what makes a scene with a close camera and a far backdrop come out sharp, so keep it beside the `.glb` when moving the file.

A Blender scene rarely arrives in that shape: its colour is in procedural node trees, its sheets face either way, and long thin faces (tree trunks, walls, roads) waste splats. `scripts/export_glb.py` fixes all three on copies of the objects, leaving the scene as it was, and `scripts/check_glb.py` reads the result the way `GLBScene` does.

## 1. Export

The script works on every visible mesh, curve, text or metaball object, with modifiers applied. It joins them into one part (glTF node, which is also one bone) per collection, orients faces and splits long edges. Then it bakes each part's materials with Cycles, once per part, into one image on a UV atlas (or into vertex colours). Before joining, each vertex keeps the Object and Generated texture coordinates it had in its own object, and the bake reads those, so procedural patterns keep their scale in the scene. Each part gets one material with its baked image and back-face culling on, and the script writes `NAME.glb` plus `NAME.camera.json` (the scene camera, in the file's coordinates).

A scene of a thousand objects and a hundred thousand triangles exports in about ten seconds on the CPU (`--device gpu` exists, but Cycles compiles Metal kernels for minutes first). Texture coordinates used inside node groups are not rewired; the report warns if any material has them, since those patterns may bake at another scale.

**Blender is open and reachable over MCP** (tools named `...Blender__execute_blender_code`): send the whole text of `scripts/export_glb.py`, followed by

```python
result = export_bitsplat_glb("/absolute/path/NAME.glb")
```

as one `execute_blender_code` call. The call returns a report (parts, triangles, radius, the edge length used, the bake device, and a warning if node groups hold texture coordinates). The scene is not modified and is not marked unsaved.

**From the command line** (Blender's own binary; on macOS `/Applications/Blender.app/Contents/MacOS/Blender`):

```sh
blender scene.blend --background --python .claude/skills/blender-to-bitsplat/scripts/export_glb.py -- --out NAME.glb
```

Options (keyword arguments of the same names in Python):

| Option | Default | Use |
| --- | --- | --- |
| `--group-by collection\|object\|all` | `collection` | `object` keeps every object as its own named node, for parts to be moved later as bones; `all` makes one. |
| `--max-edge METRES` | radius / 30 | Edges longer than this are halved until they fit. Lower it if the check reports splats on thin triangles. |
| `--double-sided` | off | For open sheets seen from both sides (leaves, flags, interiors seen through a wall), or a mesh whose faces still point inwards after orienting (it shows hatching where they are culled; `--no-backface-culling` in SplatViewer confirms it). Turns culling off for the whole model, so use it only when needed. |
| `--bake texture\|vertex` | `texture` | `texture` bakes each part into one image, so patterns finer than the mesh (bark, mottling, ripples) come across. `vertex` bakes one colour per triangle corner: a smaller file and a quicker bake, for flat-coloured models. |
| `--texture-size PIXELS` | `2048` | Each part's image is this many pixels square, its faces sharing it in proportion to their area. 2048 is usually more than the splats can show; past that, `--mesh-splats` in SplatViewer is what brings out finer pattern. |
| `--samples N` | 4 (texture), 1 (vertex) | Cycles samples per texel or corner; more smooths a fine pattern instead of aliasing it. |
| `--device cpu\|gpu` | `cpu` | Where Cycles bakes. |

## 2. Check

```sh
python3 .claude/skills/blender-to-bitsplat/scripts/check_glb.py NAME.glb --preview preview.png --size 1312x816
```

It needs numpy and Pillow (`uv run --with numpy --with pillow python3 ...` if they are not installed) and runs anywhere, no Mac needed. It prints the splat spacing and count SplatViewer will choose, errors for anything `GLBScene` cannot read, warnings for problems it can, and - from `NAME.camera.json` - the SplatViewer options that look through the Blender camera. The preview draws the triangles in their colours (textures sampled at the corners, so it is blockier than SplatViewer) through that camera: look at it with Read before going on, and compare it with a render of the Blender scene if there is one.

What the warnings mean:

- **white**: the bake did not run or the materials have no colour; check that Cycles is available.
- **mostly black**: metallic and emission-only materials bake black, because the bake takes the diffuse colour. Set Metallic to 0, or give emissive surfaces a base colour.
- **splats on thin triangles**: re-export with a smaller `--max-edge`.
- **no camera file**: without `NAME.camera.json` the spacing is even across the whole scene, so a close foreground is coarse. Set a scene camera in Blender and export again.

## 3. View in SplatViewer

On the Mac, from the repository root:

```sh
swift run -c release SplatViewer NAME.glb
swift run -c release SplatViewer NAME.glb --snapshot out.png --size WxH CAMERA_OPTIONS
swift run -c release SplatViewer NAME.glb --pixel-art --perspective CAMERA_OPTIONS
```

`CAMERA_OPTIONS` is the `splatviewer camera` line the check printed (`--yaw --pitch --zoom --target --fov --perspective`), and `WxH` the `camera size` it printed. Put them after `--pixel-art`, which turns on the orthographic camera that `--perspective` turns off again. Look at the snapshot with Read before reporting. If the framing is a little off, adjust `--zoom`. Once a view is right in the window, `/` shows the options for it and `?` copies them.

SplatViewer prints the spacing it chose on loading. For finer pattern (bark grain, grass mottling), raise the splats: `--mesh-splats 8000000` quarters the spacing and still loads in a couple of seconds. `--spacing D` sets an even spacing in the file's units instead of the graded one.

`--demo` and `--show` scenes are not involved: the file is the whole scene. Lighting is SplatViewer's own (`--lit`, `--ambient`, `--sun` and the rest), not Blender's lamps. A scene of many separate surfaces sitting a few centimetres apart (a path or decal on the ground) can show the lower one through the upper one at coarse spacings. Raise the upper one a little in Blender, or cut it into the ground.

## What does not come across

- **Procedural colour** comes across as baked textures, at the resolution of each part's atlas (`--texture-size`). Shading, roughness, normal and bump maps do not come across; only the base colour does.
- **Per-part settings** in SplatViewer (`mesh.sheen` for water, `mesh.grain` for backdrops, `mesh.glow`, `mesh.opacity`) are not in the file. They need a scene written in Swift, as `Trireme.swift` does with its ship.
- **Animation, armatures and shape keys** are exported in their current pose only. Parts exported with `--group-by object` keep their names, so Swift code can move them as bones through `GLBScene.bones`.
- **Lights, cameras and the world** are not exported. The camera goes into `NAME.camera.json` for the check instead.
