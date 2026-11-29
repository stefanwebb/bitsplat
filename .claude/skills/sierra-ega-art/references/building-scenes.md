# Building a Sierra-style scene in bitsplat

## Contents

1. Files and registration
2. Drawing in picture space (SierraKit)
3. Recipes: exteriors, interiors, water, sky
4. Solids and bitsplat's own building blocks
5. Layers, seams and the splat budget
6. Pitfalls

## 1. Files and registration

A scene is Swift code that fills a `SkinnedMesh` and returns a `DemoModel`; bitsplat covers the mesh with splats.

1. The kit is part of bitsplat: `Sources/SplatViewer/Scenes/SierraKit.swift`. Change it there if a scene needs
   something new, and keep the ega-* demos building.
2. Start from `assets/SceneTemplate.swift` (an exterior) or `assets/InteriorTemplate.swift` (a one-point room),
   copied to `Sources/SplatViewer/Scenes/Sierra<Name>.swift`. Rename the function (`sierraTemplate` to
   `sierra<Name>`), the demo name string and the `SceneDefaults` entry. **Pick a name not already in
   `DemoModel.names`.** bitsplat already has `throne`, `study`, `crypt`, `market`, `harbour`, the six `ega-*` scenes
   and others. The finished scenes beside the kit are the worked examples:
   - `SierraGlade.swift`: a forest exterior;
   - `SierraCove.swift`: a coast at sunset;
   - `SierraGraveyard.swift`: a painterly night;
   - `SierraStudy.swift`: a one-point room;
   - `SierraThrone.swift`: a painterly hall;
   - `SierraCorridor.swift`: a corridor drawn on walls and ceiling.
3. Register it in `Sources/SplatViewer/Demos.swift`, in three places:
   - `static let sceneDefaults`: add `"name": SceneDefaults.name,`
   - `static let names`: add `"name"` to the list
   - `static func named`: add `case "name": return LowPoly.sierraName()`
4. `SceneDefaults` holds the **whole picture**: the SceneDefaults line sierra_camera.mjs and sierra_render.mjs
   print, which is the look plus the camera. `--demo NAME --snapshot out.png` then renders the finished picture,
   as the ega-* demos do. Paste it again whenever the camera changes. Never put `--supersample` in it; the look's
   `--no-supersample` overrides it in the render script, but not for someone running `--demo NAME` alone.
5. `swift build -c release` (sierra_render.mjs builds first unless given `--no-build`). Compiler errors name the
   file and line; SourceKit warnings in an editor that `LowPoly` or `SceneDefaults` cannot be found are noise.

## 2. Drawing in picture space (SierraKit)

`Sources/SplatViewer/Scenes/SierraKit.swift`; read its comments for details. The idea: Sierra's artists drew on the screen, so you
draw on the screen too, in picture coordinates, and the kit lays each shape onto a plane of the scene where the
camera sees it. Perspective, occlusion and the camera's depth come from the scene; placement comes from you.

- **`Sierra.Stage`**: the camera, as sierra_camera.mjs printed it. Paste the line and keep it in step with the
  camera options you render with.
- **`Sierra.Plane`**: where a shape lies:
  - `.flat(z:)` upright and facing the camera: backdrops, silhouettes, a back wall, signs;
  - `.level(y:)` level: the ground or a floor below the eye, water, a ceiling above it;
  - `.wall(x:)` upright and running away from the camera: side walls of rooms, corridors and streets.
- **`mesh.addPicture(outline, on: plane, stage:, color:, layer:)`**: the main tool. `outline` is a polygon of
  (column, row) points (columns 0–320, rows 0–190, pixel centres at .5), convex or not, any size: it is clipped
  to the picture, triangulated, and covered by splats sized from each piece's size on the picture, so the cost
  follows the area of the picture covered, at any depth and angle. `layer` steps draw over lower layers on the
  same plane without moving in the picture (each step brings the shape nearer along its own ray: 0.3% of its
  distance on a `.flat`, 1% on `.level` and `.wall`, which are seen at grazing angles).
