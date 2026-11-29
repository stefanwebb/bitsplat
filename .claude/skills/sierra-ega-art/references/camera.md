# The camera: getting Sierra's projection out of bitsplat

## Contents

1. What Sierra's camera is, and what bitsplat's is
2. sierra_camera.mjs: lens and modes
3. Choosing the numbers
4. Composing in picture space with `Sierra.Stage`
5. The arithmetic, for checking by hand

## 1. What Sierra's camera is, and what bitsplat's is

Sierra's backgrounds (style-guide.md section 5) have these properties:

- perspective, with the vanishing point on the centre column;
- vertical edges exactly vertical, as from a level camera with a shifted lens;
- eye level in the upper third of the picture;
- a lens of about 200 rows (65 degrees across);
- the eye 2–3 person-heights above the ground.

bitsplat's snapshot camera (`Camera.swift`, `main.swift`) can match all of that:

- **An orbit camera.** `--yaw` and `--pitch` place the eye on a sphere round `--target`. The eye's distance is
  `--zoom` times the distance that fits the scene's framing sphere, radius / tan(fovY/2) x 1.1.
- **`--fov DEGREES`** sets the vertical field of view of the whole picture; the default is 40 degrees. At 190 rows
  the lens is `95 / tan(fov/2)` rows, so Sierra's 200 rows is `--fov 50.8154`.
- **`--lens-shift X,Y`** moves the picture across the lens, in picture heights, without turning the camera. The
  optical axis then crosses the picture on row `95 + 190 x Y`. A negative Y puts it, and with a level camera the
  horizon, above the middle row. Verticals stay vertical. The lens-shifted picture is exactly the corresponding
  crop of a taller one.
- The demo preset is orthographic, so `--perspective` must come after `--demo`.

SierraKit scenes set `model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)` (radius 10), so the framed
distance is known and an eye position can be turned into `--target` and `--zoom`.

## 2. sierra_camera.mjs: lens and modes

```sh
node .claude/skills/sierra-ega-art/scripts/sierra_camera.mjs --horizon 50 --hero 40 --feet 165
```

