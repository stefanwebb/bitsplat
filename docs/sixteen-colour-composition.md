# Composing a scene for sixteen colours

`docs/pixel-art-tips.md` covers the renderer's options. This is about the scene itself: what to build so that a 320x200, 16-colour picture looks painted rather than converted.

These principles come from one exercise: comparing the first version of `--show mire` with a hand-painted 16-colour adventure-game screen of a similar subject, then rebuilding `Scenes/Mire.swift` until the gap closed. They are judgements from looking at pictures, not measurements.

The short version: a painter of those screens decided the picture's values, colours and shapes first and fitted the subject to them. A lit 3D scene does the opposite unless the scene is built to force those decisions.

## Values first

- **Build the picture from three tones.** Dark in front, lit in the middle, dim behind. The middle is where the subject is; the other two exist to make it glow.
- **Give black a large share of the frame.** Foreground trees, rocks or an arch in solid black, covering a third or more of the picture, do more for a 16-colour image than any detail. Saturated colours only look bright next to something dark.
- **Make silhouettes black whatever the light.** Use `Sixteen.black` itself, not a dark mix: a mix is dithered, and a dithered silhouette has a ragged edge.
- **Close the top of the frame.** A canopy, a ceiling or an overhang leaves less empty sky and pushes the eye down to the subject.

## Few colours, one accent

- **Pick four or five of the sixteen and build nearly everything from them.** A hue and its dark sibling count as a pair (cyan and blue, light green and green). `mire` is black, blue, cyan and the two greens.
- **Allow one warm or contrasting accent, and keep it small.** A lantern, a hat, a figure's clothes. If the accent colour appears in a second place, it stops being an accent.
- **Count the subjects.** One figure and one secondary thing is enough. Each extra prop in its own colour (a red roof, pink blossom, a grey stone) is another place for the eye to stop.

## Dither only where colours meet

- **Fill large areas with exact palette colours.** A surface whose colour lies between two of the sixteen becomes a checkerboard over its whole area, which reads as texture or noise, not as a darker colour.
- **Reserve mixes for small transitions:** the edge of a pool of lamplight, a rounded form turning away from the light.
- **For a gradient across a large surface, use shapes instead.** Water that darkens with distance is drawn as streaks of the near colour thinning out into the far colour, not as a mixed band between them. (With `--palette-match hue` a cyan-blue mix did not dither at all; it matched to plain blue.)

## Depth

- **Change colour with distance.** Near water cyan, far water blue; near islets light green, far ones dark green on a black bank. The same colour from the front edge to the horizon looks like a flat backdrop.
- **Let the far distance merge.** A sky and far water of the same blue, separated only by a black shoreline, reads as mist and costs no colours.
- **Overlap things.** Forms that cross in front of one another, such as a bough across the sky or moss across a far bank, state depth more clearly than size does.

## Grounding

- **Give everything that stands on a surface a dark edge where it meets it.** An islet gets a dark-green bank on the near side and a blue shadow on the water beyond that, each a flat patch reaching a little farther towards the viewer than the layer above. Without them it looks like a sticker.
- **Give floating and standing things a shadow patch too:** a boat, a rock, a figure's feet.
- **Give rounded forms an underside in the dark sibling,** built into the model rather than left to the light, so it is there from any sun angle.

## Shapes

- **No two alike.** Vary every repeated element in width, length, lean and count, and now and then make one much larger: moss strands, reeds, islets, boughs.
- **Break outlines.** An islet's shore from a few sine terms of different frequency, a bough that wanders off the straight line between its ends, a trunk that leans. Clean ellipses and straight tapered tubes give away the generator.
- **Clump, don't scatter.** Reeds in two or three stands on one shore and lily pads in drifts look placed. The same number spread evenly looks procedural.
- **Break the symmetry of a frame.** Two framing trees should differ in distance, girth and how far their boughs reach.

## Working method

- **Look at the picture after every change,** at the size it will be shown. Most of the faults above are invisible in the code and obvious in the image.
- **Compare against a painted reference by value and colour count,** not by subject: how much of it is black, how many colours carry it, where the dither is.
- **Put the look options after the scene on the command line.** A demo now starts in the pixel-art preset with an orthographic camera when `--demo` is read, so a palette or `--perspective` given before it is reset.
- **Cover silhouettes and far surfaces coarsely** (`mesh.grain` of 2 to 8). Flat black needs no fine cover, and a stage-sized scene is close to the splat limit.
