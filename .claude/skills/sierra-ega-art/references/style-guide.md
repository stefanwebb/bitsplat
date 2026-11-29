# The Sierra SCI0 background style, measured

Measured from 918 backgrounds of ten Sierra SCI0 games (1988–1990): King's Quest IV, King's Quest I (SCI
remake), Space Quest III, Leisure Suit Larry 2 and 3, Police Quest 2, Hero's Quest (Quest for Glory I), Quest for
Glory II, Codename: Iceman, Conquests of Camelot. Every pic was extracted losslessly, re-rendered from its
drawing commands and measured pixel by pixel; perspective was measured from the long straight lines of the
drawings and from circles lying on floors. "Rows" and "columns" are art pixels of the 320 x 190 picture, row 0 at
the top. `scripts/sierra_check.mjs` measures a picture the same way and prints these ranges next to its own
numbers (p10–p90 of the corpus).

## Contents

1. Format and scale
2. Colour
3. Dithering
4. Composition and value
5. Projection and camera
6. Drawing conventions
7. Scene types
8. The ten games at a glance

## 1. Format and scale

- **320 x 190 art pixels** (a 320 x 200 screen less a 10-line menu bar), shown on a 4:3 monitor, so every pixel
  is **1.2 times as tall as wide**. Artists drew for that shape: a circle drawn round on the CRT is 1.2 times as
  wide as tall in the stored pixels. Always judge proportions on the 4:3 preview, never the raw 320 x 190 image.
- **The player character is 33 to 53 rows tall** and the same size everywhere in a room (SCI0 cannot scale
  sprites): KQ4 and SQ3 33, LSL2 36, QFG1 42, PQ2 and Iceman 44, LSL3 45, QFG2 48, KQ1 49, Camelot 53. That is 17–28%
  of the picture's height; for a 1.75 m person, 19–30 rows per metre, and the picture spans 9–14 m across at the
  person's depth. Early games drew people small, later ones moved the camera closer.
- Figures are stylised, 5.5–6 heads tall, drawn as near side views standing on one baseline.

## 2. Colour

- **Sixteen fixed EGA colours.** The median picture uses **10** of them (p10–p90: 5–13); only 5% use all 16.
- **Neutrals carry the picture**: black, dark grey, light grey and white are 56% of a typical picture (28–88%).
- **Black is the biggest single colour**: 27% of the median picture (6–74%), 35% of all pixels. It is the void
  round cut-away rooms, night, space, silhouettes, shadow and outlines. A quarter of all pictures are more than
  half black.
- **Saturated colours are accents** inside that neutral structure. One warm accent (a roof, flowers, a
  lantern, clothing) in an otherwise cool or green picture is typical.
- **Each game has its own palette**, a useful brief for "in the style of":
  - King's Quest I: green (16.6% green, light green and their mixes everywhere outdoors).
  - King's Quest IV: blue sea and sky, white, black interiors; 42% black in the median picture.
  - Space Quest III: magenta, red and blue on black; 8 colours in the median picture (the fewest).
  - Police Quest 2: black, cyan and white, institutional; 45% black.
  - Leisure Suit Larry 2 and 3: grey city, blue sea, magenta and pink accents.
  - Hero's Quest: greens and greys; Quest for Glory II: warm sand (white/yellow, brown, light grey).
  - Codename: Iceman: blues and greys; Conquests of Camelot: warm stone, yellow, brown, red.

## 3. Dithering

- **Only 50% checkerboards of two exact colours**, never ordered gradients, error diffusion or noise. Each pic
  carried a table of 40 colour pairs; painting with a pair filled an area with its checkerboard.
- **How much is dithered is a style choice, made per game**: share of the picture in checkerboards, median per game:
  - flat, graphic: Police Quest 2 8%, Space Quest III 17%, King's Quest IV 17%, Larry 2 25%;
  - painterly: Larry 3 34%, Iceman 47%, Hero's Quest 52%, King's Quest I 61%, Quest for Glory II 62%, Camelot 63%.
  Across all ten the median picture is 33% dithered (5–72%). Decide "flat" or "painterly" before building and
  pass `--style flat|painterly` to the checker.
- **What the pairs are for** (share of dithered area):
  - two hues making a colour EGA lacks (38%): olive = green + dark grey, tan = brown + light grey, khaki = light
    grey + yellow, cream sand = yellow + white;
  - a colour with black, for shade (24%); bitsplat reaches these only with `--dither-pairs` (palette.md), which the
    skill's look uses;
  - dark and bright of one hue (24%): green + light green, blue + light blue, the step between them;
  - a colour with white, a tint (11%); greys stepped with greys (3%).
- **Dithered fills are flat fills too**: a whole meadow in green/light green, a whole beach in yellow/white. They
  are used as colours, over large areas, not only at transitions.
