---
name: sierra-ega-art
description: Create original pictures in the style of Sierra's 1988-1990 SCI0 adventure-game backgrounds (King's Quest IV, King's Quest I SCI, Space Quest III, Leisure Suit Larry 2 and 3, Police Quest 2, Hero's Quest / Quest for Glory, Codename Iceman, Conquests of Camelot) by building and rendering a bitsplat scene - 320x190 art pixels in the 16 EGA colours, 50% checkerboard dithers of exact colour pairs, a one-point perspective stage seen from the front, dark framing and a lit middle. Use it whenever the user wants a scene, background, room, location or screen "in the style of" a Sierra, SCI, King's Quest, Space Quest, Quest for Glory or other late-80s 16-colour EGA adventure game, asks for a "Sierra-style", "SCI0-style" or "EGA adventure game" picture from bitsplat, or wants a new bitsplat scene made for the EGA palette, even if they only name one of those games or say "like an old DOS adventure game".
---

# Sierra SCI0-style EGA art with bitsplat

Builds a new bitsplat scene that renders as a Sierra SCI0 background: what the style is (measured from 918 of
Sierra's own backgrounds), how to frame it with bitsplat's camera (Sierra's own: level, lens shifted, a 200-row
lens), how to draw in picture space so every shape lands where a Sierra artist would have put it, how to author
every colour and 50% dither exactly, and a checker that compares the result with the originals. Why each rule is
there, and the experiments that settled it, are in `references/field-notes.md`.

Make original pictures in the style. Do not recreate a specific Sierra screen, character, logo or game location,
even renamed; echo a game's palette, camera and habits instead.

All paths below are relative to the bitsplat repository root; the skill's files are in
`.claude/skills/sierra-ega-art/`, the kit is `Sources/SplatViewer/Scenes/SierraKit.swift`, and the six ega-* demos
beside it (`Sierra*.swift`) are finished examples. Node 18+ runs the scripts; no packages are needed.

## Workflow

### 1. Brief

Settle these before writing code, from the user's request and `references/style-guide.md`:

- **Subject and scene type** (forest, coast, street, one-point interior, cut-away, corridor, dusk, night, desert
  or cave; style-guide section 7) and, if the user names a game, its row in the games table (section 8).
- **Flat or painterly**: aim for the per-game share of dithered area (flat games 8–25%, painterly 34–63%); the
  checker's wider range is the spread between single pictures.
- **Camera numbers**: horizon row (exteriors 25–60, interiors 60–100), hero height (33–53 rows), the row where
  the hero's feet are at that size (150–175), and the lens if not Sierra's 200 rows.
- **Palette**: four to six of the sixteen colours plus one small accent, from the material table in
  `references/palette.md`; which surfaces are solid and which are pairs, and the black pairs for shade.
- **Layer plan in rows and columns**: where the sky ends, the row where each layer meets the ground (far
  silhouettes, the middle wall, props), what frames the edges dark, where the lit middle and the walkable floor
  are. For a room: the back wall's foot row, its top row and its left and right columns.

### 2. Camera

```sh
node .claude/skills/sierra-ega-art/scripts/sierra_camera.mjs --horizon 50 --hero 40 --feet 165
```

It prints the eye position (check it is 2–3 person-heights up), the SplatViewer camera options, the whole
SceneDefaults line (the Sierra look and the camera), and the `Sierra.Stage(...)` and `let match` lines to paste
into the scene. The default is Sierra's camera: level, with `--lens-shift` putting the horizon on its row (vertical
edges exactly vertical) and `--fov` giving a 200-row lens. `--lens ROWS` changes the lens: longer for a flat street
or a cut-away, shorter for a room whose side walls carry detail. Use the same options in every later step. Details:
`references/camera.md`.

### 3. Build the scene

Follow `references/building-scenes.md`:

- Start from `assets/SceneTemplate.swift` (exterior) or `assets/InteriorTemplate.swift` (one-point room), copied to
  `Sources/SplatViewer/Scenes/`, give it a demo name bitsplat does not already have, and register it in
  `Demos.swift` (three places). The ega-* scenes beside the kit show finished pictures of each scene type.
