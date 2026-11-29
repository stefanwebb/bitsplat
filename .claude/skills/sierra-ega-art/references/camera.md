# The camera: getting Sierra's projection out of bitsplat

## Contents

1. What Sierra's camera is, and what bitsplat's is
2. The three modes of sierra_camera.mjs
3. Choosing the numbers
4. Composing in picture space with `Sierra.Stage`
5. The arithmetic, for checking by hand

## 1. What Sierra's camera is, and what bitsplat's is

Sierra's backgrounds (style-guide.md section 5): perspective, the vanishing point on the centre column, vertical
edges exactly vertical (a level camera with a shifted lens), eye level in the upper third of the picture, a lens
of about 200 rows (65 degrees across), the eye 2–3 person-heights above the ground.

bitsplat's snapshot camera (`Camera.swift`, `main.swift`):

- an orbit camera: `--yaw` and `--pitch` place the eye on a sphere round `--target`, at a distance of
  `--zoom` times the distance that fits the scene's framing sphere (radius / tan(fovY/2) x 1.1);
- **a fixed vertical field of view of 0.7 radians (40 degrees)**, so at 190 rows the lens is 261 rows and there
  is no option to change it;
- **no lens shift**: the camera looks at its target, so raising the horizon means tilting down, which makes
  vertical edges lean towards a vanishing point below the picture;
- the demo preset is orthographic: `--perspective` must come after `--demo`.

SierraKit scenes set `model.framing = (SIMD3(0, 0, 0), Sierra.framingRadius)` (radius 10), so the framed
distance is a known 30.22 units and an eye position can be turned into `--target` and `--zoom`.

## 2. The three modes of sierra_camera.mjs

```sh
node .claude/skills/sierra-ega-art/scripts/sierra_camera.mjs --horizon 50 --hero 40 --feet 165
```

- **pitch**: tilt down until the horizon is on the asked-for row. Vertical edges at the sides of the picture lean
  by atan(133 x tan(pitch) / lens) degrees: 2 degrees for a horizon on row 77, 5 for row 50, 8 for row 23.
  Sierra drew them at 0, and a 2-degree lean already shows as a one-pixel step every 27 rows on a long wall.
