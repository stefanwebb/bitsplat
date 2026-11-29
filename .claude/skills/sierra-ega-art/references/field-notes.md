# Field notes: making Sierra SCI0 pictures with bitsplat

The long version: how the style was measured and what bitsplat had to learn before it could reproduce it. The
other references are the rules (style-guide.md), the colours (palette.md), the camera (camera.md) and the
building blocks (building-scenes.md). This file says where those rules came from and which experiments settled
them. When a picture looks wrong in a way the checklist does not explain, look here. Section 9 is a table of
faults and their fixes.

## Contents

1. How the style was measured
2. What a Sierra background is made of
3. How Sierra's artists worked, and why it shows
4. Composition, read off the corpus
5. Colour and dither, in practice
6. The camera: from tilt, to crop, to a shifted lens
7. Getting crisp pixels out of a splat renderer
8. Drawing in picture space: what had to be invented
9. Faults and fixes
10. Lessons from the test scenes
11. Turning a scene into a demo
12. Known issues and open questions
13. Numbers to keep at hand

## 1. How the style was measured

**The corpus.** Twelve folders of Sierra SCI0 games were read with SCI Companion's command line
(`node cli/sci.js -g GAME extract pic --screen visual`), which redraws each pic from its drawing commands into a
lossless 320x190 indexed PNG. Two folders were the same game twice (`hq` is `qfg1`, `kq1_1990` is `kq1new`),
which leaves ten games: King's Quest I (SCI remake) and IV, Space Quest III, Leisure Suit Larry 2 and 3, Police
Quest 2, Hero's Quest and Quest for Glory II, Codename: Iceman and Conquests of Camelot. That is 1,119 pics.
Pictures that are mostly white were dropped, because they are overlays drawn over another picture (KQ4's night
versions). Nearly empty ones were dropped too. That leaves 918 backgrounds for `sierra_reference.json`. The
dither-pair shares in palette.md come from 837 of them.

**Three kinds of evidence:**

- *Statistics from every pixel and every drawing command*: colour shares, dithered area and its pairs, detail
  (colour-region edges) by row and column, one-pixel lines, sky rows, and the commands themselves (lines, fills,
  brush stamps). `sierra_check.mjs` measures a render the same way, so its numbers can be compared directly.
- *Looking*: every pic on contact sheets, game by game, at the 4:3 shape of the screen. The scene types in
  style-guide.md section 7 and the drawing habits (lumpy outlines, streaked ground, dark frames) come from this.
- *Geometry*: vanishing points from the long straight lines of 102 architectural pics, ellipse fits to round things
  lying on floors (rugs, pools, wells, tubs), square floor tiles, the hero sprites' heights, and the engine's
  movement constants.

**Limits.** The lens (about 200 rows) comes from KQ4's floor tiles alone, so absolute angles are good to about
5–8 degrees. Comparisons between games and scene types are more reliable than any one absolute number. The
statistics include close-ups, maps and title screens, which widen the ranges. Two early figures were corrected
after review. The centre of detail had a sorting bug: 80% of pictures centre between columns 143 and 174, not
154–162. QFG1 "circles" used for calibration turned out to be flagstones, and were dropped.

**Units.** A focal length in *columns* is 1.2 times the same lens in *rows*, because art pixels are 1.2 times as
tall as wide. The 240 "pixels" quoted in the original analysis are columns. bitsplat and these notes count rows,
which gives 200.

## 2. What a Sierra background is made of

At a glance:

- **320 x 190 art pixels** (the 320x200 EGA screen less a 10-line menu bar), each 1.2 times as tall as wide.
- **16 fixed colours**, about 10 in a picture. Black alone is 27% of the median picture and 35% of all pixels.
  Neutrals (black, greys, white) are 56%.
- **Dithers are 50% checkerboards of two exact colours**, nothing else: no ordered gradients, no noise, no error
  diffusion. They cover 5–72% of a picture, 33% for the median one.
- **A perspective stage seen square on**, with the vanishing point on column 160, verticals exactly vertical and
  eye level in the upper third. The eye is 2–3 person-heights above the ground.