`--lens ROWS` (default 200, Sierra's) sets the focal length. A longer lens flattens the perspective: side walls
narrow, the floor recedes slowly, and a cut-away looks nearly parallel. A shorter one steepens it. The hero's size
does not depend on the lens; the eye moves to keep it.

`--mode` says how the horizon gets to its row:

- **shift** (default): a level camera with the lens shifted. Verticals stay exactly vertical, as in Sierra's art.
  Use it unless there is a reason not to.
- **pitch**: tilt down instead. Verticals at the picture's sides lean by atan(133 x tan(pitch) / lens) degrees.
  With a 200-row lens that is 3.4 degrees for a horizon on row 77, 8.5 for row 50 and 13.5 for row 23. Even 2 degrees
  shows as a one-pixel step every 27 rows down a long wall.
- **mixed**: tilt until side verticals lean `--max-lean` degrees (default 2), then shift for the rest. This was the
  compromise before bitsplat had a lens shift. It remains for matching older scenes.

The tilt affects only some things. Shapes drawn in picture space land exactly where they were drawn whatever the
camera does, so a scene drawn mostly that way shows no lean at all. The lean shows in solids (boxes, lofts, blobs)
and in corners where two planes meet, which are vertical in the scene.

The script prints:

- the SplatViewer camera options (`--perspective --yaw 0 --pitch P --fov F --lens-shift 0,S --zoom 1 --target X,Y,Z
  --pixels-high 190 --pixel-aspect 0.8333333 --size 1600x1140`);
- the **SceneDefaults line**: the look for `--match` plus the camera, for the scene's `SceneDefaults` entry so that
  `--demo NAME` renders the finished picture by itself;
- a `Sierra.Stage(...)` line and the `let match` line for the scene's code.

`sierra_render.mjs` runs it itself, and with `--json` it prints all of this as JSON.

The ega-* demos were made before `--fov` and `--lens-shift` existed, with longer lenses (about 310–360 rows) and the
mixed mode. Their SceneDefaults hold those cameras, converted exactly (field-notes.md section 11). To match one of
them, pass its `--lens` and `--mode mixed`.

## 3. Choosing the numbers

- **`--horizon`**: take it from the scene type (style-guide.md section 7) or the game being echoed (section 8).
  - Interiors at eye height: 60–100.
  - Exteriors: 25–60.
  - Looking down on a scene: 0–30, or negative (above the picture).
- **`--hero`**: 33–53 rows. A smaller hero makes rooms feel bigger (KQ4, SQ3: 33); a bigger one makes them
  intimate (Camelot: 53).
- **`--feet`**: the row where a person at that height stands, normally the front of the walkable floor, 150–175.
  - The person is a reference for the scale of everything else; there need not be one in the picture.
  - Rows are continuous: feet "on row 165" touch the ground at 165.0, so the scale figure's lowest pixel row comes
    out 163–164.
- **`--at X,Z`**: where that person stands, if not at the origin. The camera then sits in front of that spot looking
  down −z, so the vanishing point is on the centre column. Build the scene so that it faces +z, and keep the hero at
  the origin if you can (the preset snaps the origin to a whole pixel).
- **`--lens`**: 200 unless the scene needs otherwise.
  - Try 250–300 for a wide, flat street or a cut-away diorama.
  - Try 170–190 for a tight room whose side walls should carry detail.
- **Eye height** follows: person x (feet − horizon) / hero for a level camera; the script prints it in
  person-heights.
  - For most of Sierra's scenes it is 2–3 person-heights (3.4–5.1 units for a 1.7-unit person), indoors as well as
    out. The eye looks into rooms from above head height, and rooms are drawn tall.
  - The exception is a deliberately low camera like Camelot's (horizon 107, hero 53: 1.3 person-heights), which
    suits grand halls seen at eye level.
  - Lower than that and the floor collapses into a thin band; higher and the scene turns into a map.
- **Use the same options everywhere.** The Stage line pasted into the scene is only right for the camera options it
  was printed for. Give sierra_render.mjs exactly the same `--horizon`, `--hero`, `--feet`, `--lens`, `--mode` and
  `--max-lean`. It warns when the scene's Stage or SceneDefaults camera does not match.

## 4. Composing in picture space with `Sierra.Stage`

Sierra's artists placed things on the screen, and a Stage lets a scene do the same. Paste the line the script
printed, then draw by row and column onto the planes of the scene.

```swift
let stage = Sierra.Stage(eye: SIMD3(0, 4.888, 8.5), pitch: 0, focalRows: 200, centreRow: 50)
let wallZ = stage.z(row: 76)                                  // the depth whose ground shows on row 76
mesh.addPicture(Sierra.scallop(from: -20, to: 340, base: 36, rise: -13, bump: 14, floor: 78, dice: &dice),
                on: .flat(z: wallZ), stage: stage, color: Ega.green.color)
mesh.addPicture(Sierra.blob(SIMD2(160, 150), radii: SIMD2(60, 5), dice: &dice), on: .level(y: 0), stage: stage,
                color: mix(.green, .lightGreen), layer: 1)
mesh.addPictureLine(from: SIMD2(84.5, 40), to: SIMD2(84.5, 124), on: .flat(z: wallZ), stage: stage, color: Ega.black.color)
let foot = stage.ground(row: 130, column: 238)!               // where to stand a well whose foot is on row 130
```

- An outline on `.flat(z:)` covers exactly that part of the picture. Put a flat's foot on (or a row or two below)
  the row where its depth meets the ground, `stage.z(row:)`, or it floats or sinks.
- On `.level(y:)` a streak drawn 5 rows thick stays 5 rows thick at any depth, which is what Sierra's painted
  ground looks like. Above the eye the same plane is a ceiling.
- On `.wall(x:)` an outline drawn where a door should appear on a side wall lands on the wall and recedes with it.
- `layer:` draws over lower layers on the same plane without moving in the picture. Each step brings the shape
  nearer along its own ray, so it stays where it was drawn. Lifting it off the plane by a fixed amount would shift
  it in the picture.
- `stage.picture(point)` gives the column and row of a point in the scene, to check where a solid prop landed.
  `unitsPerRow(z:)` and `unitsPerColumn(z:)` size things in pixels.
- In picture space rows grow downwards. `Sierra.scallop(... rise: -13 ...)` makes bumps that rise up the picture,
  with `floor` the bottom row of the shape.
- Depth order is still the scene's: a flat at a larger z is nearer and draws over one behind it. Anything farther
  away than the sky flat is hidden by it. So put the sky flat at the depth of a row just below the farthest thing to
  be seen (`stage.z(row: 60)`, say) and keep it the farthest layer.

The Stage depends on the camera. If the horizon, hero, feet or lens change, run the script again and paste the new
Stage and SceneDefaults lines, or everything drawn in picture space will move.

## 5. The arithmetic, for checking by hand

The picture is 190 rows high. The variables are:

- f: the lens, in rows; `--fov` = 2 atan(95 / f);
- c: the row where the optical axis crosses the picture; `--lens-shift` Y = (c − 95) / 190;
- θ: the pitch.

The relations:

- A point seen at angle β below the horizontal lands on row `c + f tan(β − θ)`. The horizon is on row `c − f tan θ`,
  so a level camera (shift mode) has c = horizon.
- A person P tall stands D away along the ground, with the eye E above the ground.
  - Their feet are on row `c + f tan(atan(E/D) − θ)`.
  - Their head is on row `c + f tan(atan((E − P)/D) − θ)`.
  - sierra_camera.mjs solves those two for E and D. With θ = 0 they give E = P (feet − horizon) / hero.
- Across, an art pixel is 1/1.2 of a row, so the picture is `320 / 1.2 = 267` rows wide. The half-width seen at
  distance d is `133 d / f` units.
- The camera's eye is `target + (0, sin θ, cos θ) x zoom x 11 / tan(fov/2)` (yaw 0, framing radius 10). The script
  uses `--zoom 1`.
- A lens-shifted render equals a render H rows high cropped from row C when f = H / (2 tan 0.35) for the old fixed
  40-degree field and c = H/2 − C. The options are then
  `--fov 2 atan(tan(0.35) 190/H) --zoom 190/H --lens-shift 0,(H/2 − C − 95)/190`.