- **Painterly pictures dither their darks as well.** Camelot and Quest for Glory II frame their scenes in dark
  dithered stone and foliage (black/dark grey, green/dark grey) where King's Quest IV would use solid black: a
  solid black frame alone keeps a picture under 40% dithered.

## 4. Composition and value

- **Eye level (the horizon, or the vanishing point indoors) sits in the upper third**: median row 50 of 190, half
  of all scenes between rows 3 and 80. Outdoors, sky takes the top 12% of the picture (median, when there is sky),
  up to half in views over open sea or sky; often there is none (a canopy, a ceiling, a cliff closes the top).
- **Detail lives in the middle band and the floor stays plain**: edges per row are 1.15x the picture's average
  across rows 50–110 and fall to 0.7x at the bottom and 0.86x at the top. The floor where characters walk is kept
  quiet so a 33-row sprite reads against it.
- **Centred**: the horizontal centre of the picture's detail is between columns 145 and 172 in 80% of pictures.
- **Framed by darkness**: dark foreground silhouettes at the left and right edges (tree trunks, rock, foliage,
  pillars), rooms cut away and floating on black, a black forest border, an ornamental frame (Camelot). The
  picture closes in on its middle.
- **Value structure, outdoors**: dark in front (silhouettes, black or near-black), lit in the middle (the place
  the player walks, often a sunlit clearing or beach in yellow/white or light green), dim far off (blue or dark
  blue silhouettes against a light sky).
- **Depth by layering, not by detail**: overlapping flat shapes (a tree line in front of a hill line in front of
  sky), colour shifting with distance (near cyan water, far blue), ground marks drawn closer together farther off.

## 5. Projection and camera

- **True linear perspective with an upright picture plane**: receding lines meet at a vanishing point at
  **column 160** (median of 102 scenes; middle half 144–172), and **vertical edges never lean** (two thirds of all
  long near-vertical lines are exactly vertical; the rest are mostly organic). Rooms are one-point stage sets
  seen square on. The camera is level with a shifted lens, not tilted.
- **Eye level by game** (median row of the vanishing point): Camelot 107, KQ4 77, PQ2 73, SQ3 60, LSL2 40,
  LSL3 37, Hero's Quest 33, Iceman 23, QFG2 23. Higher eye level = steeper view: KQ4 and PQ2 look nearly level
  (about 5 degrees), Iceman and QFG2 look down about 20 degrees, and SQ3 ranges from level corridors to an office
  maze seen from about 50 degrees.
- **Lens**: about 200 rows of focal length (a 65-degree horizontal field of view), from square floor tiles,
  consistent with circles on floors (16–26 degrees seen from above). In bitsplat that is `--fov 50.8154` at 190
  rows, sierra_camera.mjs's default; see camera.md.
- **The camera's eye is 2 to 3 person-heights above the ground** where the hero stands at true size: eye height
  = person height x (feet row − horizon row) / hero rows. KQ4 (horizon 77, hero 33, feet 150): 3.8 m. QFG2 (23,
  48, 165): 5 m. Camelot (107, 53, 175): 2.2 m.
- **Three cameras disagree, and that is the style**: the backgrounds are perspective seen from 15–30 degrees
  above, the sprites are drawn level and never shrink, and the engine moves sprites 3 pixels across for 2 down
  (as if seen from 53 degrees). Players never notice because the walkable floor is shallow and plain.

## 6. Drawing conventions

- **Everything is hand-traced**: about 1,200 short line segments and 100 flood fills per picture. Outlines
  wander; crowns of trees are rows of bumps of different sizes; rocks, bushes and clouds are lumpy; nothing is a
  clean ellipse or a ruler line except architecture.
- **Ground is painted in horizontal streaks**: two to four tones (light green, green, their mix, a shade or a
  dirt brown) in elongated patches 3–7 rows thick and 20–90 columns wide, closer together and thinner towards
  the horizon. This is what makes a flat floor read as a receding plane.
- **One-pixel lines are about 2.5% of the pixels** (0.8–5.9%): bark, planks, cracks, window frames, the edges of
  shapes. About a third of them are darker than what is on either side (black or the dark sibling); the rest are
  coloured lines (a lighter edge, a different hue).
- **No consistent light direction**: where a colour meets its bright sibling, the bright one is on the left
  50% of the time and above 52%. Shade goes where forms turn away and under things, not according to one sun.
  So do not light the scene; paint the shade.
- **Shadows are flat patches**: under trees, rocks and props, in the dark sibling or a shade pair, reaching a
  little toward the viewer. Things standing on the ground get a dark band where they meet it.
- **Clump, don't scatter**: flowers in drifts, reeds in two or three stands, rocks in groups. Repeated things
  vary in size and lean; one is much larger.

## 7. Scene types

