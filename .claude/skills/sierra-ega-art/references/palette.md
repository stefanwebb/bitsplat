# Colours and dithers in bitsplat

How to get Sierra's colours out of bitsplat's EGA palette, which pairs it can dither, and what to use for each
material. Everything here assumes the render options `scripts/sierra_render.mjs` uses:
`--no-lit --palette ega --palette-match perceptual|hue --dither 1 --dither-pattern checker --filter 0.05 --no-lod`.

## Contents

1. How a surface becomes a solid colour or a checkerboard
2. Material palettes from the corpus
3. The sixteen colours
4. The pairs Sierra used most, and what bitsplat can do with each
5. Every pair bitsplat can reproduce

## 1. How a surface becomes a solid colour or a checkerboard

bitsplat matches every art pixel to its nearest palette entry and, with `--dither 1 --dither-pattern checker`,
to a 50% checkerboard of its two nearest entries when it lies between 25% and 75% of the way from the nearest to
the second. So:

- **A surface authored in an exact EGA colour** (`Ega.green.color`, or `Sixteen.green`) renders as that colour,
  solid. That is most of a Sierra picture.
- **A surface authored at `Sierra.pair(a, b)`** renders as an exact checkerboard of a and b. The colour is not
  simply the average of the two: for many pairs the average is nearer some third colour (the midpoint of black
  and green is nearer green and dark grey), so each pair has a colour found by search that stays in the pair
  under the most drift. Only 45 of the 120 pairs are reachable in each match mode (51 in either).
- **Anything else** lands on whatever pair or colour is nearest, which is how a lit scene turns into an
  unplanned mess of dithers. Do not author in-between colours by eye.
- **`--palette-match`** changes which pairs are reachable (see the tables). `perceptual` is the default here;
  `hue` reaches a few pairs `perceptual` does not (blue/cyan, for one). Either works unlit; choose one per scene,
  author every pair for it (`Sierra.mix(a, b, match: .hue)`) and render with the same `--match`.
- **Lighting moves colours off their pair.** Render with `--no-lit`. If some part of a scene must be lit, set
  `mesh.glow = 1` on everything dithered so the light cannot shift it.
- **Never `--supersample`.** It averages the four samples of every art pixel that two shapes share and the
  palette turns the average into a third colour: fringes of cyan, brown or blue along every edge, and lone pixels
  turned to "ink tones". Sierra's edges were never anti-aliased. `sierra_render.mjs` leaves it out and warns if a
  scene's `SceneDefaults` asks for it.
- **A dither needs room.** A checkerboard reads as a colour over about 3 pixels or more in both directions; a
  thinner shape in a pair becomes broken dots. Draw thin things (lines, posts, ropes, small details) in solid
  colours.

## 2. Material palettes from the corpus

The solid colours and pairs Sierra used for each family of hue, with their share of that family's area. A `*`
marks a pair bitsplat cannot dither; its substitute is given. Build materials from these, in roughly these
proportions, and a scene picks up the period look by itself.

| Material | Typical units (share within the family) | In SierraKit |
| --- | --- | --- |
| Neutral: stone, shadow, metal, night | black 64%, dark grey 14%, light grey 10%, black/dark grey 8%, light grey/white 2%, light grey/dark grey 2% | `Ega.black.color`, `Sierra.mix(.black, .darkGrey)`, `Sierra.mix(.lightGrey, .darkGrey)` |
| Blue: sky, sea, distance, night | blue 37%, light blue 30%, black/blue 20%, blue/light blue 8%, blue/dark grey 3% | `Sierra.mix(.black, .blue)` for night sky and far silhouettes |
| Brown and yellow: earth, wood, sand, thatch | yellow/white 26%, brown 20%, black/brown* 15% (use brown/dark grey), brown/light grey 13%, light grey/yellow 11%, brown/dark grey 10%, yellow 3% | sand `Sierra.mix(.yellow, .white)`, tan `Sierra.mix(.brown, .lightGrey)`, khaki `Sierra.mix(.lightGrey, .yellow)` |
| Green: grass, foliage | green 26%, black/green* 24% (use green/dark grey), green/light green 23%, green/dark grey 13%, light green 11% | lit grass `Sierra.mix(.green, .lightGreen)`, shade `Sierra.mix(.green, .darkGrey)` |
| Cyan: water, glass, sci-fi | cyan 36%, light cyan 29%, light cyan/white 10%, cyan/light cyan 6%, black/cyan* 6% (use cyan/dark grey), cyan/dark grey 5%, cyan/light grey 5% | foam `Sierra.mix(.lightCyan, .white)` |
| Red: roofs, brick, fire, clothing | red 34%, black/red* 26% (use red/dark grey), light red 20%, red/light red 11%, red/dark grey 6% | brick `Sierra.mix(.red, .brown)`, `Sierra.mix(.brown, .lightRed)` |
| Magenta: dusk, magic, neon | magenta 31%, light magenta 29%, black/magenta* 23% (use blue/magenta), magenta/light magenta 9%, magenta/dark grey 5% | dusk sky `Sierra.mix(.magenta, .lightBlue)` |
| Between hues | red/brown 48% and brown/light red 36% of brown-and-red mixes; green/cyan 69% of green-and-cyan mixes; blue/magenta 50% of blue-and-magenta mixes | |