- **A hero of 33 to 53 rows** who never changes size in a room, so the walkable floor is shallow and plain.
- **Hand-traced shapes**: about 1,200 short line segments and 100 flood fills per picture.

A Sierra-style picture gets all six right at once. A render that gets the colours right with the wrong camera
reads as "a 3D scene with a retro filter". One with the right camera and lit, shaded colours reads as "modern
pixel art". The checker exists to catch the second kind of miss, which is easy to stop seeing.

## 3. How Sierra's artists worked, and why it shows

SCI0 pictures are not bitmaps. They are short programs of vector commands that the interpreter replays: set a
colour (or a pair), draw a polyline, flood-fill from a point, stamp a brush pattern. A median picture has about
1,800 commands. Much of the look follows from that:

- **Areas are bounded by lines, then filled.** A fill spreads over the blank (white) canvas and stops at anything
  already drawn, so every flat area has a crisp edge, and a line one pixel wide survives as an outline or a crack. That is where the 2.5% of one-pixel
  lines comes from, a third of them darker than both sides.
- **A dither is a fill with a pair.** Each pic carried a table of 40 colour pairs; filling with one paints its
  checkerboard. So dithers are flat areas with hard edges, used as colours: a meadow, a beach, a wall of
  stone. They are not used to blend one area into the next.
- **Brush stamps** (scattered dot patterns) texture foliage, mainly in Camelot, KQ4 and Larry 2. In bitsplat, single
  pixels with `addPixels` stand in for them.
- **Outlines wander.** Tree crowns are rows of uneven bumps, rocks and bushes are lumps, clouds are lumpy with flat
  undersides. Only architecture is ruled.
- **Priority and control screens** are drawn alongside the visual screen. Priority runs in 14 equal bands of about
  10.6 rows from row 42 down, and an object's band is set by the row its base sits on. This is why things in a
  Sierra picture stand on the ground at a definite row, and why the floor is drawn as a receding plane of rows.
  bitsplat's depth test gives the same result for free, provided every flat's foot is on the right row (section 8).
- **The engine is orthographic.** Sprites are near side views that never scale, and every game's Actor moves 3
  pixels across for 2 down (a view from about 53 degrees). The backgrounds are perspective from 15–30 degrees
  above. Players never notice the mismatch because the floor is shallow and plain. A background made for the
  style should keep that floor plain too.

## 4. Composition, read off the corpus

- **Centred and framed.** Detail centres between columns 143 and 174 in 80% of pictures. Dark silhouettes at the
  left and right edges, a canopy or a ceiling across the top, or black all round a cut-away room close the
  picture on its middle. Camelot adds an ornamental frame.
- **Detail lives in rows 50–110.** Edges per row are 1.15 times the average there, 0.7 times at the bottom and
  0.86 at the top. The floor where the hero walks stays quiet so a 33-row sprite reads against it.
- **Sky is small.** When there is sky it is the top 12% of the median picture. Over open sea it can reach half.
  Often there is none, and something closes the top.
- **Value runs dark–light–dim from front to back**: near silhouettes in black, the lit middle where the player
  walks (yellow/white sand, light green), and distance in blue or blue/black against a light sky.
- **Depth comes from layering, not detail.** Overlapping flat shapes (tree line over hill line over sky), colour
  that cools with distance, and ground streaks drawn closer together towards the horizon.
- **Light is painted, not cast.** Where a colour meets its bright sibling, the bright one is on the left only 50%
  of the time and above only 52%. Shade goes where forms turn away and under things, so the scene is not lit.
  Shadows are flat patches in a dark pair, reaching a little towards the viewer.
- **Clumped, not scattered.** Flowers in drifts, reeds in two or three stands, rocks in groups with one much
  larger than the rest.
- **Each game has a palette**, and naming one is the quickest brief: KQ1 green, KQ4 blue and black, SQ3 magenta
  and red on black, PQ2 black, cyan and white, QFG2 and Camelot warm sand and stone, Iceman blue (style-guide.md
  section 8).