Typical layouts, from viewing all 918 pictures. Rows are approximate; vary them.

**Forest or meadow exterior** (KQ1, KQ4, Hero's Quest). Horizon rows 30–60. Sky only in gaps or a strip at the
top (light blue with white, lumpy clouds; often a canopy instead). A tree line or forest wall across the middle
with its foot on rows 60–90: a scalloped green canopy, a dark band of trunks under it, bushes along its foot. Far
tree lines in blue or black/blue. Ground in green streaks with a dirt path (brown, brown/dark grey ruts) winding
from the bottom edge to an exit at the side or into the trees. Foreground: a black or near-black tree trunk at one
edge, foliage closing the top on that side, a dark bush in a bottom corner. Flowers or a prop as the accent.

**Coast and water** (KQ4, LSL2, Iceman). Horizon rows 25–60, a level sea line. Light blue sky with white clouds;
sea in blue, nearer water in light blue or cyan, a breaking shore in light cyan and white; beach in yellow/white
with brown or light grey/yellow wet sand. Rocks in light grey with dark grey. Palm or tree silhouettes framing.

**Town street or building front** (LSL2, PQ2, Camelot). Buildings square to the camera (fronts flat to the picture),
a pavement or road receding to the vanishing point at column 160, eye level rows 40–80. Strong verticals.
Windows as dark rectangles with light frames. Grey and white neutrals with one or two colours.

**Interior, one-point room** (KQ4 castle, PQ2 offices, QFG rooms). Back wall flat facing the camera, side walls,
floor (and often a ceiling) converging on a vanishing point at column 160, rows 60–100. The eye is the usual
2–3 person-heights up, so rooms are drawn tall (the back wall about twice the eye height, the ceiling well above
the eye if it is to show). Often a cut-away: the room floats on black with rounded or ragged edges, or a dark
frame of wall surrounds it. Floor tiles or planks drawn in perspective. Furniture as boxes against the back wall,
the floor in front left open for walking.

**Cut-away diorama** (Hero's Quest huts, Iceman's submarine). A small building or room shown from above at
30–45 degrees, cut open, floating on black. These look like parallel projection; use a long lens (`--lens 400` or
more, with a high horizon) to approach that.

**Corridor** (SQ3, QFG2). One-point, deep, symmetric, with the vanishing point at column 160 and a strong
repeating rhythm of side elements (doors, pillars, shelves, panels) converging; eye level from mid-frame to above
the frame (looking down the corridor from above). Keep the rhythm regular and vary the details; far off, where
the elements come closer than about 3 pixels, simplify them to plain uprights or leave them out.

**Dusk and sunset** (Larry 2 and 3, KQ4). A level horizon low in the frame (rows 40–70); the sky in flat
horizontal bands with ragged edges, yellow/white round a white or yellow sun, then light red, red or magenta
mixes, magenta, blue/magenta and blue at the top; a few long thin clouds in the warm colours. Land and buildings
go dark (black, dark grey, brown) and become silhouettes against the sky, with lit windows in yellow. On water,
the sun's reflection is a column of short horizontal streaks in yellow and white.

**Night** (KQ4's night versions, Iceman, the mire). Sky black or blue/black, stars as single white pixels, a moon
as a white disc. Everything a step darker: blue for distance, black silhouettes, a few lit areas in their day
colours (lamplight, a lit window) as the accents.

**Desert, cliffs, caves** (QFG2, SQ3, Camelot). Large dithered fills (yellow/white sand, red and brown rock with dark
grey), dark cave mouths, banded strata; caves are rock framing a lit floor, on black.

## 8. The ten games at a glance

| Game | Hero rows | Eye level row | Dithered | Black | Colours | Look |
| --- | --- | --- | --- | --- | --- | --- |
| King's Quest IV | 33 | 77 | 17% | 42% | 9 | flat, blue and green, black vignette interiors |
| Space Quest III | 33 | 60 | 17% | 37% | 8 | flat, neon magenta/blue/red on black |
| Leisure Suit Larry 2 | 36 | 40 | 25% | 19% | 10 | flat, grey city, blue sea |
| Hero's Quest | 42 | 33 | 52% | 29% | 10 | painterly greens, dark borders |
| Police Quest 2 | 44 | 73 | 8% | 45% | 11 | flat, cyan and white offices on black |
| Codename: Iceman | 44 | 23 | 47% | 25% | 9 | painterly blues |
| Leisure Suit Larry 3 | 45 | 37 | 34% | 32% | 10 | jungle silhouettes, pink |
| Quest for Glory II | 48 | 23 | 62% | 15% | 9 | painterly warm sand, high views |
| King's Quest I (SCI) | 49 | — | 61% | 22% | 10 | painterly greens |
| Conquests of Camelot | 53 | 107 | 63% | 15% | 11 | painterly warm stone, framed |
