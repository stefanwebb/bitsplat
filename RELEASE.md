## New features

- **Moving objects on the art grid.** `--snap-objects` puts each rigid part a scene declares on the nearest whole art pixel, so that a thing drifting by less than a pixel a frame holds still and then moves a pixel all at once, where before the stairs of its shallow edges slid along every frame. Under a perspective camera its distance goes in steps too. A part stays where it was last put until it is three quarters of a step away, so it does not jump to and fro between two pixels. It works in the tile, deferred and triangle pipelines. See `docs/art/grid.mdx`.
- **Turning in steps.** `--snap-turns` turns each rigid part in steps of about one art pixel at its rim. A part that is on another, as the trireme's sail is on its ship, is carried by it, and only its turning on it is stepped.
- **The `S` key** in the window now goes round off, the camera, objects, and their turning.
- **For scene authors.** `BoundModel.rigidParts` lists a model's rigid parts: a set of bones, the bone whose motion is the part's own, a pivot, a radius, and the part it is on if any. The trireme declares its ship and its sail; no other scene does yet.

## Changed

- **The trireme's default picture.** Both options are on in the pixel-art preset, which every `--demo` starts in, and where `--pipeline deferred` and `--pipeline triangles` set up their look. The trireme is the one scene with parts declared, so it is the one picture that changes: the ship is drawn within a pixel of where it was, and rides its swell in steps. `--no-snap-objects --no-snap-turns` gives the old picture back, pixel for pixel. Other scenes' pictures are unchanged.

## Improvements

- **Steadiness, measured.** On the trireme's sail under a perspective camera held still, some pixel of the outline changed in 309 of 360 frames before, in 277 with `--snap-objects`, and in 41 with `--snap-turns` as well. Placing alone gains little there, since the sail is far from the ship's pivot and the ship's rolling moves it more than its rising does. The number of pixels that change is the same, about 120 a second: with both options they change together, about four times a second.

## Infrastructure / Documentation

- **Documentation.** A section on moving objects in the art grid page, and the two options, their `--no-` forms and the `S` key in the options reference and the README. The `thin-lines` show's picture is redrawn.