- **Exact pixels**: rendered with the skill's look (`--filter 0.05`), a shape covers exactly the pixels whose
  centres lie inside its outline. A rectangle from column 20 to 30 covers pixels 20–29; `addPixelRect(columns:
  20, 29, rows: 10, 19, ...)` says the same in whole pixels, and `addPixels([SIMD2(50, 15)], ...)` fills single
  pixels (stars, flowers, eyes, rivets). Neighbouring shapes that only touch can leave a seam a far layer shows
  through: overlap them by a pixel.
- **`mesh.addPictureLine(from:to:on:stage:color:width:layer:)`** and **`addPictureLines(points, closed:, ...)`**:
  one-pixel lines (the default width 0.35, diagonals and curves included) or wider. A line along a row or a column
  should run through pixel centres (row 124.5, column 84.5); one on a pixel boundary (row 124.0) comes out two
  pixels wide.
- **Picture positions to scene positions**: `stage.z(row:)` (the depth whose ground shows on a row),
  `stage.ground(row:column:)` (where a point of the picture is on the ground, as (x, z)),
  `stage.point(_:on:)` (on any plane, in 3D), `stage.picture(point)` (back from the scene to the picture),
  `stage.unitsPerRow(z:)` and `unitsPerColumn(z:)`.
- **Outlines**: `Sierra.scallop(from:to:base:rise:bump:floor:dice:)` for crowns of trees, bushes and hill lines
  (in picture space a negative `rise` goes up the picture and `floor` is the bottom row);
  `Sierra.blob(_:radii:wobble:points:dice:)` for lumpy shapes (bushes, rocks, clouds, streaks, shadows);
  `Sierra.ragged(from:to:wander:steps:dice:)` for wandering edges.