## 5. Colour and dither, in practice

**How bitsplat picks colours.** Every art pixel's colour is matched to the palette in a perceptual space. With
`--dither 1 --dither-pattern checker` and no `--dither-pairs`, a pixel lying between its two nearest entries
becomes their checkerboard. The skill's first version reproduced that matching (`matchPoint` in ShaderCommon.h,
`styliseArt` in Shaders.metal) and searched for the colour of each pair that survives the most drift, then checked
every one on the GPU. Only 45 of the 120 pairs were reachable in each match mode (51 in either). They covered 74%
of Sierra's dithered area.

**The missing quarter was black.** Black plus green, brown, red, magenta or cyan is Sierra's standard shade, and
24% of all its dithered area. The midpoint of black and a colour is always nearer that colour's dark sibling or
dark grey than it is to black, so nearest-pair dithering can never choose black. The skill had to substitute dark
grey plus the colour. That is close in value but wrong in feel: greyer shadows, and a dark-grey share that grows
in shade-heavy pictures.

**`--dither-pairs` fixed it.** With it, every pair of palette entries is a candidate of its own (16 solids and 120
pairs), matched at the midpoint of its two entries' match points. Each pair's authoring colour is the OKLab
midpoint of the two colours, `PaletteBuilder.pairColor(a, b)`, which `Sierra.mix(a, b, match: .pairs)` returns.
On a chart of all 136 patches it rendered 136 of 136 exactly, against 57 of 136 without it (41 of 120 pairs). That
held in perceptual and hue matching, and with hysteresis and surface history on. The 136 targets are at least 0.0057
apart in perceptual matching and 0.008 in hue. In `rgb` and `brightness` matching some pairs mix to the same colour
(black + cyan is blue + green), so the pair mode is for `perceptual` and `hue` only. Use `.pairs` for every new
scene. The older modes remain for the scenes made before it: the ega-* demos author for perceptual or hue.

**Which pairs to reach for.** Use the material table in palette.md section 2. In short:

- shade: black + the colour (now exact);
- a hue EGA lacks: olive (green/dark grey), tan (brown/light grey), khaki (light grey/yellow), cream sand
  (yellow/white);
- a step between siblings: green/light green, blue/light blue;
- tints with white;
- the dark frames of painterly pictures: black/dark grey, green/dark grey, black/blue.

**Authoring rules learned the hard way:**

- Author every surface at an exact colour or an exact pair colour. A hand-picked in-between colour lands on
  whatever candidate is nearest, and a scene full of them dithers at random.
- Keep `let match: Sierra.Match` in the scene and `--match` on the render in step. `sierra_render.mjs` warns
  when they differ. A scene authored for `.perceptual` and rendered with `--dither-pairs` comes out with the
  wrong pairs in places, and so does the reverse.
- Render unlit (`--no-lit`). Light moves a colour off its pair, so a lit pair can fall into a neighbouring one. If
  something must be lit, give everything dithered `mesh.glow = 1`.
- A checkerboard needs about 3 pixels in both directions to read as a colour. A thinner shape in a pair breaks
  into dots, so draw thin things solid.