## 3. The sixteen colours

| Index | `Ega` case | Hex | Short name used below |
| --- | --- | --- | --- |
| 0 | `.black` | #000000 | blk |
| 1 | `.blue` | #0000AA | blu |
| 2 | `.green` | #00AA00 | grn |
| 3 | `.cyan` | #00AAAA | cyn |
| 4 | `.red` | #AA0000 | red |
| 5 | `.magenta` | #AA00AA | mag |
| 6 | `.brown` | #AA5500 | brn |
| 7 | `.lightGrey` | #AAAAAA | lgy |
| 8 | `.darkGrey` | #555555 | dgy |
| 9 | `.lightBlue` | #5555FF | lbl |
| 10 | `.lightGreen` | #55FF55 | lgn |
| 11 | `.lightCyan` | #55FFFF | lcy |
| 12 | `.lightRed` | #FF5555 | lrd |
| 13 | `.lightMagenta` | #FF55FF | lmg |
| 14 | `.yellow` | #FFFF55 | yel |
| 15 | `.white` | #FFFFFF | wht |

## 4. The pairs Sierra used most, and what bitsplat can do with each

Shares are of all painted area in 837 backgrounds (solid colours included, for scale). "Yes" means `Sierra.pair` has a colour for it in that `--palette-match` mode; otherwise `Sierra.mix` substitutes the pair shown.

| Pair | Share | perceptual | hue | `Sierra.mix(...)` gives instead |
| --- | --- | --- | --- | --- |
| blk/dgy | 3.44% | yes | yes |  |
| yel/wht | 3.12% | yes | yes |  |
| blk/blu | 2.54% | yes | yes |  |
| blk/grn | 2.27% | no | no | grn/dgy |
| grn/lgn | 2.12% | yes | yes |  |
| blk/brn | 1.79% | no | no | brn/dgy |
| brn/lgy | 1.55% | yes | yes |  |
| lgy/yel | 1.28% | yes | yes |  |
| grn/dgy | 1.22% | yes | yes |  |
| brn/dgy | 1.21% | yes | yes |  |
| blk/red | 1.14% | no | no | red/dgy |
| blu/lbl | 0.98% | yes | yes |  |
| lgy/wht | 0.97% | yes | yes |  |
| lgy/dgy | 0.94% | yes | yes |  |
| blk/mag | 0.79% | no | no | blu/mag |
| red/brn | 0.76% | yes | yes |  |
| grn/cyn | 0.66% | yes | yes |  |
| lcy/wht | 0.62% | yes | yes |  |
| brn/lrd | 0.57% | yes | yes |  |
| red/lrd | 0.48% | yes | yes |  |
| cyn/lcy | 0.39% | yes | yes |  |
| blk/cyn | 0.39% | no | no | cyn/dgy |
| blu/dgy | 0.38% | yes | yes |  |
| lbl/lcy | 0.34% | no | no | cyn/lcy |
| cyn/dgy | 0.32% | yes | yes |  |
| blu/mag | 0.31% | yes | yes |  |
| mag/lmg | 0.30% | yes | yes |  |
| cyn/lgy | 0.29% | yes | yes |  |
| mag/lbl | 0.27% | yes | yes |  |
| red/dgy | 0.25% | yes | yes |  |
| lrd/yel | 0.24% | no | no | lgy/yel |
| red/mag | 0.23% | yes | yes |  |
| grn/brn | 0.22% | yes | yes |  |
| blu/cyn | 0.21% | no | yes | cyn/dgy |

Pairs bitsplat can reproduce cover 74% of Sierra's dithered area. The gap is almost all **black mixed with a colour** (black + green, brown, red, magenta, cyan: Sierra's standard shadow tones): halfway between black and a colour, the nearest EGA entries are the colour's dark sibling or dark grey, never black. Use dark grey + the colour, or the solid dark sibling, or solid black, for those shadows.

## 5. Every pair bitsplat can reproduce

The authoring colour (display RGB from 0 to 1, as `SIMD3<Float>`) is what `Sierra.pair(a, b, match:)` returns. They were found by emulating bitsplat's matching and dithering (`matchPoint` in ShaderCommon.h, `styliseArt` in Shaders.metal) and checked on the GPU: each renders as an exact 50% checkerboard with `--no-lit --palette ega --dither 1 --dither-pattern checker`. A lit surface drifts away from its colour and can lose the pair, which is one reason the Sierra look renders unlit.

