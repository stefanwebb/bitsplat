# Splat Viewer

A minimal Gaussian splat renderer for macOS, written in Swift directly against Metal.
It loads a `.ply`, `.splat` or `.spz` model and renders it with a tile-based compute rasteriser. (The earlier instanced-quad renderer is at the `simple-renderer` tag and in the commits before the tile renderer.)

## Run

Requires macOS 13+ and Xcode with the Metal toolchain installed (`xcodebuild -downloadComponent MetalToolchain`), which compiles the shader at build time.

```sh
swift run -c release SplatViewer Samples/toadstool.ply
```

With no argument the app opens a file picker, starting in `Models/pixel-dino-splats/` when run from the project folder. A path that does not exist is reported in the terminal and no window opens. You can also drop a file on the window or use File > Open (Cmd+O).

| Input | Action |
| --- | --- |
| Drag | Orbit |
| Shift+drag or right-drag | Pan |
| Scroll or pinch | Zoom |
| `R` | Reset the view |
| `F` | Flip the model (for files that load upside down) |
| `/` | Show or hide the camera's view in the readout, as the options that bring it back (`--yaw`, `--pitch`, `--zoom`, `--target` once it has been panned, and `--turned` once the model has been turned with `P`, which the camera does not see); it follows the camera, and is printed in the terminal when shown |
| `Cmd+C` or `?` | Copy those options to the clipboard (Edit > Copy Camera View) |

The frame rate, the number of splats in the model and how many of them reach the screen are shown in the top-left corner. The view redraws every display refresh, so the figure tops out at the display's refresh rate.

Render a PNG without opening a window:

```sh
swift run -c release SplatViewer Samples/toadstool.spz --snapshot out.png --size 960x720
swift run -c release SplatViewer Samples/toadstool.ply --verify-sort   # check the GPU culling, depth sort and tile lists
swift run -c release SplatViewer Samples/toadstool.ply --benchmark     # GPU frame times at several zoom levels
swift run -c release SplatViewer Samples/toadstool.ply --sort-error    # how far out of depth order splats are blended
swift run -c release SplatViewer Samples/toadstool.ply --shimmer --pixel-size 4 --hard-edges   # how much a slow pan makes the picture crawl
swift run -c release SplatViewer Samples/toadstool.ply --flicker --pixel-size 4 --hard-edges --palette model   # pixels that flip colour and flip back in a slow turn
swift run -c release SplatViewer Samples/toadstool.ply --snapshot out.png --orbit 6   # turn the camera into the view over 6 frames first
swift run -c release SplatViewer --demo fox --yaw 1.2 --pitch 0.1 --zoom 0.5 --target 0.4,0.9,0   # a view found in the window with / and ?
```

## Render options

Features can be switched on and off. On the command line they work with `--snapshot`, `--benchmark` and `--verify-sort` as well as the window; in the window, press `H` to list them with their keys.