- Don't vary a face's shade (bitsplat's `addBox` and kit props vary faces by 5%). Each variation is a new
  in-between colour, so it dithers. Use `addSolidBox`, `addLoft(variation: 0)` and `addBlob(variation: 0)`.

## 6. The camera: from tilt, to crop, to a shifted lens

Sierra's camera is a level camera with a shifted lens: verticals never lean, yet eye level sits in the upper third.
bitsplat's camera reached it in three steps.

1. **Tilt** (`--mode pitch`). Raising the horizon by pitching down makes verticals lean towards a point below the
   picture. With the fixed 40-degree lens bitsplat had then (261 rows), the lean at the edges is 2 degrees for a
   horizon on row 77, 5 for row 50 and 8 for row 23. Two degrees
   already shows as a one-pixel step every 27 rows down a long wall. Sierra drew these at 0.
2. **Render tall and crop.** With a fixed 40-degree field of view and no lens shift, the first version of the skill
   rendered a taller picture with the horizon on its middle row and cropped the 190 rows wanted. Verticals came
   out exact, but the lens grew to fit the taller picture: 384 rows for a horizon on row 50, against Sierra's 200.
   The perspective went flat, and side walls turned to narrow wedges that a dither could not survive on. A
   "mixed" mode tilted until the lean reached 2 degrees and cropped for the rest, which brought the lens to about
   315.
3. **`--fov` and `--lens-shift`.** The two options make the crop unnecessary: render 190 rows directly, choose the lens
   with `--fov`, and move the horizon with `--lens-shift` in picture heights (row = 95 + 190 x shift for the
   optical axis). A lens-shifted render matched the taller render cropped to within 0.01 per channel.
   `sierra_camera.mjs` now defaults to `--mode shift` with Sierra's 200-row lens (a 50.8-degree vertical field):
   exactly the camera the corpus measured. The ega-* demos were made with the cropped cameras and keep them,
   expressed in `--fov`, `--lens-shift` and `--zoom` (section 11).

**Choosing the numbers.** Eye height follows from the hero: eye = person x (feet − horizon) / hero for a level
camera. KQ4's room (horizon 77, hero 33, feet 150) puts the eye 3.8 m up, QFG2's (23, 48, 165) 5 m, and
Camelot's halls (107, 53, 175) 2.2 m. With a 1.7-unit person that is 2–3 person-heights, indoors too. Lower, and the
floor collapses into a thin band; higher, and the picture turns into a map. The lens changes how fast things
recede, not how big the hero is. A longer lens narrows the side walls and slows the floor's convergence; a shorter
one steepens both. Stay near 200 unless a scene needs otherwise. A cut-away diorama (Hero's Quest huts, Iceman's
submarine) looks almost parallel, and suits a long lens with a high horizon.

**The Stage.** `Sierra.Stage(eye:pitch:focalRows:centreRow:)` is the camera as SierraKit sees it, so the scene can
be drawn by row and column. It is only right for the options it was printed with. Every warning
`sierra_render.mjs` gives about a Stage means things drawn in picture space will land in the wrong place.

## 7. Getting crisp pixels out of a splat renderer

bitsplat paints each art pixel from splats, Gaussian footprints laid over every surface. Sierra's pixels are exact.
Four defaults stood between them, and each was found by rendering a test scene and counting stray pixels:

| Default | What it did | Measured | Fix |
| --- | --- | --- | --- |
| `--supersample` (in the first look) | averages the four samples of an art pixel whenever all are covered, and the palette turns that average into a third colour | a test scene: 919 stray pixels with it, 12 without; the glade: 12 colours → 10; the cove: one-pixel "lines" 9.8% from fringes alone | never use it; the look passes `--no-supersample`, which also overrides a scene's defaults |
| low-pass filter (variance 0.3 px²) | widens every splat by about a pixel: shapes grow a pixel on each side, a one-pixel line comes out three pixels wide, a single pixel becomes a 3x3 blob | a 1-pixel band rendered about 3 pixels wide | `--filter 0.05`: the disc reaches about 0.4 px past its shape, so a shape covers exactly the pixels whose centres are inside it |
| level of detail | swaps in coarser splats far off, ignoring each piece's own grain | one-pixel stars rendered as "+" | `--no-lod` |
| snapping (in the pixel-art preset) | shifts the picture by up to half an art pixel so the scene's centre lands on a whole pixel | lines on a pixel boundary split into two | keep the hero at the origin and rows whole, which makes the shift zero; `--no-snap` turns it off if ever needed |

Smaller lessons:

- **Lines.** A line along a row or column must run through pixel centres (row 124.5). On a boundary (124.0) it
  covers two rows. `addPictureLine` defaults to a width of 0.35 rows, which gives one pixel at any angle.
- **Edges between two shapes are exact only without supersampling.** The throne-room trial first saw cyan, blue
  and brown fringes along every edge of a closed room. With supersampling, a pixel whose four samples all
  belong to some surface is averaged; only pixels that see the background get a vote. Hue matching hid this,
  and so did outlining shapes in black, but removing supersampling cured it.
- **Pixel-exact needs dense splats.** `addPicture` lays splats every 0.75 rows on the picture (`Sierra.pictureSpacing`).
  Anything sparser opens gaps under `--filter 0.05`. That is why the older world-space helpers, sized by depth,
  show holes far off.

## 8. Drawing in picture space: what had to be invented

The first test scenes were built in world space, the way bitsplat's other scenes are, and placed by guesswork.
Things floated, sank, or landed a few pixels off the row the plan said. Sierra's artists drew on the screen, so
the kit now does too.

- **`addPicture(outline, on: plane, stage:, color:, layer:)`** takes a (column, row) outline and lays it on a plane
  (`.flat(z:)` facing the camera, `.level(y:)` for ground and ceilings, `.wall(x:)` for side walls) exactly where
  the camera sees it. Side walls and ceilings came from the corridor trial: its agent had to write 60 lines of
  plane helpers, so the kit grew them.
- **Splats sized by the picture, not the world.** The glade first needed 12.9 million splats, over bitsplat's limit
  of 8,388,608, because ground near the horizon was covered as finely as ground at the hero's feet. Sizing splats
  from each piece's size on the picture cut it to 4.3 million, and the study from about 11 million to 2.7. The limit
  applies to the finest level of detail, while the printed count includes every level (about 4/3 of the finest).
  So a printed 10 million can still render, and a refused scene reports a smaller number.
- **A robust triangulation.** Ear clipping made long slivers out of elongated outlines (streaks, horizons), and
  each sliver got far more splats than its area needed. The kit's triangulation covers 200 test outlines exactly
  (coverage ratio 1.00000) without slivers.
- **Layers that step along the ray.** Marks on a surface (joints on a floor, a rug over the joints) were first lifted
  a fixed height above it. Joints lifted 0.02 still showed through a carpet lifted 0.03 at 20–30 units, because
  depth precision falls with distance. 24-bit depth sorting did not help. Each `layer` step now brings a shape
  nearer along its own ray, so it stays where it was drawn: 1% of its distance on level planes and walls, 0.3% on
  flats. Keep layers few near solid props. Five steps on a floor moves a rug 5% nearer, which can put it in front
  of a table leg standing on it.
- **Feet on rows.** A flat whose foot is above the row where its depth meets the ground floats; one below it sinks.
  `stage.z(row:)` gives the depth whose ground shows on a row. Put a flat's foot a row or two below that row so no
  seam shows what is behind. Ground nearer than a flat's foot row is in front of the flat, so a far meadow must stop
  at the row the tree line stands on.
- **Scale by measurement.** `addScaleFigure` stands a 1.7-unit figure at the hero's spot, and
  `sierra_check.mjs --measure lightMagenta` reads its height. In the exterior template, with the 200-row lens, it
  measures exactly the planned 40 rows. Feet planned "on row 165" touch the ground at 165.0, so the figure's lowest
  pixel row is 163–164.

## 9. Faults and fixes

| What you see | Usual cause | Fix |
| --- | --- | --- |
| a third colour along edges (cyan round greys, brown along dark lines) | supersampling | `--no-supersample` (the look has it); take `--supersample` out of SceneDefaults |
| one-pixel lines three pixels wide; shapes a pixel too big | default filter | `--filter 0.05` |
| stars and flowers as crosses | level of detail | `--no-lod` |
| lines two pixels thick, along rows or columns only | the line runs on a pixel boundary | put it through pixel centres (row r + 0.5) |
| speckle where two shapes overlap | same plane and same layer | put the upper one a layer up |
| a rug or window drawn over a solid prop in front of it | too many layer steps near the prop | use fewer layers, or set `Sierra.layerStep` smaller for that scene |
| sky or a far layer showing through a thin gap at a join | shapes that only touch, or a flat's foot above its ground row | overlap by a pixel; foot a row or two below `stage.z(row:)` |
| a flat floating, or sunk into the ground | foot not on the row its depth meets the ground | take its depth from `stage.z(row:)` of its foot row |
| everything a few pixels off the plan | Stage made for other camera options | render with the options the Stage was printed for, or paste the new line |
| dithers in the wrong pairs (greyish shade, odd tints) | scene `match` and render `--match` differ | keep them the same; `sierra_render.mjs` warns |
| random dithers across a solid | lit render, an in-between colour, or a face with varied shade | `--no-lit`; exact colours; `addSolidBox`, `variation: 0` |
| a dither breaking into dots | the shape is thinner than about 3 pixels | draw it solid |
| fences, ribs or planks merging into a solid band far off | repeated things closer than about 3 pixels | thin them out or stop them where `stage.unitsPerColumn(z:)` says they get that close |
| verticals with a one-pixel step every few dozen rows | a tilted camera | `--mode shift` (the default) |
| side walls a sliver; nothing fits on them | a long lens | the default 200-row lens; draw the back wall narrower |
| a ceiling that never appears | the ceiling is below the eye | rooms 1.4–2 times the eye height tall |
| "The scene has N splats; the most supported is 8,388,608" | large shapes on many layers, or fine world-space solids far off | draw shapes no larger than needed; `mesh.grain` / `Sierra.depthGrain` for far solids |
| palette or look options ignored | given before `--demo` | everything after `--demo` (the scripts do this) |
| `--measure` finds the wrong region | the scale figure's colour is used elsewhere | give the figure a colour the picture does not use |
| the checker says "lines low" on a painterly picture | lines inside dithered areas are not counted | a known blind spot; look at the picture |
| the checker says "sky low" at night | black night skies are not counted as sky | a known blind spot |

## 10. Lessons from the test scenes

The skill was refined against scenes made by fresh agents from the prompts in `evals/`, in two rounds, plus two
worked examples. They became the ega-* demos. What each taught:

- **Throne room (painterly, one-point).** Edge fringes in a closed room (section 7), and a painterly dither share
  that would not rise while the frame was solid black. Camelot and QFG2 frame scenes in *dithered* darks
  (black/dark grey stone, green/dark grey foliage), and a solid black frame alone keeps a picture under 40%
  dithered. It renders in hue matching, the one demo that does.
- **Sunset cove (flat, KQ4).** Supersampling made every one-pixel feature two rows of blend: glitter, ripples,
  plank joints. It also needed a recipe for open water meeting the sky. The water is a level plane out to the row
  below the horizon, and the sky a flat at `stage.z(row: horizon + 0.5)`, so the sea line is a level row. Warm skies
  are flat horizontal bands with ragged edges, and the sun's reflection is a column of short streaks.
- **Spaceship corridor (flat, SQ3).** It needed to draw on side walls and ceilings, which led to `.wall` and `.level`
  at any height. Repeated doors and panels fused into bands far off; Sierra's artists simplified them where they
  came closer than about 3 pixels, and so must a scene. Rhythm is the style in architecture: keep it regular and
  vary the details, unlike organic things.
- **Moonlit graveyard (painterly, night).** Stars must be single pixels (`addPixels`), which needs `--no-lod`. Mist
  works as ragged horizontal bands in light grey/white or blue/light blue on a flat at the depth of its lowest row,
  with shapes crossing in front of it. Parallel, even bands look constructed.
- **Wizard's study (flat, KQ4 interior).** The round-two version had no checker flags. It confirmed the interior recipe:
  plan the back wall's foot row, top row and left and right columns, draw each surface well past its edges, let
  the depth test cut the corners, and put the room's features on the back wall.
- **Forest glade (worked exterior).** The layer recipe for exteriors: sky, far silhouette, tree wall, ground
  streaks 3–7 rows thick and thinner with distance, props with shadow patches, dark frame.

Across all of them, **looking at the 4:3 preview after every render** found more faults than any number. Most
faults are invisible in code and obvious in the picture. `sierra_zoom.mjs` rings stray pixels. Sierra's own
pictures have a few hundred texture dots, so a cluster along an edge is the thing to chase.

## 11. Turning a scene into a demo

A scene is done when `--demo NAME --snapshot out.png` renders the finished picture by itself. Its SceneDefaults
line must hold the whole look and the camera, which is the line `sierra_camera.mjs` and `sierra_render.mjs` print.

The six ega-* demos were made with the old cropped cameras: a tall render H rows high, cropped from row C. The
same picture rendered at its finished size is:

```
--pixels-high 190  --fov 2·atan(tan(0.35)·190/H)  --zoom 190/H  --lens-shift 0,(H/2 − C − 95)/190
```

Same eye, same target, same lens; only the picture is shorter. Derive H and C from the actual render, not from
the plan. The glade's tall render was 230 rows, not 190 + 39, and the first conversion was off by 23,333 pixels
until that was corrected (then 10). All six demos match their cropped renders to within 2–10 of 60,800 pixels.
Check every conversion like that, with a pixel diff against the original render.

Register a demo in three places in `Demos.swift` (sceneDefaults, names, named), give it a name bitsplat does not
already use (`study`, `throne` and the six `ega-*` names are taken), and put a preview in `docs/images/` if it
joins the gallery.

## 12. Known issues and open questions

- **`--verify-sort` fails on the Sierra scenes** ("a footprint's bounding box is wrong"), on main and without any lens
  shift, while the castle passes. The cause has not been tracked down. The kit's very flat splats against the
  verifier's one-pixel tolerance are a guess. The pictures themselves are right.
- **Some renders vary from run to run**: mire, chapel and diffusion among the shows, and the ega-* scenes by 1–3
  pixels (two runs of `--demo ega-study` differ in 2 of 60,800). When comparing renders across a change, compare
  against two baseline runs, not one.
- **Checker blind spots**: black night skies are not counted as sky, and one-pixel lines inside dithered areas
  are not counted, so painterly pictures read low on lines.
- **The ega-* demos predate `--dither-pairs`** and author for nearest-pair dithering, with dark grey standing in
  for black in their shade pairs. Re-authoring them for `.pairs` would let their shadows use black as Sierra's do.
- **Not covered yet**: characters (views) in the style (33–53 rows, 5.5–6 heads, near side views on one
  baseline); priority and control screens to go with a background; animated parts (water, fire), which bitsplat
  could do with an animated `DemoModel`.

## 13. Numbers to keep at hand

| | |
| --- | --- |
| Picture | 320 x 190 art pixels, pixel aspect 0.8333 (1.2 tall), `--size 1600x1140` |
| Hero | 33–53 rows (KQ4/SQ3 33, LSL2 36, QFG1 42, PQ2/Iceman 44, LSL3 45, QFG2 48, KQ1 49, Camelot 53) |
| Eye level | median row 50; exteriors 25–60, interiors 60–100; by game: Camelot 107, KQ4 77, PQ2 73, SQ3 60, LSL2 40, LSL3 37, QFG1 33, Iceman and QFG2 23 |
| Eye height | 2–3 person-heights (Camelot 1.3) |
| Lens | about 200 rows (`--fov 50.8154` at 190 rows); vanishing point on column 160 (middle half 144–172) |
| Colours | about 10 per picture (5–13); black 27% (6–74%); neutrals 56% (28–88%) |
| Dithered | median 33% (5–72%); flat games 8–25%, painterly 34–63% |
| Pairs | 24% of the dithered area is shade (black + colour); 38% invented hues; 24% sibling steps; 11% tints |
| Lines | 2.5% of pixels one pixel wide (0.8–5.9%), a third darker than both sides |
| Detail | 1.15x average across rows 50–110, 0.7x at the bottom; centred between columns 143 and 174 |
| Sky | top 12% when present; up to half over open sea |
| Ground streaks | 3–7 rows thick, 20–90 columns long, thinner and closer towards the horizon |
| Splat limit | 8,388,608 at the finest level; picture-space drawing costs about 3 splats per art pixel per layer |