- **Colours**: `Ega.green.color` for solid colours; `Sierra.mix(a, b, match:)` (or `Sierra.pair`) for exact
  checkerboards. Keep the scene's `match` in step with `--match`; the templates define `let match: Sierra.Match =
  .pairs` and a local `mix` for this. With `.pairs` every pair is exact, black with a colour included.
- **Constants**: give every scene `BoundModel(mesh: mesh, spacing: Sierra.spacing)` and
  `model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)`; the camera script relies on them.
- **Scale check**: `mesh.addScaleFigure(at:tall:color:)` puts a 1.7-unit stand-in at a spot on the ground;
  measure it with `sierra_check.mjs --measure COLOUR` (light magenta unless you choose another; choose a colour the
  picture does not use). Remove it before the final picture.
- The older world-space helpers (`addFlat(outline, z:)`, `addPatch(outline, y:)`, `addStageFloor`,
  `addRoomShell`, `addTiles`, and `stage.flat(z:picture:)`, `stage.ground(picture:)`) still work; prefer
  `addPicture`, which sizes splats for the screen and layers without drift.

## 3. Recipes

**Exterior** (SceneTemplate.swift): choose the ground row of each layer, take its depth with `stage.z(row:)`,
draw each layer's outline in picture space on `.flat(z:)` with its foot a row or two below its ground row, draw
the ground on `.level(y: 0)` as one base colour to the farthest layer, then streaks and paths a layer up.
Foreground silhouettes go on `.flat(z: stage.z(row: 205))`, a depth just in front of the picture's bottom edge.
**Ground nearer than a flat's foot row is in front of the flat**: a far meadow seen behind a tree line must stop at
the row the tree line stands on, or it shows through between the bushes in front of it.

**One-point interior** (InteriorTemplate.swift): plan the back wall's foot row and its left and right columns
and its top row; everything follows from those four numbers.

```swift
let backZ = stage.z(row: 124)
let leftX = stage.point(P(84, 124), on: .level(y: 0))!.x, rightX = stage.point(P(236, 124), on: .level(y: 0))!.x
let height = stage.point(P(160, 38), on: .flat(z: backZ))!.y
```

- Draw each surface well past its edges (the floor across the whole picture, the side walls from far off-screen
  to the back corners): where two planes meet, the depth test cuts them, so corners come out exact.
- A line along the floor (fixed x) crosses row r at column `stage.picture(SIMD3(x, 0, stage.z(row: r))).x`; plank
  joints and the feet of the side walls run to the vanishing point.
- Doors, windows and panels on a side wall are outlines on `.wall(x:)`: draw them in picture space where they
  should appear; they recede with the wall.
- **The ceiling is only seen if it is higher than the eye.** With Sierra's eye height (the camera script's,
  usually 3.5–5 units) rooms must be tall: make the ceiling 1.4–2 times the eye height, and remember that beams
  hanging below it hide what is behind them.
- Set `demo.sky = Ega.black.color`, and frame the room with black or dark-dithered flats close to the camera if
  it should float as a vignette.
- The default camera (`--mode shift`) keeps verticals exactly vertical; leave it so for architecture.
- **Side walls are wedges**: with Sierra's eye height they are seen at a steep angle, so anything on them shrinks
  towards the back and a dither on it breaks into dots. With the old long lenses (300+ rows) they were slivers; with
  the default 200-row lens they get a fair share of the picture, and a shorter `--lens` gives them more. Put the
  room's main features on the back wall, and keep side-wall features large and simple (a door, a banner, a tall
  window). A back wall drawn narrower (its left and right columns nearer the centre) also gives the side walls more
  of the picture.

**Open water meeting the sky**: draw the water on `.level(y: 0)` from the shore out to a row just below the
horizon (say horizon + 1), and the sky as a flat far beyond it: `stage.z(row: horizon + 0.5)` is a depth whose
ground meets the sky a pixel below the horizon. The sea line is then a level row, as in Sierra's pictures.
Reflections of a low sun or a moon are horizontal streaks on the water a layer up, shorter and closer
together towards the horizon.

**Mist in a hollow** (or low cloud, or smoke): horizontal bands with ragged edges in light grey/white,
blue/light blue or light grey/dark grey pairs, on a `.flat` at the depth of the nearest row the mist should
cover (`stage.z(row:)` of its bottom edge), so the ground in front of it stays in front and everything behind is
veiled. Thin, parallel bands look constructed: vary their lengths and gaps, and let shapes (gravestones, trees,
a fence) cross in front of them. A bank on the ground (`.level`, a layer up) is also cheap now; mist reads best
where it meets dark shapes.

**Sky**: a flat at the farthest depth; bands of colour (dusk: yellow/white near the sun, light red, red/magenta,
magenta, blue/magenta, blue at the top) drawn as horizontal picture-space shapes with ragged edges; clouds as
lumpy blobs a layer up with a flat underside in a darker mix; stars as single pixels (`addPicture` of a 1x1 square
at a pixel's centre).

## 4. Solids and bitsplat's own building blocks

Draw flat things in picture space; build things with volume, where the camera should see their sides and their
perspective, as solids in exact colours.

- **`mesh.addSolidBox(center:half:front:top:left:right:back:bottom:)`**: a box with an exact colour per face, for
  painted light and shade (light top, mid front, dark side). Use it instead of bitsplat's `addBox`, which varies
  each face's shade by 5% and has no option not to.
- `mesh.addFace(corners, color:, awayFrom:)`: one flat convex face in an exact colour.
- `mesh.addLoft(rings, color:, caps:, variation: 0, dice:)` with `ring(center, u, v, sides:)`: columns, trunks,
  wells, barrels. Always pass `variation: 0`.
- `mesh.addBlob(center:radii:color:detail:jitter:variation: 0, dice:)`: rocks and lumps.
- Kit props (`addPlanks`, `addFlagstones`, `addBricks`, `addBarrel`, `addCrate`, `addColumn`, `addConifer`,
  `addBroadleaf`, `addRock`, `addBanner`, `addTorch`, `addLantern`) are made for lit, full-colour scenes: their
  colours are not EGA colours and most vary their faces' shades, which turns into random dithers. Avoid them or
  pass EGA colours and accept speckle.
- Sixteen helpers (`addPlain`, `addHill`, `addPeak`, `addCloud`, `addRoundTree`, `addDarkFir`) keep exact colours.
- `Dice(seed)` gives repeatable randoms from −1 to 1 (`dice.roll()`); use one per scene.

## 5. Layers, seams and the splat budget

- The camera looks down −z from in front of the scene: larger z is nearer. Flats face +z.
- **Layers go up in drawing order on each plane**: the surface 0, marks on it (joints, streaks) 1, things lying
  over the marks (a rug, a path, a shadow) 2 and up. Two shapes on the same layer overlapping each other fight
  (speckle). Use as few layers as the drawing needs, above all on level planes near solid props: each step there is
  1% of the distance nearer, and five steps can put a rug in front of a table leg standing on it, or a far
  window in front of a desk just before the wall (`Sierra.layerStep` and `Sierra.flatLayerStep` change the steps).
- **Overlap at joins**: put a flat's foot a row or two below its ground row and run the ground under the
  farthest flat, so no seam shows the sky or a far layer through.
- **Repeated things fuse with distance**: ribs, posts, fence pickets and plank joints closer together than about
  3 pixels merge into a solid band. Thin them out or stop them where that happens (`stage.unitsPerColumn(z:)`
  tells you where), as a Sierra artist would by hand.
- **Thin shapes cannot carry a dither**: a checkerboard needs about 3 pixels in both directions to read as a
  colour; draw anything thinner in a solid colour.
- **Budget**: bitsplat refuses a scene whose finest level of detail has more than 8,388,608 splats ("The scene has
  N splats; the most supported is 8,388,608"). The number printed after a render counts all levels of detail
  together, about 4/3 of the finest, so a printed 10 million can render and a refused scene reports its finest
  level. Picture-space drawing costs about 3 splats per art pixel covered per layer, at any depth; the examples
  come to 4–8 million printed. If you hit the limit: draw shapes no larger than needed (huge off-screen outlines are clipped,
  but every overlapping layer counts), and coarsen solids far off with `mesh.grain` (2 beyond z −4, 4 beyond −14,
  8 beyond −34, or `Sierra.depthGrain(z)`).

## 6. Pitfalls

- **Look options before `--demo` are reset.** `--demo` applies the pixel-art preset and the scene's defaults
  before reading what follows, so every look and camera option must come after it (`sierra_render.mjs` does
  this).
- **What the preset sets**: pixel size 4, hard-edged splats, winner-takes-all with a depth test, top-k 3 (the look
  turns it off), the `u7` palette (replaced), an orthographic camera (replaced by `--perspective`), lighting with
  ambient 0.85 (replaced by `--no-lit`), and snapping and hysteresis. Snapping shifts the picture by up to half an
  art pixel so the scene's centre lands on a whole pixel; with the hero at the origin and whole rows the shift is
  zero. `--no-snap` turns it off, but do not count on sub-pixel placement either way.
- **No `--supersample`** (anywhere): it averages pixels that two shapes share, and the palette turns averages into
  a third colour along every edge. Sierra's edges were never anti-aliased. The look passes `--no-supersample`.
- **`--filter 0.05` and `--no-lod`** (the render script adds both): bitsplat's default low-pass filter widens
  every splat by about a pixel, so shapes grow a pixel on each side, a single pixel becomes a 3x3 blob and a
  one-pixel line three pixels; level of detail swaps in coarser splats far off, which turns single pixels into
  crosses. With both, shapes are pixel-exact. The older world-space helpers cover far things coarsely and open
  small gaps under `--filter 0.05`; draw with `addPicture` instead.
- **No lighting, no hand-picked in-between colours, no varied shades** (palette.md section 1).
- **The scale figure's colour must not occur elsewhere** in the picture, or `--measure` finds the wrong region;
  and layered ground (streaks and patches a layer or more up) can hide its lowest rows, so measure it before
  painting the ground near its feet, or read its height down to the planned feet row.
- **Keep the hero's spot at the origin** (`--at 0,0`, the default): the preset snaps the scene's centre, the
  origin, to a whole pixel, and with the hero there and integer rows that shift is zero; move the scene rather than
  the camera, or shapes may shift by part of a pixel.
- **`--verify-sort` fails on SierraKit scenes** ("a footprint's bounding box is wrong"), the ega-* demos included,
  while the pictures are right. Do not use it as a test for these scenes (field-notes.md section 12).
- **Some renders vary slightly from run to run.** When checking that a change left a picture alone, compare against
  two renders made before the change, not one.
- **Finding what costs splats**: the printed count grows with picture area times layers; to find an expensive
  piece, comment it out and compare the counts.
- **Repetition in architecture is the style** (corridors, colonnades, windows): keep the rhythm regular and vary
  the details; "every repeated thing different" is for organic things.
- **Things are bigger than you think near the camera**: place by picture position, and check with
  `stage.picture(point)` or the scale figure.