- Paste the Stage line, and the SceneDefaults line into the scene's `SceneDefaults` entry. Keep
  `let match: Sierra.Match = .pairs` and author every dither as `mix(a, b)`: with `--dither-pairs` all 120 pairs
  are exact, black with a colour included (Sierra's shade).
- Then **draw in picture space**: `mesh.addPicture(outline, on: plane, stage:, color:, layer:)` lays a (column, row)
  outline onto `.flat(z:)` (facing the camera), `.level(y:)` (ground, water,
  ceiling) or `.wall(x:)` (side walls), exactly where you drew it; `addPictureLine` draws one-pixel lines;
  `stage.z(row:)` gives the depth whose ground shows on a row. Build things with volume as solids in exact colours
  (`addSolidBox`, `addLoft`/`addBlob` with `variation: 0`).
- Keep the scale figure (`mesh.addScaleFigure`) in until the camera is right.

### 4. Render and check

```sh
node .claude/skills/sierra-ega-art/scripts/sierra_render.mjs --demo NAME --horizon 50 --hero 40 --feet 165 \
     --style flat --out renders/NAME          # plus the same --lens / --mode as step 2
```

It builds, renders at 320x190 with the Sierra look after `--demo` (`--dither-pairs`, `--no-supersample`,
`--filter 0.05 --no-lod`), writes `renders/NAME.png` (the true-size picture, exact EGA colours) and
`renders/NAME-crt.png` (the 4:3 preview, the one to look at), and prints the checker's comparison with the Sierra
corpus and the SceneDefaults line to keep in the scene. It warns if the scene's Stage, its `Sierra.Match` or its
SceneDefaults camera disagree with the render, or its defaults ask for `--supersample`. Without `--horizon` it
renders a demo from its own SceneDefaults (`--demo ega-study`, say). With the scale figure in, run
`node .claude/skills/sierra-ega-art/scripts/sierra_check.mjs renders/NAME.png --measure lightMagenta`: the figure's
largest region should be `--hero` rows tall with its lowest pixel row a row or two above `--feet`.

### 5. Look, fix, repeat

Read `renders/NAME-crt.png` after every render, and go round at least three times. To look closely,
`node .claude/skills/sierra-ega-art/scripts/sierra_zoom.mjs renders/NAME.png --region C0,R0,C1,R1` writes an
enlarged crop with stray pixels ringed (Sierra's own pictures have a few hundred texture dots; clusters along
edges mean fringes, fighting layers or a dither on a shape too thin for it). Most faults are invisible in code and
obvious in the picture. Check against the list below and the checker's flags, fix the scene, render again; the
faults table in `references/field-notes.md` section 9 maps what you see to its cause. A flag is a question, not a
verdict (a night scene can be 80% black), but several flags together mean the picture does not read as Sierra's.
Two blind spots: the sky measure ignores black night skies, and one-pixel lines inside dithered areas are not
counted, so painterly pictures read low on lines.

### 6. Deliver

Give the paths of the true-size picture and the 4:3 preview, the camera numbers and the checker's summary, and
say what the scene contains. Take the scale figure out, put the final SceneDefaults line in the scene so
`--demo NAME --snapshot out.png` renders the finished picture, and leave the scene registered so it can be rendered
again or animated.

## What makes it read as Sierra's

Each rule is a measurement from the corpus (`references/style-guide.md` has the numbers and the reasons).

- **Format**: 320 x 190 art pixels, each 1.2 times as tall as wide (`--pixel-aspect 0.8333333`). Judge shapes on
  the 4:3 preview.
- **Camera**: perspective, the vanishing point on column 160 (build the scene facing +z, `--yaw 0`), vertical
  edges vertical (a level camera with a shifted lens), eye level in the upper third (median row 50), the eye 2–3
  person-heights up, indoors too, a lens of about 200 rows.
- **Colour**: exact EGA colours only. About 10 colours per picture. Neutrals carry the picture (median 56%, with
  black alone 27%); saturated colours are accents, with one small warm accent.
- **Dither**: only 50% checkerboards of exact pairs, made with `mix(a, b)` (`Sierra.mix(a, b, match: .pairs)`),
  used as flat fills for materials (grass, sand, stone, shade, distance) over areas at least 3 pixels across. Shade
  is black with the colour (black/green, black/brown, black/blue). Painterly pictures dither their dark frames too.
- **Crisp pixels**: no lighting (`--no-lit`), `--no-supersample`, `--filter 0.05 --no-lod`: every pixel is a
  planned colour or a planned pair, shapes cover exactly the pixels inside their outlines, and edges are hard, as
  Sierra's were. Overlap neighbouring shapes by a pixel so no seam opens.
- **Value**: dark in front (silhouettes at the edges, often closing the top), lit in the middle where the player
  walks, dim and blue far off. Sky usually about an eighth of the picture or none; more only over open sea.
- **Detail**: concentrated in rows 50–110; the floor near the bottom kept plain; centred on the picture.
- **Shapes**: hand-drawn, lumpy, irregular outlines (`Sierra.scallop`, `Sierra.blob`, `Sierra.ragged`), clumped
  and varied; architecture keeps its rhythm but varies its details. Ground in horizontal streaks 3–7 rows thick,
  closer together towards the horizon.
- **Lines**: about 2.5% of pixels are one-pixel lines (bark, planks, joints, cracks, frames), a third of them
  darker than either side: draw them with `addPictureLine` through pixel centres; single pixels with `addPixels`.
- **Grounding**: everything standing on the ground meets it on the right row and has a flat shadow patch.

## Checklist for each look at the preview

- Vanishing point on the centre column? Verticals vertical (no stepped lean on long edges)?
- Horizon on the planned row; sky not more than planned?
- Dark frame at the edges, lit middle, dim distance? Black (or dark dithers) a large share?
- Floor near the bottom plain enough for a character to read against; detail in the middle band?
- Outlines irregular and organic things varied; repeated architecture regular, simplified where it comes closer
  than 3 pixels?
- Only planned colours and pairs: no fringes along edges, no speckle (a layer fighting the one under it), no
  broken dots in thin dithered shapes? One accent, used once?
- Lines one pixel wide and unbroken? Ground streaked, thinner with distance?
- Nothing floating, sunk or showing a far layer through a seam? Shadow patches under things?
- People would be the hero's height on the walkable floor (scale figure, then remove it)?

## Files

- `references/field-notes.md`: the long version. How the style was measured, how Sierra's artists worked, what
  each experiment with bitsplat found (camera, colour, crispness, budget, layers), a table of faults and fixes,
  lessons from the test scenes, turning a scene into a demo, known issues, and the numbers to keep at hand. Read it
  when something looks wrong and the checklist does not say why.
- `references/style-guide.md`: the measured style, scene-type layouts, the ten games compared.
- `references/palette.md`: how bitsplat turns colours into dithers, material palettes, the pairs Sierra used.
- `references/camera.md`: bitsplat's camera against Sierra's, lens and modes, `Sierra.Stage`, the arithmetic.
- `references/building-scenes.md`: registration, drawing in picture space, recipes (exterior, interior, water,
  sky), solids, layers and budget, pitfalls.
- `scripts/sierra_camera.mjs`: camera, SceneDefaults line and Stage from horizon, hero and feet rows (`--lens`,
  `--mode`, `--match`).
- `scripts/sierra_render.mjs`: build, render, preview and check in one go, with consistency warnings.
- `scripts/sierra_frame.mjs`: turn any snapshot into the true-size picture and a 4:3 preview (`--crop`, `--menu-bar`).
- `scripts/sierra_zoom.mjs`: an enlarged crop with a pixel grid and stray pixels ringed (`--region`, `--strays`).
- `scripts/sierra_check.mjs` with `sierra_reference.json`: measure a picture against the corpus (`--style`,
  `--measure COLOUR`, `--json`); it also reads Sierra pics exported as 320x190 PNGs, for comparison.
- `scripts/build_reference.mjs`: rebuild `sierra_reference.json` from any folder of game folders of exported
  320x190 backgrounds (SCI Companion's `extract pic` output), to compare against other games.
- `evals/`: the five test prompts the skill was refined against, with what a good result looks like.
- `assets/SceneTemplate.swift`, `assets/InteriorTemplate.swift`: starting points (copy, rename, register).
- In bitsplat itself: `Sources/SplatViewer/Scenes/SierraKit.swift` (the kit) and `SierraGlade`, `SierraCove`,
  `SierraGraveyard`, `SierraStudy`, `SierraThrone`, `SierraCorridor` (the ega-* demos, finished examples).