| Pair | `--palette-match perceptual` | `--palette-match hue` |
| --- | --- | --- |
| blk/blu | (0.000, 0.000, 0.250) | (0.000, 0.000, 0.250) |
| blk/dgy | (0.125, 0.111, 0.000) | (0.000, 0.139, 0.028) |
| blu/cyn | no | (0.000, 0.444, 0.722) |
| blu/mag | (0.375, 0.000, 0.597) | (0.222, 0.000, 0.389) |
| blu/dgy | (0.250, 0.153, 0.403) | (0.042, 0.208, 0.444) |
| blu/lbl | (0.056, 0.083, 0.958) | (0.111, 0.306, 0.889) |
| grn/cyn | (0.153, 0.653, 0.417) | (0.111, 0.569, 0.333) |
| grn/brn | (0.500, 0.514, 0.000) | (0.486, 0.500, 0.000) |
| grn/lgy | (0.708, 0.694, 0.000) | (0.500, 0.625, 0.319) |
| grn/dgy | (0.000, 0.458, 0.083) | (0.292, 0.403, 0.014) |
| grn/lgn | (0.125, 0.833, 0.056) | (0.097, 0.861, 0.361) |
| grn/lcy | no | (0.111, 0.903, 0.639) |
| grn/yel | no | (0.542, 0.611, 0.000) |
| cyn/brn | (0.472, 0.528, 0.333) | no |
| cyn/lgy | (0.431, 0.681, 0.778) | (0.444, 0.653, 0.639) |
| cyn/dgy | (0.000, 0.500, 0.486) | (0.000, 0.375, 0.264) |
| cyn/lbl | (0.000, 0.528, 0.847) | (0.347, 0.653, 0.986) |
| cyn/lgn | (0.111, 0.847, 0.583) | no |
| cyn/lcy | (0.000, 0.847, 0.750) | (0.194, 0.819, 0.917) |
| cyn/yel | no | (0.611, 0.847, 0.569) |
| red/mag | (0.597, 0.000, 0.375) | (0.444, 0.000, 0.292) |
| red/brn | (0.792, 0.194, 0.153) | (0.639, 0.264, 0.236) |
| red/dgy | (0.417, 0.153, 0.042) | (0.361, 0.042, 0.222) |
| red/lrd | (0.847, 0.014, 0.361) | (0.875, 0.292, 0.028) |
| mag/brn | (0.667, 0.347, 0.528) | no |
| mag/lgy | (0.653, 0.431, 0.681) | (0.806, 0.500, 0.750) |
| mag/dgy | (0.486, 0.278, 0.542) | (0.361, 0.139, 0.403) |
| mag/lbl | (0.556, 0.056, 0.931) | (0.458, 0.167, 0.750) |
| mag/lrd | (0.833, 0.236, 0.542) | (0.875, 0.319, 0.597) |
| mag/lmg | (0.847, 0.111, 0.847) | (1.000, 0.444, 0.792) |
| brn/lgy | (0.667, 0.528, 0.333) | (0.806, 0.597, 0.458) |
| brn/dgy | (0.444, 0.389, 0.111) | (0.333, 0.153, 0.042) |
| brn/lrd | (0.833, 0.458, 0.111) | (1.000, 0.611, 0.542) |
| brn/yel | no | (0.861, 0.653, 0.069) |
| brn/wht | no | (1.000, 0.792, 0.528) |
| lgy/dgy | (0.556, 0.444, 0.639) | (0.556, 0.458, 0.556) |
| lgy/lbl | (0.597, 0.486, 0.833) | (0.597, 0.611, 0.958) |
| lgy/lgn | (0.653, 0.806, 0.403) | no |
| lgy/lcy | (0.625, 0.833, 0.861) | (0.625, 0.875, 0.875) |
| lgy/lrd | (0.903, 0.542, 0.597) | (0.903, 0.542, 0.694) |
| lgy/lmg | (0.792, 0.583, 0.958) | (0.972, 0.681, 1.000) |
| lgy/yel | (0.958, 0.736, 0.278) | (0.639, 0.681, 0.361) |
| lgy/wht | (1.000, 0.750, 0.833) | (0.903, 0.778, 0.958) |
| dgy/lbl | (0.292, 0.375, 0.667) | (0.431, 0.333, 0.667) |
| lbl/lmg | (0.667, 0.458, 1.000) | no |
| lgn/lcy | (0.222, 0.944, 0.681) | (0.000, 1.000, 0.722) |
| lgn/yel | (0.792, 0.819, 0.042) | (0.764, 1.000, 0.000) |
| lcy/yel | (0.722, 0.986, 0.694) | (0.694, 1.000, 0.708) |
| lcy/wht | (0.778, 0.917, 0.875) | (0.722, 1.000, 1.000) |
| lrd/lmg | (1.000, 0.292, 0.667) | no |
| yel/wht | (0.944, 0.903, 0.653) | (1.000, 1.000, 0.708) |