- **shift**: keep the camera level and render a taller picture with the horizon at its centre row, then crop the
  rows wanted. Verticals stay exactly vertical, as in Sierra's art, but because the 40-degree field of view now
  spans the taller picture, the lens gets longer (384 rows for a horizon on row 50, against Sierra's 200):
  flatter perspective, slower convergence, more telephoto.
- **mixed** (the default): tilt until side verticals lean `--max-lean` degrees (2 unless given), shift for the
  rest. Horizon 77: plain pitch, lens 263. Horizon 50: 4.7 degrees of tilt, lens 315. Horizon 23: 5.5 degrees,
  lens 364. Horizon above the picture (−20): 6.5 degrees, lens 438.

What the tilt affects: shapes drawn in picture space land exactly where they were drawn whatever the camera does,
so a scene drawn mostly that way shows no lean at all. The lean shows in solids (boxes, lofts, blobs) and in the
corners where two planes meet (a back wall and a side wall), which are vertical in the scene.

Use mixed for most scenes. For architecture with long verticals across the picture (interiors, corridors,
streets, colonnades) use `--mode shift` for exactly vertical edges, or `--max-lean 0.5` for a slightly shorter
lens with a lean too small to step (one pixel in 115 rows at the picture's edge). Organic scenes (forests,
coasts) tolerate the default 2 degrees.

The script prints the SplatViewer options (`--perspective --yaw 0 --pitch P --zoom 1 --target X,Y,Z
--pixels-high H --pixel-aspect 0.8333333 --size 1600xH*6`), the crop for a shift or mixed render, and a
`Sierra.Stage(...)` line for the scene's code. `sierra_render.mjs` does all of this itself.

## 3. Choosing the numbers

- `--horizon`: from the scene type (style-guide.md section 7) or the game being echoed (section 8). Interiors
  at eye height: 60–100. Exteriors: 25–60. Looking down on a scene: 0–30, or negative (above the picture).
- `--hero`: 33–53 rows. Smaller makes rooms feel bigger (KQ4, SQ3: 33), bigger makes them intimate (Camelot: 53).
- `--feet`: the row where a person at that height stands, normally the front of the walkable floor, 150–175.
  The person is a reference for the scale of everything else; there need not be one in the picture. Rows are
  continuous: feet "on row 165" touch the ground at 165.0, so the scale figure's lowest pixel row comes out 163–164.
- `--at X,Z`: where that person stands, if not at the origin. The camera then sits in front of that spot looking
  down −z, so the vanishing point is on the centre column. Build the scene so that it faces +z.
- The eye height that results is person x (feet − horizon) / hero (plus a little for the tilt). For most of
  Sierra's scenes it is 2–3 person-heights (3.4–5.1 units for a 1.7-unit person), indoors as well as out: the
  eye looks into rooms from above head height, and rooms are drawn tall. The exception is a deliberately low
  camera like Camelot's (horizon 107, hero 53: 1.3 person-heights), which suits grand halls seen at eye level.
  Lower than that and the floor collapses into a thin band; higher and the scene turns into a map.
- **The same options everywhere**: the Stage line pasted into the scene is only right for the camera options it
  was printed for. Give sierra_render.mjs exactly the same `--horizon`, `--hero`, `--feet`, `--mode` and
  `--max-lean`; it warns when the scene's Stage does not match.

## 4. Composing in picture space with `Sierra.Stage`

Sierra's artists placed things on the screen, and a Stage lets a scene do the same: paste the line the script
printed, then draw by row and column onto the planes of the scene.

```swift
let stage = Sierra.Stage(eye: SIMD3(0, 4.792, 12.822), pitch: 0.08233, focalRows: 315.04, centreRow: 76)
let wallZ = stage.z(row: 76)                                  // the depth whose ground shows on row 76
mesh.addPicture(Sierra.scallop(from: -20, to: 340, base: 36, rise: -13, bump: 14, floor: 78, dice: &dice),
                on: .flat(z: wallZ), stage: stage, color: Ega.green.color)
mesh.addPicture(Sierra.blob(SIMD2(160, 150), radii: SIMD2(60, 5), dice: &dice), on: .level(y: 0), stage: stage,
                color: Sierra.mix(.green, .lightGreen), layer: 1)
mesh.addPictureLine(from: SIMD2(84.5, 40), to: SIMD2(84.5, 124), on: .flat(z: wallZ), stage: stage, color: Ega.black.color)
let foot = stage.ground(row: 130, column: 238)!               // where to stand a well whose foot is on row 130
```

- An outline on `.flat(z:)` covers exactly that part of the picture. Put a flat's foot on (or a row or two below)
  the row where its depth meets the ground, `stage.z(row:)`, or it floats or sinks.
- On `.level(y:)` a streak drawn 5 rows thick stays 5 rows thick at any depth, which is what Sierra's painted
  ground looks like; above the eye the same plane is a ceiling.
- On `.wall(x:)` an outline drawn where a door should appear on a side wall lands on the wall and recedes with it.
- `layer:` draws over lower layers on the same plane without moving in the picture: each step brings the shape
  nearer along its own ray, so it stays where it was drawn (lifting it off the plane by a fixed amount instead
  would shift it in the picture).
- `stage.picture(point)` gives the column and row of a point in the scene, to check where a solid prop landed;
  `unitsPerRow(z:)` and `unitsPerColumn(z:)` size things in pixels.
- In picture space rows grow downwards: `Sierra.scallop(... rise: -13 ...)` makes bumps that rise up the picture,
  with `floor` the bottom row of the shape.
- Depth order is still the scene's: a flat at a larger z is nearer and draws over one behind it. Anything
  farther away than the sky flat is hidden by it, so put the sky flat at the depth of a row just below the
  farthest thing to be seen (`stage.z(row: 60)`, say) and keep it the farthest layer.

The Stage depends on the camera. If the horizon, hero or feet change, run the script again and paste the new
line, or everything drawn in picture space will move.

## 5. The arithmetic, for checking by hand

With the picture `total` rows high (190, or more for shift), `crop` the first row kept, the lens
`f = total / (2 tan 0.35)` rows, the centre row `c = total/2 − crop` in the finished picture, and pitch θ:

- a point seen at angle β below the horizontal lands on row `c + f tan(β − θ)`; the horizon is on row
  `c − f tan θ`;
- a person P tall standing D away along the ground with the eye E above it: feet on `c + f tan(atan(E/D) − θ)`,
  head on `c + f tan(atan((E − P)/D) − θ)`. sierra_camera.mjs solves those two for E and D;
- across, an art pixel is 1/1.2 of a row, so the picture is `320 / 1.2 = 267` rows wide and the half-width seen
  at distance d is `133 d / f` units;
- the camera's eye is `target + (0, sin θ, cos θ) x zoom x 30.22` (yaw 0).