| Option | Key | Default | Effect |
| --- | --- | --- | --- |
| `--no-compensation` | `1` | on | Opacity compensation: every footprint is widened by a small low-pass filter so sub-pixel splats are still sampled, and its opacity is scaled down to match, so distant models do not get brighter and fatter (the 2D filter of Mip-Splatting). |
| `--filter V` | `[` `]` | 0.3 | Variance of that filter in square pixels. 0.1 is crisper, 0.3 steadier in motion. |
| `--no-tile-test` | `2` | on | Exact tile test: a splat is listed only in tiles its ellipse reaches, not every tile its bounding box touches. Same image, shorter lists. The GPU applies it only when splats average 8 or more tile entries, below which it costs more than it saves. |
| `--no-opacity-cutoff` | `3` | on | Opacity-aware cut-off: a faint splat's footprint ends where its alpha falls below 1/255, the least an 8-bit image can show, so it covers fewer pixels and tiles. Splats fainter than 1/255 everywhere are culled. |
| `--cutoff R2` | `-` `=` | 4 | The r² at which every footprint ends at the latest. 4 cuts an opaque splat where its alpha is still 4.7/255; 5.54 cuts it at 1/255, for softer edges at 38% more area. |
| `--lit`, `--no-lit` | `L` | off | Lighting (on with `--pixel-art`): shade each splat by its normal with one directional light. Only meaningful for models made of flat, surface-aligned splats. |
| `--ambient LEVEL` | `,` `.` | 0.35 | With lighting, the share of light reaching surfaces that face away from the light: 0 leaves shadows black, 1 removes shading. |
| `--light-backdrop` | `8` | off | A lighter background, so that a model's dark parts stand out from it. |
| `--no-sky` | `8` | sky | A demo can name a sky colour of its own (`DemoModel.sky`; the trireme does), which then replaces the backdrop. `--no-sky` shows the ordinary backdrop instead; in the window `8` steps through sky, dark and light. |
| `--view color\|depth\|normals\|sortError` | `V` | color | Show the depth or the normal of the surface each pixel shows instead of the colours, or highlight pixels where splats were blended out of depth order (red from 0.01% of the scene's depth range, to white at 1%). |
| `--window` | `W` | off | Reorder window: each pixel holds back four splats and blends them in the exact order its own ray meets them, instead of in order of their centres. This cuts depth-order error 4 to 10 times and with it the popping of overlapping splats as the camera turns, but roughly doubles rasterising time, and on curved surfaces of flat splats it turns soft colour boundaries into the hard lines where neighbouring splats' planes cross. |
| `--depth-bits 16\|24` | `B` | 16 | Width of the depth sort's key. 24 takes a third sorting pass (about 1 ms on 3 million splats) and removes the frame-to-frame flicker between splats too close in depth for 16 bits to separate. |
| `--radial-sort` | | off | Sort by distance from the camera instead of depth along its axis. Distance does not change as the camera turns in place, so splats keep their order then. |
| `--stable-order S` | | off | Stable order: depths are put in slabs S of the depth range thick, and within a slab every splat has a fixed place of its own, from a hash of which splat it is. Splats lying in one plane (overlapping decals, layers of a pane) keep one order however the camera turns, rather than the order of their centres, which flips as it turns; they change places only as one crosses into the next slab. Because those crossings happen at different moments for neighbours, it adds flicker on ordinary models: on the test scenes a slow turn changed more pixels with it than without (0.38% against 0.22% flipping straight back at S = 0.01), so it is only for coplanar layers. |
| `--ray-space` | | off | Evaluate each splat as a 3D Gaussian at its densest along the pixel's own ray (c·Pc − (d·Pc)²/d·Pd, with P the inverse covariance in view space), instead of as the ellipse it projects to. The ellipse is a linear approximation that stretches splats near the edge of a wide view and blurs ones seen edge-on; along the ray it is exact, and for a flat splat it is the point where the ray meets the splat's plane. A small 3D low-pass filter, the size of the screen one at the splat's depth, keeps thin splats sampled. Costs more per blended splat. |
| `--no-sh` | | on | Spherical harmonics: a model file's higher bands (degrees 1 to 3, from a PLY's `f_rest_*` or an SPZ's coefficients) are added to each splat's colour for the direction the camera sees it from, so colour can change with the view as it did in training. `--no-sh` draws the base colour only. Coarser levels of detail have none. |
| `--motion KIND`, `--motion-amount A`, `--motion-speed S` | | none, 0.05, 1 | Procedural motion by the scene's clock, worked out for every splat in the cull pass: `twinkle` and `shimmer` (opacity or brightness flickering, each splat in its own phase), `glow` (a slow pulse), `bob`, `fall` and `rise` (round and round through the model's height, each at its own speed: snow, sparks, bubbles), `orbit` (round the model's upright axis, the splats' axes turning with them), `swell`, `writhe`, `wind` (bending more the higher up, in gusts), `flutter` and `flap`. A is a share of the model's radius. In the window the clock runs while `A` has animation on, for any model. |
| `--detail-tiles S` | | off | Detail tiles: a 4 x 4 tile of marks laid on every splat along its own axes, spanning its disc, so that a surface of splats a few pixels across gets texture of its own. There are eight tiles (brick courses, dots, stripes, checks, speckle, grain, scales and hatching), picked by each splat's colour so that a material keeps one; a mark lightens or darkens the splat by S. |
| `--min-splat-pixels P` | | off | Splats whose longer axis is less than P pixels on screen (art pixels on the art grid) fade out, and are dropped below half of it, rather than sparkling as they come and go. For clouds of splats; a mesh-bound surface would open up. |
| `--no-instance-culling` | `4` | on | Instance culling: an instance whose bounding sphere is wholly outside the view is skipped before any of its splats are looked at. Same image. |
| `--no-backface-culling` | `5` | on | Back-face culling: on mesh-bound models that are closed surfaces, splats facing away from the camera are skipped. Models loaded from files are unaffected, because which way their splats' normals point is not defined. |
| `--occlusion-culling` | `6` | off | Occlusion culling: the rasteriser records, per 16-pixel block, the depth by which the frame was opaque there, and the next frame drops splats that lie behind it. About 6% faster on the galaxy at the benchmark's turning speed, more when the camera moves slowly; now and then a faint splat uncovered by the camera's movement is missing for one frame. |
| `--flat-normals` | `N` | smooth | Smooth normals: on mesh-bound models each splat faces the way the surface does at its own spot, blended from its triangle's three corners. With `--flat-normals` every splat takes its triangle's one normal, and lighting shows the mesh as facets. |
| `--no-sheen` | `;` | on | Sheen: surfaces a model marks as water (`mesh.sheen`; the trireme's sea) are paler where they lean towards the light, mirror the backdrop at glancing angles and glint in the light, and fine ripples computed in the shader cross them, moving with the scene's animation. Works with lighting on or off. |
| `--no-lod`, `--lod-pixels P` | `7` | on, 3 | Level of detail: a mesh-bound model carries several lattices of splats at doubling spacings, and each instance is drawn with the coarsest one whose splats are still at most P pixels apart at its nearest point. Models loaded from files get coarser levels at load, by merging the splats in each cell of a grid, and a level is used once its cells are about a pixel across. The threshold is in art-grid pixels, so a larger `--pixel-size` brings coarser levels in sooner. |

Each splat stands for a small piece of surface: its normal is its thinnest axis, and a plane through its centre gives its exact depth at every pixel it covers. The surface a pixel shows is the splat that carries it past half opacity. `Renderer.draw` can fill a `GBuffer` (view-space depth and normal textures) alongside the image, for an engine to light, shadow or composite with; `--verify-gbuffer` checks that output.

## Lighting

Lamps besides the sun, shadows and materials light each splat in the cull pass. Positions and sizes are in units of the scene's radius from its centre, so the same lamp suits any model; any number can be given.

| Option | Effect |
| --- | --- |
| `--lamp X,Y,Z[,R,G,B[,RANGE]]` | A point lamp, warm white unless a colour is given, fading out smoothly by RANGE (default 2.5). |
| `--spot X,Y,Z,TX,TY,TZ,ANGLE[,COOKIE]` | A spot lamp aimed at a point, with a half-angle in degrees and a soft edge. A cookie (`bars`, `leaves`, `dots` or `window`) is a pattern it throws, as if shone through a cut-out. |
| `--area X,Y,Z,W,H[,R,G,B]` | A rectangular area lamp W by H, facing the scene's centre: it lights each point from the nearest point of its rectangle, which softens its fall-off as a real panel's, and only from its front. |
| `--sun S`, `--sun-color R,G,B` | The sun's strength with lighting on: 1 by day, 0 for a night lit only by the ambient level and the lamps; and the colour of its light, white unless given (a pale blue makes it a moon). |
| `--sun-position AZ,EL`, `--day-length SECONDS` | Where the sun is, by azimuth (degrees round from +z towards +x) and elevation. With a day length the sun travels its track by the clock: rising, crossing the sky as high as the elevation allows, setting, and a night below the horizon. Shading, shadows, highlights, clouds and the sky all follow it; a low sun is orange and reddens the horizon, and the sky darkens to night when it has set. |
| `--shadows` | Shadows from the sun. Every splat that is mostly opaque is stamped into a 1024 x 1024 depth map seen from the sun (orthographic, covering the scene, each texel keeping the nearest depth by an atomic minimum), and each splat looks itself up in it over 3 x 3 texels for a soft edge, a little way out along its normal so that slopes do not shadow themselves. Casters out of view still cast. |
| `--subsurface S[,DEPTH]` | Subsurface scattering: sunlight that has come through a thin part from behind lights it, wrapped round its shadow side, as it lights leaves, ears and wax. How much lies in front comes from the same depth map; the light fades to a third through DEPTH of the scene's radius (default 0.1). |
| `--bounce S` | Bounce light: a 4 x 4 x 4 grid of probes over the scene, each gathering the light arriving from every direction as second-order spherical harmonics, from a sample of up to 65,536 splats (each a small patch giving off its colour, lit by the sun from its side, at the solid angle it subtends). Every splat adds the probes' irradiance for its normal, interpolated between the eight around it, times its colour and S: soft fill light coloured by the surroundings, green under trees, warm off brick. Nothing blocks it, so it is not exact. |
| `--specular S`, `--roughness R`, `--metallic M`, `--clearcoat C`, `--anisotropy A` | Physically based highlights from the sun and every lamp, by GGX microfacets (Trowbridge-Reitz distribution, Smith-Schlick shadowing, Schlick Fresnel), with what the surface mirrors of the backdrop added by Fresnel's law. Metals take their highlights' colour from the surface and lose their diffuse light; a clear coat adds a second, sharp lobe; anisotropy stretches highlights across or along each splat's longer axis, as on brushed metal or hair. Defaults: off, 0.5, 0, 0, 0. |
| `--rim S[,R,G,B]` | Facing colour: towards the rim, where a surface turns away from the camera, it takes on another colour (white unless given), by up to S, as velvet or a backlit edge does. |

Lamps add their light to a splat's own colour. With colour ramps, lamps and highlights step its shade up the ramp instead, never tinting it, as lamps light a palette picture.

## Pixel-art look

A second set of options turns the render into pixel art. The quickest way to see it:

```sh
swift run -c release SplatViewer Models/pixel-dino-splats/trex-moss.ply --pixel-art
swift run -c release SplatViewer --demo anemone --pixel-art --ramps
```
 Each is separate, so their effects can be compared; in the window `H` lists their keys.

| Option | Key | Default | Effect |
| --- | --- | --- | --- |
| `--pixel-art` | `0` | off | A preset that goes well together: pixel size 4, hard edges, top-k blending of the nearest 3 surfaces, the `u7` palette, snapping and hysteresis, with lighting (`--lit`) turned on and ambient light at 0.85 (unless an ambient level was already asked for, by `--ambient` before it or by the scene: a scene lit by lamps keeps its dark). Winner takes all and the depth test are on underneath, so turning top-k off with `I` leaves one depth-tested winner per pixel. Options given after it adjust it, e.g. `--palette model`, `--outlines`, `--no-lit` or `--ambient 0.35`. |
| `--pixel-size N` | `Z` `X` | 1 | Art grid: the scene is drawn on a grid N times coarser than the window and enlarged without smoothing. Rasterising work falls with the square of N. |
| `--pixels-across N` | `K` | off | Ties the pixels to the model instead of the screen: the scene is always N art pixels across, however near the camera is, so zooming in makes its pixels bigger instead of giving it more of them, as with a sprite. `K` in the window turns it on at whatever the scene has at that moment, and `Z` `X` then make it finer or coarser. Zooming in gets cheaper, since the grid has fewer pixels. |
| `--hard-edges` | `E` | off | Each splat is a flat disc with a crisp rim instead of a soft blob, at full opacity however small it is. Splats cover less and pixels turn opaque sooner, so it is also faster. |
| `--coverage-edges` | | off | Hard-edged splats whose alpha ramps smoothly from where the Gaussian is a sixth of its height to where it is a quarter, rather than ending at a crisp rim: surfaces stay hard-edged, with less aliasing along each splat's rim. |
| `--winner-takes-all` | `T` | off | No blending: the nearest splat that is at least half opaque and whose disc covers the pixel is the pixel's colour, whole. Every pixel then comes straight from one splat, so an image has only the model's own few colours. For opaque models; anything translucent disappears. |
| `--depth-test` | `J` | off | With winner takes all, the winner is the splat whose surface is nearest along the pixel's own ray, not the one whose centre is nearest. Where large splats overlap, centre order changes as the camera turns and whole discs appear and vanish; by the ray, the boundary between two splats stays where they cross. Costs up to twice the raster time on dense models, and makes fine boundaries shimmer a little more. Top-k blending replaces it while that is on. |
| `--top-k N` | `I` | off | Top-k blending, N from 2 to 4 (0 turns it off, for use after `--pixel-art`): each pixel blends only its N nearest surfaces, ordered along the pixel's own ray, in place of both ordinary blending and winner takes all. Overlapping splats no longer swap places as the camera turns, and where two cross, one fades into the other. Soft models come out crisper, because the long tail of faint splats behind is dropped. Works with or without the pixel-art options; without them it costs two to three times the raster time. |
| `--square-splats` | `Q` | off | Each splat is a rectangle along its own axes instead of an ellipse, as wide as the ellipse was; a round splat becomes a square that is square to the screen. Close up this gives angular facets in place of round blobs. It applies to every splat, and costs about 10% more because footprints are larger. |
| `--splat-shape circle\|square\|diamond\|hexagon\|triangle\|star\|cross` | `Q` | circle | The outline every splat is drawn with, laid along the splat's own axes and as wide as its ellipse: each shape is a gauge function, so soft splats fade out across it as an ellipse does. `--square-splats` is `square`; `Q` toggles between circle and square. Shapes reach out to 1.4 times the ellipse, so footprints are larger. |
| `--ramps` | `M` | off | Colour ramps: the model's colours are reduced to `--ramp-colors N` base colours (default 8), each with `--ramp-steps N` shades from dark to light (default 4), and every splat is drawn in a shade of its base colour's ramp. With `--lit` the light picks the shade, which gives flat bands of shading that follow the light; without, it is the shade nearest the splat's own colour. |
| `--hue-shift DEGREES` | `U` | 20 | Hue shift along each ramp: shades below the base colour turn towards blue-violet and those above towards yellow, by up to this many degrees at the ramp's ends, instead of only getting darker and lighter. Greys pick up a slight tint. 0 for none. Only with `--ramps`. |
| `--snap` | `S` | off | Snap to the grid: the picture is drawn with the scene's centre pinned to a whole art pixel, so panning moves it by whole pixels instead of making every edge crawl, and the enlarged image is slid by the leftover part of a pixel so that movement on screen stays smooth. It works with the perspective camera; turning the camera still re-samples the picture. |
| `--snap-splats` | | off | Put every splat's centre on the centre of the art pixel it falls in, so that small splats cover whole pixels in fixed patterns instead of shifting by fractions of one. |
| `--outlines`, `--creases` | `O` | off | Outlines one art pixel wide, found from each art pixel's depth and normal: along silhouettes and wherever a nearer surface stands in front of a farther one, drawn on the nearer surface in a much darker shade of its own colour. `--creases` also marks where a surface turns sharply, in a slightly darker shade; that suits smooth forms and is busy on grass. |
| `--part-lines` | | off | Part lines: where the surface folds or steps, found from the second difference of depth along x and y (which is nothing on any plane, a floor running away from the camera included), a line one art pixel wide, lighter on the side facing up and left and darker on the other, as pixel artists draw the joins between parts. |
| `--palette NAME` | `C` | none | Palette: every pixel becomes the nearest colour (in OKLab) of a small palette. `model` fits one to the colours that will be drawn: the model's own, or with lighting or ramps on, their lit and shaded versions (`--palette-size N`, default 16, including the background); `pico8`, `sweetie16`, `gameboy`, `ega` (the 16 colours of the EGA), `ega64` (all 64 colours an EGA card can show: four levels each of red, green and blue) `vga` (the 256-colour default of VGA mode 13h) and `u7` (the 256 colours of Ultima VII by day) are fixed. A palette that is a single ramp, like `gameboy`, is matched by lightness alone. |
| `--mood NAME` | `9` | day | Palette mood: `twilight`, `night`, `rain` or `snow` shift the palette's colours, as 256-colour games such as Ultima VII did for time of day and weather. Pixels are still matched against the daytime palette and only the colour each entry shows changes, so nothing in the picture moves or re-dithers. Needs a palette; works with any, and the background shifts with it. The `u7` palette does not shift by rule: its moods are the game's own palettes for dusk, night, overcast (`rain`) and fog (`snow`), looked up entry for entry. In the window a change of mood fades in over 1.2 seconds (`Renderer.moodFade`); a snapshot shows it at once. |
| `--palette-match perceptual\|rgb\|brightness\|chroma\|hue` | | perceptual | How closeness to a palette colour is measured, for the nearest entry and for how far a colour lies between two when dithering: in OKLab (`perceptual`), in rgb weighted 0.30, 0.55, 0.15 (`rgb`), by lightness alone (`brightness`, which maps a model onto any palette as a ramp of tones), by lightness and colourfulness whatever the hue (`chroma`), or with hue counting for more than lightness (`hue`). |
| `--cycle START,LENGTH[,RATE]` | | off | Palette cycling: LENGTH entries from START (in the palette's order, from 0; the startup line lists it) show each other's colours in turn, RATE steps a second (default 8), as 256-colour games animated water, fire and lights. Pixels keep the entries they matched, so nothing re-dithers; only the colours move. In the window it runs with the clock (`A`). |
| `--dither A` | `D` | 0.5 | Ordered dithering, 0 to 1: a colour between its two nearest palette entries becomes a 4 x 4 pattern of both. Lower values mix only colours near the midpoint; 0 turns it off. |
| `--error-diffusion` | | off | Floyd-Steinberg error diffusion to the palette in place of a pattern: each pixel takes its nearest entry and passes what that got wrong to the pixels not yet done (7/16 right, 3, 5 and 1/16 below). It runs on the GPU as a wavefront: one thread per row, each two pixels behind the row above, with a barrier between steps, in bands of as many rows as a thread group holds. |
| `--dither-pattern bayer\|blue\|checker\|diagonal\|halftone\|engraving\|stipple` | | bayer | The pattern dithering thresholds by: the 4 x 4 ordered pattern; a 64 x 64 tile of blue noise (evenly spread dots with no grid or cross-hatching in them), made on the GPU at start-up by void-and-cluster; a checkerboard; diagonal lines that thicken with the tone; a halftone screen at 45 degrees, whose dots grow from the middle of each cell as in print; engraving, parallel lines that thicken with the tone and turn to run across each surface's form, from its normal; or stipple, blue noise in clusters of two by two that read as dots of ink. |
| `--dither-space screen\|world\|object\|view` | | screen | What the pattern is fixed to. `screen` lays it out from the scene's anchor. `world` and `object` fix it to a lattice in the world or in each object (which then carries its pattern as it moves), folded onto the 2D pattern so that neighbouring cells differ; `view` lays it on a plane facing the camera that turns only in steps of 45 degrees. Fixed to the scene, the pattern stays on surfaces as the camera moves instead of the surfaces sliding through it. The lattice's cell is an art pixel at the scene's distance, rounded to a power of two, and the pattern fades out where an art pixel laid on the surface is more than a cell across (far off, or seen edge-on), where it would only alias. |
| `--hysteresis` | `Y` | off | Palette hysteresis: a pixel keeps the palette colour that bit of the scene had last frame while it is still nearly as close as the nearest, so pixels on the boundary between two colours do not flip back and forth as the picture moves. It follows the scene across pans when `--snap` is on. |
| `--surface-history` | | off | Surface history: each pixel looks for its own bit of surface in the last frame, carrying its point in the scene back through the camera's and its object's movement, and keeps the palette colour it had there while that is still nearly as close as the nearest. It counts only where the same instance was there at the same depth (the rasteriser records which splat of which instance each art pixel shows, and how deep), so what the camera's movement uncovers starts afresh. Unlike `--hysteresis`, it follows turns and moving objects, not only pans. |
| `--fill-holes` | | off | Fill pinholes: an art pixel that shows nothing, or something well behind both of two opposite neighbours lying on one surface, is a gap between splats rather than a view through the model, and takes the colour, depth and normal of the nearer neighbour. |
| `--clean-pixels` | | off | Clean up stray pixels: before the palette, a lone art pixel clearly unlike all four of its neighbours (by 0.08 in OKLab), three or more of which look alike, takes their colour. Dither patterns are made afterwards, so their dots are left alone. |
| `--supersample` | | off | Draw the scene at twice the art grid's resolution and resolve each art pixel from its 2 x 2 samples. Inside a surface the four are averaged, and the palette and dithering work on that as usual. At an edge, with a palette, the covered samples vote: each takes its nearest palette entry and the most common wins, so an edge pixel gets a colour the surface really has rather than a blend that matches some unrelated entry. Three covered samples give the winner, two an ink tone (the winner darkened and drawn towards the background, as edges are anti-aliased by hand), one the background. Without a palette it is plain 4x supersampling. Rasterising costs about four times as much. |

## Effects

Effects that work on the drawn image with its depth and normal. They put the image through the art grid (at pixel size 1 if nothing asks for more) and run before the palette, so whatever they add is matched to it and dithered like the rest.

| Option | Default | Effect |
| --- | --- | --- |
| `--sky`, `--sky-colors ZR,ZG,ZB,HR,HG,HB`, `--sky-bands N`, `--sun-disc DEGREES` | off, blue, 0, 0.6 | A procedural sky wherever the scene leaves the background showing (the rasteriser records how much of each pixel its splats cover, so a fringe shows the sky through it in proportion): a gradient from the horizon up to the zenith and down to the ground, optionally in N flat bands for a pixel-art sky, with a sun disc and a glow round it towards the sun. `--sky-ground R,G,B` sets the colour below the horizon. With it on, surfaces with highlights and water with a sheen mirror the sky instead of the plain backdrop. |
| `--clouds C`, `--cloud-scale S`, `--cloud-shadows S` | 0, 1, 0.6 | Clouds covering C of the sky, on a plane high over the scene, drifting with the clock: a few octaves of value noise. They cast shadows: the sunlight reaching each splat is traced up to the cloud plane, and dimmed by up to S where there is cloud. |
| `--horizon-bands N` | 0 | Up to four bands of land round the horizon, each a silhouette on a cylinder round the scene (mountains far off, then hills, then a line of trees), hazier the farther they are. Each ray meets each cylinder at its own place, so nearer bands slide past farther ones as the camera moves; the rings widen to stay beyond the camera however far out it is. |
| `--smooth-sky` | off | Mixed resolution: the sky is drawn at the screen's own resolution behind the art grid. Wherever an art pixel shows only background, nothing of the scene covering any of it, each screen pixel shows the sky along its own ray, smooth, while the scene stays in art pixels. |
| `--fog D`, `--fog-falloff H`, `--fog-base Y`, `--fog-bands N`, `--fog-color R,G,B` | off, 0.5, the scene's foot, 0, horizon | Exponential height fog: density D per scene radius at and below height Y in the world (the bottom of the scene's bounds unless given), thinning to a third over H radii of height, integrated exactly along each ray. It lies over the scene's water and goes on into the distance where a pixel shows no surface, so mist does not stop at the model's edge. It is the sky's horizon colour (or the backdrop's) unless given. N flat bands quantise it, for the stepped fog of a pixel-art scene. Lamps glow in it: the light each point lamp scatters towards the camera along every ray, integrated in closed form from the inverse square of its distance, gives each lamp a halo in the mist. |
| `--sunbeams S` | off | Sunlight scattered by the haze towards the camera: 24 steps along each pixel's ray through the sun's shadow map (made for this even without `--shadows`), so that shadows cast shafts through it (only within the scene's bounds, the map's extent: haze beyond would be an even glow with nothing to shape it), weighted by a Henyey-Greenstein phase function that leans forwards, brightest looking towards the sun. |
| `--water H`, `--water-clarity C`, `--water-foam F` | off, 0.5, 0.04 | A plane of water H scene radii above the scene's foot. Wherever a pixel's ray meets it before the surface it shows, the pixel shows water: what lies under it, absorbed with distance (Beer-Lambert, red first, so that the deep goes blue-green and blue carries C radii), bent by the ripples as a shift of whole art pixels and with caustics on the bottom; and what it mirrors, found by marching the reflected ray through the depth buffer, or the sky where that finds nothing; mixed by Fresnel's law, with a glint of the sun. Foam breaks where it is shallower than F radii over a surface. Ripples move with the clock and flatten with distance. |
| `--glass-below A` | off | Glass: splats less opaque than A are not blended. The rasteriser gathers, per pixel, their mean colour and their summed opacity, a measure of how thick the glass is there; then the view of what lies behind is bent by the slope of that thickness (thick in the middle of a bottle, thin at its rim, as a lens bends it), tinted the more the thicker it is, and its rims catch the light. Glass casts no shadow; it stains sunlight instead, through a glass map made alongside the shadow map (the nearest glass's depth and colour packed into one word per texel, so one atomic minimum keeps both): with `--shadows`, surfaces the sun reaches through a coloured window are lit in its colour, and `--sunbeams` behind it are coloured too. |
| `--bloom S`, `--bloom-threshold T`, `--bloom-radius R`, `--halation S` | off, 0.75, 6, off | Bloom: colours brighter than T spill light round themselves. The bright part is taken out, blurred by two passes of a 13-tap Gaussian over R art pixels, and added back at S; with a palette the glow is matched and dithered like everything else, which gives pixel-art halos. Halation adds a redder share of the same blur, film's glow round bright edges. |
| `--grade NAME`, `--exposure E`, `--temperature T`, `--tint T`, `--contrast C`, `--saturation S`, `--lift R,G,B`, `--gamma R,G,B`, `--gain R,G,B` | none | Colour grading, before the palette: exposure (in stops) and white balance on the light, then contrast, saturation and lift, gamma and gain per channel. `--grade` names a stack of these: `warm`, `cool`, `faded`, `noir`, `vivid`, `sepia` or `dusk`; options after it adjust it. |
| `--curve [r\|g\|b:]X,Y,X,Y...` | none | A tone curve through 2 to 8 points, on all channels or on one, smooth without overshooting (monotone cubic interpolation), worked out per pixel in the shader. |
| `--lut FILE.cube`, `--lut-mix M` | none, 1 | A 3D look-up table from a .cube file (as Resolve and Photoshop write them), sampled trilinearly as a 3D texture on the GPU, mixed in by M. |
| `--ao S`, `--ao-radius R` | off, 3 | Screen-space ambient occlusion: eight depth samples on a ring R art pixels across, turned by a different amount at every pixel; a sample nearer than the pixel and in front of its surface darkens it, by up to S, less the farther in front it is, so a wall well in front casts no dark halo. |
| `--contact-shadows S`, `--contact-reach R` | off, 0.05 | Contact shadows: from each pixel's surface, sixteen steps towards the sun through the depth buffer, out to R of the pixel's depth; where the march passes behind a nearer surface (not so far behind that it must be a separate object well in front), the pixel darkens by up to S, less the farther along. These are the small dark contacts where things touch, finer than the shadow map shows. |

After the palette, on the finished art pixels:

| Option | Default | Effect |
| --- | --- | --- |
| `--chromatic S` | off | Chromatic aberration: red and blue pulled apart, outwards from the centre, by whole art pixels. |
| `--glitch S` | off | Block glitches: bands of the picture knocked sideways, a different few every tenth of a second; S is how many. |
| `--pixel-sort T` | off | Pixel sorting: in every row, each run of pixels brighter than T is sorted by brightness, which smears bright areas into streaks. An odd-even transposition sort per row, in which neighbours swap only within a run; rows up to 1024 art pixels. |
| `--letterbox ASPECT`, `--fade A[,R,G,B]` | off | Letterbox bars bringing the picture to an aspect ratio (2.35, say), and a fade by A towards a colour (black unless given). |
| `--ascii CELL` | off | The picture as text, in place of enlarging the art grid: the screen is divided into character cells CELL screen pixels across, and each shows the glyph (of seventeen, from space to a full block) whose four quarters best match the brightness of the cell's quarters, in the cell's own colour on black. |
| `--step-fps N` | smooth | Animation stepped to N frames a second, as hand-drawn animation is: the clock that poses models and moves clouds, water, motion and palette cycles holds each step, while the camera still moves smoothly. |
| `--simulate-vision protan\|deutan\|tritan`, `--repair-vision protan\|deutan\|tritan` | none | Colour-vision deficiencies. Simulation, on the finished pixels, shows the picture as a viewer with protanopia, deuteranopia or tritanopia sees it (Machado, Oliveira and Fernandes's matrices at full severity, in linear rgb). Repair, before the palette, moves what such a viewer would lose into channels they can see (daltonisation: red-green differences into blue and lightness, blue-yellow into red and green), so colours that would look alike stay apart. |

## Shows

A show is a built-in scene with the options that bring out one group of features, and a camera to see them from. `--show NAME` stands for its arguments, so anything given after it adjusts it, and it works wherever a model does (`--snapshot`, `--record`, the window). `--shows` lists them with what each is for. In the window, Tab steps to the next show and Shift+Tab to the one before, printing the options it stands for.

```sh
swift run -c release SplatViewer --show chapel
swift run -c release SplatViewer --show lake --snapshot lake.png --size 1280x960
swift run -c release SplatViewer --show day --record day.mp4 --seconds 40 --turn 0
swift run -c release SplatViewer --shows
```

Several only come alive in motion: `day` (the sun's track), `wind`, `stars`, `cycling`, `lake` and `glitch` run by the clock, and `blue-noise`, `opal` and `clean-edges` show what they are for when the camera turns.

| | | |
| --- | --- | --- |
| ![blue-noise](docs/shows/blue-noise.png)<br>**`blue-noise`** Blue-noise dithering fixed to the object: the pattern turns with the fox | ![engraving](docs/shows/engraving.png)<br>**`engraving`** Four tones, matched by brightness, in engraved lines that follow each surface's form | ![halftone](docs/shows/halftone.png)<br>**`halftone`** A halftone screen in the 16 colours of the EGA |
| ![diffusion](docs/shows/diffusion.png)<br>**`diffusion`** Floyd-Steinberg error diffusion to the EGA's 16 colours, over a sky with clouds | ![cycling](docs/shows/cycling.png)<br>**`cycling`** Palette cycling: eight entries of the PICO-8 palette show each other's colours in turn | ![clean-edges](docs/shows/clean-edges.png)<br>**`clean-edges`** Supersampled edges voted on by palette colour, holes filled, stray pixels cleaned, part lines |
| ![part-lines](docs/shows/part-lines.png)<br>**`part-lines`** Outlines and part lines on stonework, with ambient occlusion in the corners | ![detail-tiles](docs/shows/detail-tiles.png)<br>**`detail-tiles`** Detail tiles: bricks, scales and hatching laid on each splat, by its colour | ![stars](docs/shows/stars.png)<br>**`stars`** Splat shapes and procedural motion: a galaxy of star-shaped splats, each orbiting at its own pace |
| ![confetti](docs/shows/confetti.png)<br>**`confetti`** Hexagons and a twinkle, in sixteen colours with blue-noise dithering | ![opal](docs/shows/opal.png)<br>**`opal`** View-dependent colour from spherical harmonics, evaluated along each ray: turn the camera | ![wind](docs/shows/wind.png)<br>**`wind`** Procedural motion: the tree's splats bend in gusts of wind, under drifting cloud shadows |
| ![night](docs/shows/night.png)<br>**`night`** Lamps at night: a warm point lamp, a spot through a window cookie, halos in the mist, bloom | ![metal](docs/shows/metal.png)<br>**`metal`** Physically based highlights: clear-coated metal crystals mirroring the sky, with a rim colour | ![shadows](docs/shows/shadows.png)<br>**`shadows`** Sun shadows, contact shadows, ambient occlusion, bounce light and light through the leaves |
| ![ramps](docs/shows/ramps.png)<br>**`ramps`** Lamps on colour ramps: an area lamp steps shades up their ramps, never tinting them | ![day](docs/shows/day.png)<br>**`day`** A day in forty seconds: the sun's track, long shadows, an orange dusk, night | ![lake](docs/shows/lake.png)<br>**`lake`** Water: refraction, absorption with depth, caustics, reflections, foam at the shore |
| ![mist](docs/shows/mist.png)<br>**`mist`** Pixel-art fog in flat bands, a banded sky and horizon bands, the sky smooth behind the art grid | ![chapel](docs/shows/chapel.png)<br>**`chapel`** Stained glass: panes tint what is seen through them and stain the sunlight they pass, in a haze of sunbeams, by a brazier's lamp | ![tavern](docs/shows/tavern.png)<br>**`tavern`** A tavern by firelight: the hearth, candles and lantern are the scene's own lamps, the window and bottles glass |
| ![temple](docs/shows/temple.png)<br>**`temple`** A flooded temple: steps, a tiled court and a fallen column seen through the scene's own water | ![adventurer](docs/shows/adventurer.png)<br>**`adventurer`** An adventurer walking at night: the lantern's light is carried by the hand that holds it | ![adventurer-pix](docs/shows/adventurer-pix.png)<br>**`adventurer-pix`** The same walk as pixel art, on colour ramps that the lantern steps up, at twelve frames a second |
| ![tavern-pixels](docs/shows/tavern-pixels.png)<br>**`tavern-pixels`** The tavern as pixel art, in 32 colours fitted to its firelight | ![market](docs/shows/market.png)<br>**`market`** A market square by day: striped stalls, a well, bunting and lanterns, with awnings lifting in the wind | ![harbour](docs/shows/harbour.png)<br>**`harbour`** A harbour at dusk: boats bobbing at a jetty in the scene's own water, and a lighthouse whose beam turns |
| ![forge](docs/shows/forge.png)<br>**`forge`** A blacksmith's forge: a tilt hammer throwing sparks, a pumping bellows, and a fire that brightens as it blows | ![shrine](docs/shows/shrine.png)<br>**`shrine`** A forest shrine: a torii gate, guardian stones and a stone lantern in a clearing, with fireflies | ![swamp](docs/shows/swamp.png)<br>**`swamp`** A swamp at dusk in murky water and green mist, with a will-o'-the-wisp carrying its light over the water |
| ![campsite](docs/shows/campsite.png)<br>**`campsite`** A camp at night: a tent lit from inside and a stew pot over a flickering fire | ![pass](docs/shows/pass.png)<br>**`pass`** A mountain pass: a rope bridge swaying over a gorge full of mist, beside a waterfall | ![desert](docs/shows/desert.png)<br>**`desert`** A desert ruin under a low sun: the head and hand of a fallen colossus, an obelisk and long shadows |
| ![airship](docs/shows/airship.png)<br>**`airship`** An airship above a sea of cloud, propellers spinning and pennants streaming | ![crypt](docs/shows/crypt.png)<br>**`crypt`** A crypt by torchlight: pointed arches, sarcophagi, and niches of skulls | ![cavern](docs/shows/cavern.png)<br>**`cavern`** A crystal cavern: glass crystals whose coloured lamps swell and fade round a still pool |
| ![study](docs/shows/study.png)<br>**`study`** A wizard's study: an orrery turning, potions on the shelves, and an orb whose light changes colour | ![vault](docs/shows/vault.png)<br>**`vault`** A treasure vault: heaps of gold that glint by torchlight round a great pulsing gem | ![arena](docs/shows/arena.png)<br>**`arena`** A boss arena over lava: a ringed platform with a glowing sigil, lit from below |
| ![throne](docs/shows/throne.png)<br>**`throne`** A throne room: sunlight through stained glass falling down the carpet to the throne | ![slime](docs/shows/slime.png)<br>**`slime`** A slime hopping: it gathers, stretches as it leaves the ground and wobbles on landing | ![bat](docs/shows/bat.png)<br>**`bat`** A bat hovering over a cave floor, its jointed wings bending as they beat |
| ![skeleton](docs/shows/skeleton.png)<br>**`skeleton`** A skeleton warrior stalking through a graveyard by moonlight, jaw chattering | ![dragon](docs/shows/dragon.png)<br>**`dragon`** A dragon on a crag at dusk, rearing to open its jaws on the fire in its throat | ![props](docs/shows/props.png)<br>**`props`** Interactable props on a loop: a chest opening on glowing gold, a door, a lever and a pressure plate |
| ![film](docs/shows/film.png)<br>**`film`** A film look: the dusk grade, halation, letterbox bars and a little chromatic aberration | ![glitch](docs/shows/glitch.png)<br>**`glitch`** Block glitches, pixel sorting and chromatic aberration on the finished pixels | ![ascii](docs/shows/ascii.png)<br>**`ascii`** The picture as text, each cell the glyph that best fits its shape |
| ![colour-vision](docs/shows/colour-vision.png)<br>**`colour-vision`** The crystals repaired for deuteranopia, and shown as a deuteranope sees them |  |  |

The pictures are in `docs/shows/`, each made with `--show NAME --snapshot docs/shows/NAME.png --size 640x480`.

Three scenes were made for the shows. `chapel` is a ruin with three stained-glass windows, whose panes are translucent faces (`mesh.opacity`), for glass, stained sunlight and lamps (`Chapel.swift`). `opal` is a ball of flat splats with spherical harmonics set so that each splat's colour runs from one hue face on to another at its rim; it is a cloud, not a mesh, since only clouds carry harmonics. `galaxy` is a few thousand round splats set well apart, so that splat shapes and procedural motion read as single things.

## Scenes and instances

A scene is a set of models, uploaded once each, and any number of instances that place a model with its own transform (`Renderer.setScene`). Any affine transform works, including non-uniform scale. All instances go through one depth sort, so objects that overlap are ordered correctly. `Renderer.setInstances` moves them; a frame in which anything moves costs the same as one in which the camera moves.

```sh
swift run -c release SplatViewer Samples/toadstool.ply --grid 4 --spin   # 16 turning copies
```

In the window, `G` cycles the grid size and `P` starts and stops the turning.

## Mesh-bound models and animation

A model can be made of splats bound to a skinned triangle mesh instead of fixed splats (`MeshSplats.swift`, after GaMeS). Each bound splat stores its triangle, its position within it and a 2 x 2 footprint in the triangle's own coordinates, so it follows any deformation of the triangle exactly. `BoundModel(mesh:spacing:)` covers a mesh with a regular lattice of splats, the number per triangle chosen from its size. It builds several such lattices, each at twice the spacing of the one before, as levels of detail. `Renderer.setPose` takes one matrix per bone; two compute passes then move the mesh's vertices and rebuild every splat, normals included. The rest pose is built the same way.

```sh
swift run -c release SplatViewer --demo anemone            # a generated, skinned model, waving
swift run -c release SplatViewer --demo anemone --snapshot out.png --time 2.2 --lit
swift run -c release SplatViewer --demo fox --pixel-art --ramps
```

`--demo NAME` stands in for a model file anywhere one is accepted. In the window, `A` stops and starts the animation. The demos are all generated in code:

| Demo | Rigged | What it is |
| --- | --- | --- |
| `anemone` | yes, 105 bones | Smooth tubes on chains of bones, swaying (`Anemone.swift`) |
| `fish` | yes, 8 bones | Low-poly; a spine bends the body in a wave that grows towards the tail, and two bones flap the side fins |
| `fox` | yes, 12 bones | Low-poly; stiff body and head each on one bone, trotting on legs of two parts that fold at the joint as they come forward (forelegs back like a wrist, hind legs like a hock), and a tail that bends between two |
| `meadow` | yes, 14 bones | Low-poly; a square grassy field on a chunk of earth with a tree, a dirt path, rocks, tufts of grass and a few flowers. Wind crosses it in waves: each blade and flower leans with one of eight wind bones, picked by where it stands, and each clump of leaves rocks on its own bone |
| `trireme` | yes, about 560 bones | A trireme rowing on a rolling sea. The ship is a model file read by `GLB.swift` ("Trireme Warship" by Polyfork, CC BY 4.0; see `Sources/SplatViewer/Assets/CREDITS.md`), each of its named parts a bone: the hull rides the swell, three banks of oars row and the sail stirs. The sea is generated: near the ship each row of its grid and each diagonal, both ways, is on a bone that rises, falls and leans, so three swells cross and catch the light; the water has a sheen (`mesh.sheen`), mirroring the sky where it is seen at a glancing angle and glinting in the sun; foam on bones of its own marks the wake (a band that widens astern and melts back into the sea, with patches drifting down it), a fringe round the hull, the bow wave and each oar's splash; beyond, still water runs out in ever larger faces to a horizon that pales into the sky, where far-off clouds drift (`Trireme.swift`) |
| `tree` | no | Low-poly tree on a mound, with rocks |
| `castle` | no | Low-poly; a stone castle on an island in a square moat: curtain walls between crenellated towers, a gatehouse with a drawbridge on chains, a keep with a tiled roof and two round towers, in grass with hills and trees. Stonework is laid brick by brick, each brick a face in its own shade (`Castle.swift`) |
| `crystals` | no | Low-poly crystals growing from a rock |
| `chapel` | no | Low-poly; the ruin of a chapel: flagstones, the one wall left standing with three stained-glass windows of translucent panes, columns, fallen blocks and a brazier (`Chapel.swift`) |
| `opal` | no | Not a mesh but a cloud of 84,000 flat splats: a ball with view-dependent colour from spherical harmonics, on a stand |
| `galaxy` | no | A cloud of 5,000 round splats in two spiral arms, set well apart |
| `tavern` | yes, 4 bones | Low-poly; a tavern cut away on two sides: plank floor, timbered walls, a hearth whose flames each dance on a bone, a bar with shelves of glass bottles, barrels, tables with mugs and candles, a lantern on a beam. The fire (which flickers), candles and lantern are lamps of its own, and the sun comes in through a window of bottle glass (`Tavern.swift`) |
| `temple` | no | Low-poly; a temple half under water in a lake: a tiled platform, steps down into a sunken court, columns standing and fallen, a bronze statue, lily pads and reeds. It has water of its own, through which the court is seen (`Temple.swift`) |
| `adventurer` | yes, 11 bones | Low-poly; a hooded, cloaked figure with a pack and a sword, walking on the spot at night, legs bending at the knee and the free arm at the elbow. The lantern is a lamp of the scene's own and moves with the hand that carries it; the cloak trails on a bone of its own (`Adventurer.swift`) |
| `market` | yes, 14 bones | Low-poly; a market square by day: flagstones, a stone well with a shingled roof and a bucket on its rope, four stalls under striped awnings, a handcart, crates, barrels and sacks, bunting between poles that carry lanterns, and half-timbered houses on two sides; the wind lifts the awnings and swings the bunting (`Scenes/Market.swift`) |
| `harbour` | yes, 6 bones | Low-poly; a small harbour at dusk: a stone quay with a net loft, a wooden jetty on piles in the scene's own water, a rowing boat and a fishing smack that bob at their moorings, nets, fish boxes and an anchor, and a lighthouse on a rock whose lamp is a spot lamp that turns round the tower (`Scenes/Harbour.swift`) |
| `forge` | yes, 8 bones | Low-poly; a blacksmith's forge cut away on two sides: a brick hearth of glowing coals under an iron hood, a bellows that pumps, an anvil with a glowing bar under a tilt hammer that rises, falls and throws sparks, a quench trough, tools, horseshoes, a grindstone that turns and a stand of swords; the fire is the scene's lamp (`Scenes/Forge.swift`) |
| `shrine` | yes, 5 bones | Low-poly; a forest shrine in a clearing: stepping stones under a red torii gate to a mossy stone shrine with guardian foxes, a stone lantern, standing stones and tall trees, with ferns, flowers and drifting fireflies (`Scenes/Shrine.swift`) |
| `swamp` | yes, 2 bones | Low-poly; a swamp at dusk in its own murky water: a thatched hut on stilts with a lit window, a zigzag boardwalk, dead trees hung with moss, a half-sunk boat, reeds and lily pads, and a will-o'-the-wisp that drifts over the water carrying a pale green lamp (`Scenes/Swamp.swift`) |
| `campsite` | yes, 5 bones | Low-poly; a camp at night: a canvas tent with a lantern inside, a campfire in a ring of stones under a pot on a tripod, logs, bedrolls, a pack and shield, a sword stuck in the ground and a chopping block, with firs at the edge of the firelight (`Scenes/Campsite.swift`) |
| `pass` | yes, 6 bones | Low-poly; a mountain pass: two stratified cliffs joined by a rope bridge of planks that sways in the wind, a stream falling to a foaming pool, pines, a cairn and a signpost, a snow-capped peak, and mist lying in the gorge (`Scenes/Pass.swift`) |
| `desert` | yes, 3 bones | Low-poly; a ruin in the desert under a low sun: dunes to the horizon, a cracked paved floor, half-buried columns, the head and hand of a colossal statue in the sand, a leaning obelisk, two palms by a dry well and the bleached bones of a beast (`Scenes/Desert.swift`) |
| `airship` | yes, 21 bones | Low-poly; an airship above a sea of cloud: a planked hull hung under a striped envelope, a stern cabin with a ship's wheel, a rudder, two propellers that spin, pennants that stream, and a deck of crates, barrels and lanterns, while cloud banks drift past and the ship pitches a little (`Scenes/Airship.swift`) |
| `crypt` | yes, 7 bones | Low-poly; a crypt corridor cut away on two sides: flagstones, a block wall with niches of skulls and urns, columns carrying pointed arches, three sarcophagi (one open), cobwebs and a rusted gate, lit only by flickering torches and candles (`Scenes/Crypt.swift`) |
| `cavern` | yes, 4 bones | Low-poly; a crystal cavern cut away to see in: a rock floor dipping to a still pool, stalactites and stalagmites, clusters of tall glass crystals in cyan, violet and pink whose lamps swell and fade, and glowing mushrooms with drifting spores (`Scenes/Cavern.swift`) |
| `study` | yes, 8 bones | Low-poly; a wizard's study cut away on two sides: bookcases of many-coloured books, a desk under a pointed window of leaded glass, potion shelves, a cauldron, a raven on a perch, an orrery whose planets orbit, and an orb that changes colour slowly and lights the room (`Scenes/Study.swift`) |
| `vault` | yes, 4 bones | Low-poly; a treasure vault cut away on two sides: heaps of gold strewn with coins, chests, glass gems, a crown, goblets, a suit of armour and shields, lit by two wall torches and a great gem that turns and pulses over its pedestal (`Scenes/Vault.swift`) |
| `arena` | yes, 19 bones | Low-poly; a boss arena over a lake of glowing lava: a round stone platform with a sigil cut in its floor, ringed by broken pillars and reached by a narrow bridge, with braziers, hanging chains, rising sparks and plates of dark crust that drift on the lava (`Scenes/Arena.swift`) |
| `throne` | yes, 10 bones | Low-poly; a throne room cut away on two sides: a chequered marble hall with a red carpet up to a dais and a gold throne under three stained-glass windows the sun shines through, two rows of columns with banners that sway, braziers and a chandelier (`Scenes/Throne.swift`) |
| `slime` | yes, 7 bones | Low-poly; a glossy green slime hopping on a grassy mound, squashing and stretching, with three small slimes hopping round it (`Scenes/Slime.swift`) |
| `bat` | yes, 10 bones | Low-poly; a furry, big-eared bat hovering over a cave floor of stalagmites and glowing mushrooms, its three-jointed wings bending as they beat (`Scenes/Bat.swift`) |
| `skeleton` | yes, 12 bones | Low-poly; a skeleton warrior with a rusty sword and a round shield, walking stiffly through a graveyard by moonlight, its jaw chattering (`Scenes/Skeleton.swift`) |
| `dragon` | yes, 18 bones | Low-poly; a green dragon perched on a crag above its hoard, neck and tail swaying along chains of bones, wings lifting and settling; every nine seconds it rears and opens its jaws on the fire in its throat, a lamp whose strength follows the jaw (`Scenes/Dragon.swift`) |
| `props` | yes, 6 bones | Low-poly; interactable props in a row on a flagged floor, on an eight-second loop: a pressure plate sinks and a treasure chest opens on glowing gold, a lever is thrown and a door in a stone wall swings open; a signpost stands at the end (`Scenes/Props.swift`) |

The scenes in `Scenes/` share a kit of props (`Scenes/Kit.swift`): plank and flagstone floors, brickwork, barrels, crates, columns, torches, lanterns, trees, rocks, banners, and flames that dance on a bone and light as they flicker. `Patches` and `recolor(from:)` colour ground by smooth noise over where each point is, so that it drifts in soft patches instead of changing from face to face (the shrine's moss). Each scene's file also holds the options it asks for (`SceneDefaults`).

A scene can carry more than its model (`DemoModel`). `lamps` gives its own lamps at any moment of its animation, placed in the world's units rather than scene radii (`Lamp.absolute`), so they can ride on its bones and flicker: they are worked out again each time it is posed, and join whatever `--lamp` adds. `water` is the height of its own water, which `--water` overrides. And `DemoModel.defaults` lists options a scene asks for when it is chosen (its sky, fog, shadows, the sun's position), as on the command line; they are applied before whatever else is given, so `--demo tavern --no-lit` or `--demo temple --water-clarity 2` still do what they say.

`GLBScene` (`GLB.swift`) reads a binary glTF file as a mesh for bound splats: triangles, vertex colours and the tree of named parts, one bone per part, so a part can be moved by giving its new place in its parent. It covers plain exported models only: no textures, skins or compressed buffers.

The low-poly ones (`Demos.swift`) are built from a few helpers on `SkinnedMesh`: flat faces, lofts over rings of points, boxes and rough balls. Each face has vertices of its own, so it is shaded flat, and is turned to face outwards automatically. Setting `mesh.smoothing` to a crease angle before adding a part rounds it instead: where its faces meet at a point, each takes its normal from all the faces there turned less than that angle from its own, so they light as one curved surface while sharper edges stay sharp. The trunks and leaves of `tree` and `meadow` are rounded this way; `--flat-normals` (`N`) shows the facets again.

Five more settings on the mesh apply to whatever is added after they are set. `mesh.opacity`, 0 to 1, makes faces translucent, for panes of glass (see `--glass-below`). `mesh.grain` multiplies the splat spacing, for backdrops only ever seen from far off, which would otherwise get far more splats than pixels. `mesh.glow`, 0 to 1, is the share of a face's colour that shows whatever the light does, for things that shine or let light through; the trireme's clouds use it so they have no dark side. `mesh.sheen`, 0 to 1, makes faces shine like water: paler where they lean towards the light, mirroring the backdrop at glancing angles, and glinting where they throw the light at the camera, under fine moving ripples that only the shading feels, with lighting on or off (`--no-sheen` or `;` turns it off). `DemoModel.horizon` is a distance from the camera beyond which pixel-art outlines are not drawn, so a sea meets the sky without a line. And `BoundModel.framing` names the sphere the camera should take in to begin with, when a scene's surroundings run far beyond its subject. A long face is laid as several short ones, because the lattice of splats is wasteful on long thin triangles.

The splats of a mesh's surface keep their full opacity when the low-pass filter widens them. Scaled down as a cloud's splats are, a surface turns translucent wherever its splats are thinner than a pixel: on thin triangles, on faces seen edge-on, and at a distance.

## Formats

| Format | Supported |
| --- | --- |
| `.ply` | Standard 3DGS layout (INRIA/Graphdeco), binary little-endian |
| `.splat` | antimatter15 32-byte records |
| `.spz` | Niantic SPZ versions 1 to 3 (gzip) |

Spherical harmonics up to degree 3 are read and used for view-dependent colour (`--no-sh` turns that off).
ASCII PLY and SPZ version 4 (zstd) are not supported.

## Sample model

`Samples/toadstool.*` is the same 30k-splat model in all three formats.
It is generated by `tools/make_sample.py`: opaque surface-aligned disc splats, a small palette and banded shading baked into the colours.

```sh
python3 tools/make_sample.py
```

## Pixel splat zoo models

`Models/pixel-dino-splats/` holds the 28 `.ply` models from [alex-quiterio/pixel-dino-splats](https://github.com/alex-quiterio/pixel-dino-splats) (MIT): cats, dragon, elephant, haunted graveyard, squid, stag, stegosaurus, T-Rex and velociraptor in several colourways.

```sh
swift run -c release SplatViewer Models/pixel-dino-splats/trex-moss.ply
```

## How it works

- `Loaders/` decode each format into `SplatCloud`, which stores a position, a rotation, three extents and a colour per splat, in 32 bytes (`SplatCloud.swift`). Models are converted to +y up on load.
- `Renderer.swift` uploads the splats once and renders with compute kernels only; nothing goes through the hardware rasteriser. When the camera moves, it projects every splat to its screen-space ellipse, keeps the ones that reach the screen, sorts them nearest first (a radix sort on 16-bit view depth), and splits them into a list per screen tile. Every frame, each pixel blends the splats in its tile front to back and stops as soon as it is opaque.
- The tile lists are built by splitting, not by a second sort. The depth-sorted splats start as one list for the whole screen; four rounds each divide every region into 4 x 4 children and copy each splat to the children it touches, keeping the order, until a region is one tile.
- The screen has at most 256 tiles across and down. The tile size is chosen on the GPU each time the camera moves: the smallest of eight sizes, from 1 to 12 times the smallest allowed (4 pixels on small targets, 12 at 3024 pixels wide), whose tile lists fit the buffers. If none fits, the whole screen becomes one tile.
- `GPUSort.swift` wraps the radix sort so it can run on a count that only the GPU knows.
- `Scene.swift` has instances and the demo scenes, `MeshSplats.swift` the mesh-bound format, `Anemone.swift` and `Demos.swift` the generated demo models, and `RenderOptions.swift` the switchable features.
- `Shaders.metal` holds the renderer's kernels, in the order they run; `Effects.metal` the passes that work on the drawn image (blue noise, the supersampled resolve, hole filling, ambient occlusion and contact shadows, sky, fog, water, glass, bloom, grading, error diffusion, the finished-pixel effects and the ASCII and mixed-resolution presents); `ShaderCommon.h` what both share (colour spaces, palette matching, noise, the sky). They are compiled at build time into `default.metallib`.
- `Effects.swift` and `Lighting.swift` hold the options for the image effects, the sky, grading, lamps and materials, and the uniforms they pass to the GPU. All of it is worked out on the GPU; the CPU only builds small tables of settings each frame and reads `.cube` files.
- `ViewerView.swift` is the `MTKView` with the orbit camera and input; it redraws every display refresh.
