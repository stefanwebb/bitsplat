# Environment and atmosphere effects in the "t3ssel8r style" of 3D pixel art (as of 29 November 2026)

Method notes for the report writer:

- t3ssel8r has never published source. His own statements below come from the descriptions of his YouTube videos and from his replies in their comment sections, pulled directly with `yt-dlp` on 2026-11-29 (top ~400 comments per video, so some of his replies may be missing). Video descriptions carry a "Date of Recording"; almost all effect videos date from October 2020 to April 2021. The newest upload on the channel is "Crafting a Better Shader for Pixel Art Upscaling" (2023-05-26).
- Recreation code is quoted verbatim from repositories cloned on 2026-11-29: Dylearn's Godot grass demo (commit `7486b9b`, MIT code), bababuyyy's Unity 6 URP pipeline (commit `f08bc6b`, MIT), Roystan's ToonWaterShader, and two very small repos (pxe-engine, 2 stars, no licence; pixel3d, 0 stars, no licence) that are cited only as worked examples, not as authorities.
- Throughout, "t3ssel8r" findings and "recreation" findings are kept in separate sub-lists.

## Grass: billboards that take the colour and lighting of the terrain beneath them

### Takeaway
t3ssel8r's grass is camera-facing sprite quads scattered on the terrain with blue noise and shaded with a single flat colour equal to the terrain's colour at the sprite's base; V1 read that colour from the screen (a grab pass) and flickered, V2 passes the terrain's world position and normal to the sprite and runs the terrain's own lighting. Every recreation examined does the V2 form: instanced quads, lighting evaluated once at the instance root with the ground's normal and the ground's toon ramp, alpha-cut sprite, no shadow casting; none uses a top-down colour render texture.

### Cited Findings

What t3ssel8r showed and said:

- V1 (recorded 2020-10-03): "Base terrain is shaded with toon shader and a directional light. All the individual grass objects are programmatically generated, and take their color from the color of the terrain pixel they sit on, using a grab pass." Known defect: "Some flickering issues are present when the camera moves or rotates, at the boundary between shading levels." — [t3ssel8r, "Pixel Art Grass Shader" description](https://www.youtube.com/watch?v=XPA4kKOnIt8)
- V2 (recorded 2020-10-04): "To avoid popping issues, grass is shaded directly, by transferring the world position and normal of the base terrain in 3D, which does not change frame-to-frame. GPU instancing is used for performance reasons. A random subset of the grass is given a separate sprite and a randomized color, to add visual interest." — [t3ssel8r, "Pixel Art Grass Shader V2" description](https://www.youtube.com/watch?v=thUXblUXKeU)
- Reply to "no grab pass in the V2 shader?": "I just use normal/position transfer instead and shade the sprites as if they were the terrain." And: "the grass is made up of a bunch of grass-shaped sprites that are shaded with a single color equal to the color of the pixel at its base". — [t3ssel8r, comment replies on Grass Shader V2](https://www.youtube.com/watch?v=thUXblUXKeU)
- Placement and draw method: "the grass sprites are scattered on the terrain with blue noise distribution. I think in this video I was just generating them on startup into lists and rendering with GPU instancing. Unity's built-in terrain features tools can also achieve the same thing. A geometry shader is a good way to transfer less mesh data at runtime, but hardware support is iffy." — [t3ssel8r, comment reply on "Creating a Scene for my 3D Pixel Art Game"](https://www.youtube.com/watch?v=ERA7-I5nPAU)
- Later: "the grass is just unity's terrain grass system, and the tree leaves are handled very similarly. both have custom shaders", and "the grass is just billboard sprites shaded the same as the terrain it sits on". — [t3ssel8r, comment replies on "Dynamic 3D Pixel Art Particle Lighting"](https://www.youtube.com/watch?v=0xJqzUHJ2fI)
- "yeah, it's vertex shader billboards, similar to the unity terrain grass shader." — [t3ssel8r, comment reply on "Fire/Rain/Grass Interaction System"](https://www.youtube.com/watch?v=AcVDCCNqvzg)
- Other ways he says work for density: paused particle systems, GPU instancing, Unity terrain details, and "Since each mesh is so simple, I've also had success just pre-baking chunks into meshes." — [t3ssel8r, comment reply on Grass Shader V2](https://www.youtube.com/watch?v=thUXblUXKeU)
- Grass writes depth with an alpha test: "grass sprites need conditional writing to depth buffer which is slow on mobile devices." — [t3ssel8r, comment reply on "Creating a Scene…"](https://www.youtube.com/watch?v=ERA7-I5nPAU)
- Wind is a flipbook, not a rotation: "I also turned the grass and leaf sprite sheets into animations, and animated in the shader via UV-offset based on position and time, resulting in a windy animation effect." — [t3ssel8r, "Wind Animations" description](https://www.youtube.com/watch?v=JMhDEPIJths)
- The terrain the grass must match: "The terrain shader takes these tiling textures, mix in a little procedural noise, and quantize to 4 colors." — [t3ssel8r on X, 2021-07-18](https://x.com/t3ssel8r/status/1416737696194568199)
- Flat ground needs perturbed normals or the whole lawn changes band at once: "perturbing the normals on flat ground is pretty important for a toon shader with hard color transitions to prevent sudden popping." — [t3ssel8r, comment reply on "Procedural Day/Night Cycle"](https://www.youtube.com/watch?v=YJSal0UocLY)
- Burnt grass is state in a texture: "Burnt grass is encoded in a render texture which is updated by flaming objects using an effect shader." — [t3ssel8r, "Fire/Rain/Grass Interaction System" description](https://www.youtube.com/watch?v=AcVDCCNqvzg)
- The whole frame, grass included, is one low-resolution target: "I just render to a low resolution RT" ("whole scene"); "my game resolution is only 360p". — [t3ssel8r, comment replies on Grass Shader V2](https://www.youtube.com/watch?v=thUXblUXKeU); [comment reply on "Creating Particle Effects Without Particles"](https://www.youtube.com/watch?v=39A0n24PX8g)

What recreations do — David Holland (Godot 4.3 custom build):

- "The grass is a number of billboard quads with a grass texture, evenly lit to blend in with the terrain, creating pleasant boundaries and correctly layered tufts of grass." — [David Holland, "3D Pixel Art Rendering", 2024-09-24](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- He first patched Godot to sample the directional shadow map at arbitrary positions, then found "all I needed was to write to VERTEX in the fragment shader to affect the standard lighting model, setting it to the base of the mesh for every fragment". Godot later added `LIGHT_VERTEX` "for this exact purpose" ([PR 91136](https://github.com/godotengine/godot/pull/91136)). — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- His grass tufts are in the depth buffer; this caused a problem for god rays: the depth fade "harshly outline[d] individual tufts of grass, as they also appear in the depth buffer", fixed with a ~7 px box blur of depth. — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)

What recreations do — Dylearn (Godot 4, MIT; video 2026-01-23, 378k views):

- Demo setup: a 640×360 SubViewport shown at ×3 on 1920×1080; orthographic camera `size = 6.085`; grass is one `MultiMeshInstance3D` of `QuadMesh` `size = Vector2(0.2, 0.3)`, `instance_count = 40000` (`visible_instance_count = 30000`) on a 25×25 plane, `cast_shadow = 0`. — [Dylearn demo, Scenes/Demo.tscn](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Scenes/Demo.tscn)
- Quads are spawned with their normal along the terrain normal: "setting them to face their Z direction upon spawning. so that the normals are in line with the terrain they spawn on. This is important to ensure correct lighting calculations later on." — [Dylearn, "How I made grass better than 99% of games" (auto-transcript)](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- Billboarding and the root-lighting trick, verbatim — [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader):

```glsl
render_mode depth_prepass_alpha, depth_draw_opaque; //, cull_disabled;
...
	// billboard quads to face camera
	mat4 modified_model_view = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz, 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz, 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz, 0.0),
		MODEL_MATRIX[3]
	);

	// Save model origin for lighting
	model_origin = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	MODELVIEW_MATRIX = modified_model_view;
...
	LIGHT_VERTEX = model_origin;
	ALPHA = albedo_tex.a;
	ALPHA_SCISSOR_THRESHOLD = 1.0;
```

- Colour match is by construction, not by lookup: the floor and the grass run the same world-space noise patches. Floor: `texture(albedo2_noise, vertex_world.xz * (albedo2_scale)).r` against `albedo2_threshold`; grass: `texture(albedo2_noise, object_origin.xz * (albedo2_scale)).r` against the same threshold, with the same three albedo colours. "I made sure to do this on both the grass and the floor below it to ensure consistent coloring." — [Floor.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Floor.gdshader); [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader); [Dylearn video](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- Demo colours: base `(0.443, 0.635, 0)`, patch 2 `(0.557, 0.678, 0.212)` at scale 0.11 / threshold 0.537, patch 3 `(0.502, 0.655, 0.224)` at scale 0.1 / threshold 0.471; accent sprites at frequency 0.001 and 0.0001 of instances, raised 0.1 and 0.185 units. — [Demo.tscn](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Scenes/Demo.tscn)
- Toon lighting on blades, identical in form to the floor's: `diffuse_amount = NdotL + (ATTENUATION - 1.0) + wrap; diffuse_amount *= steepness;` then `ceil(diffuse_amount * float(cuts))` × `1/cuts`, with `cuts = 3`, `wrap = 0`, `steepness = 1`; the result is `ALBEDO.rgb * LIGHT_COLOR / PI * diffuse_stepped` accumulated with `DIFFUSE_LIGHT = max(DIFFUSE_LIGHT, diffuse)`. — [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader)
- "Hybrid toon shading" (grass only; floor stays hard-stepped): a `smoothstep` across a window of width `cut * threshold_gradient_size` centred on each band threshold (demo value 0.255), so "each blade of grass quickly fades to the next cut instead of abruptly snapping", motivated by "leaves on the border of lighting cuts, which sometimes create these ugly flickering artifacts". — [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader); [Dylearn video](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- Wind: two samples of one scrolling noise texture at the instance origin, the wind direction rotated ±`noise_diverge_angle` (10°), multiplied together, used as a rotation of the quad about the world axis perpendicular to the wind (max 60°), plus a small view-space sine sway (10°, 0.1 cycles/s). Verbatim:

```glsl
	float wind_noise_sample1 = texture(wind_noise, object_origin.xz * wind_noise_scale + wind_noise_time_direction1).r;
	float wind_noise_sample2 = texture(wind_noise, object_origin.xz * (wind_noise_scale * 0.8) + (wind_noise_time_direction2 * 0.89 * PI / 3.0)).r;
	// Combine noise samples
	wind_noise_sample = (wind_noise_sample1 * wind_noise_sample2);
	wind_noise_sample = clamp(wind_noise_sample + wind_noise_threshold, 0.0, 1.0);
	// Scale noise sample between -1.0 --> 1.0
	wind_noise_sample = (wind_noise_sample - 0.5) * 2.0;
```

  Demo values: `wind_noise_scale = 0.071`, `wind_noise_speed = 0.025`, `wind_noise_threshold = 0.365`, `wind_noise_direction = (0, 1)`. — [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader); [Demo.tscn](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Scenes/Demo.tscn)
- Stepped frame rate (the main "stay crisp" device): time is quantised to 5 fps with a per-instance phase so blades do not all tick together. Verbatim:

```glsl
	float seed = 10.0 * location_seed(object_origin.xy);
	float frametime = 1.0 / framerate;
	float phase = mod(seed, frametime);

	float time = TIME;
	if (quantised) {
		time += phase;
		time = round(time * framerate) / framerate;
	}
```

  Dylearn tried quantising the rotation angle first and rejected it: it "fell apart when rotating through small angles" and the apparent frame rate varied with rotation speed. — [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader); [Dylearn video](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- "Fake perspective": because an orthographic camera hides sway toward/away from the viewer, the sprite's U coordinate is scaled about 0.5 in the fragment shader by `(1.0 - uv.y) * wind * fake_perspective_scale * dot(CAMERA_DIRECTION_WORLD.xz, wind_noise_direction) + 1.0` (scale 0.3). Doing it on vertices failed because only one triangle of the quad stretched. — [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader); [Dylearn video](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- Character displacement: a fixed `vec4[64]` uniform of positions+radii; each blade rotates away, clamped to ±1; the CPU updates positions at a stepped rate slightly above the wind frame rate. — [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader); [Dylearn video](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- In his earlier video the grass was the only part with no off-the-shelf shader: "I wasn't able to find any shaders online for this so I had to write my own… I set the vertex [in] the fragment Shader equal to the model origin so that when lighting is calculated each Leaf is shaded based on the light value at Center". — [Dylearn, "Recreating t3ssel8r style 3D pixel art in Godot", 2025-02-26 (auto-transcript)](https://www.youtube.com/watch?v=g1vH3HeePco)

What recreations do — bababuyyy (Unity 6 URP, MIT, 338 stars, May 2026):

- "Each blade is a billboard quad. ~35k instances in the demo scene." "Sprites carry only alpha/shape. Color comes from the same patch system as the terrain, so grass blends seamlessly with the ground." Drawn with `Graphics.DrawMeshInstanced` in batches of 1023 with `ShadowCastingMode.Off`. — [bababuyyy README](https://github.com/bababuyyy/unity-isometric-pixel-pipeline); [GrassSpawner.cs](https://github.com/bababuyyy/unity-isometric-pixel-pipeline/blob/f08bc6bf34b81c265171972610b23a8ef7c8d019/Assets/Scripts/Systems/GrassSpawner.cs)
- Lighting and shadow are sampled once near the instance root, verbatim — [GrassBlade.shader](https://github.com/bababuyyy/unity-isometric-pixel-pipeline/blob/f08bc6bf34b81c265171972610b23a8ef7c8d019/Assets/Shaders/ToonLighting/GrassBlade.shader):

```hlsl
float3 billboardWS = input.instancePosWS + float3(0, 0.15, 0); 
billboardWS.xz += (input.seeds - 0.03) * 0.03;
Light mainLight = GetMainLight(TransformWorldToShadowCoord(billboardWS));
float diffuseAmount = dot(normalWS, mainLight.direction) + _Wrap; 
diffuseAmount *= _Steepness;

float cloudLight = GetCloudNoise(input.instancePosWS);
diffuseAmount = min(diffuseAmount, cloudLight);
```

- Outline interaction: the grass shader has "2 passes only — ForwardLit and ShadowCaster. Intentionally excluded from DepthOnly/DepthNormals to avoid outline artifacts (each sprite would generate its own outline, creating visual noise)." Side effect listed under known limitations: "Where objects meet the terrain, a crease line may appear at the base. This is because grass doesn't write to the depth/normals buffers." SSAO "must be disabled (causes artifacts with GPU-instanced grass)". — [bababuyyy README](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)

Other recreations:

- A Godot forum poster's grass shader sets `NORMAL = vec3(0.0, 1.0, 0.0);` and `LIGHT_VERTEX = instance_origin;`; the colour mismatch with the ground was fixed by making the toon logic identical: "The best way to get consistent colors and lighting is to have basically the same toon_shader logic for the floor and grass… Also the render_modes should match up too." A second poster's edge highlights were drawing over the grass; the fix was the outline pass's `render_priority`. — [Godot Forum, "Trying to replicate T3ssel8r grass shader", Oct 2025](https://forum.godotengine.org/t/trying-to-replicate-t3ssel8r-grass-shader/123816)
- three.js (pixel3d): instanced blades given up-facing normals — comment in source: "Up-facing normals: lit like the ground and invisible to the pixel pass's normal edges." Wind is a travelling sine keyed on the blade base, tip-weighted: `sin( uWindTime * 1.6 - ( base.x + base.y ) * 0.45 )`. — [zungbt/pixel3d, src/grass.js](https://github.com/zungbt/pixel3d)
- C++ prototype (pxe-engine, README only): grass is "instanced screen-space quads whose blades are drawn procedurally in the fragment shader and lit once at the root, so a clump matches the ground under it and only shows as a saw-tooth fringe where it overhangs the next band"; "One travelling wind field sways every blade by whole pixels"; "Grass and leaf sprites are sized in pixels, so their spacing in metres follows the pixel density"; blades are "depth-tested as if upright, each pixel up a sprite a little nearer the camera than its root". — [OlliePrentice/pxe-engine README](https://github.com/OlliePrentice/pxe-engine)
- Stock grass shaders that blend with a terrain colour map warn the approach breaks under toon terrain shading because grass and terrain must share one lighting model (Staggart Stylized Grass Shader "Colormap Strength"; reported via search summary, page not read in full). — [Staggart docs](https://staggart.xyz/unity/stylized-grass-shader/sgs-docs/?section=blending-with-terrain-colors)

### Inferences
- The grass is invisible in the interior of a lit region and shows only as a serrated fringe where a sprite overhangs a different colour (a band edge, a shadow edge, a cloud edge, a path, or an object in front of which it stands). That is why matching must be exact: any constant offset between sprite colour and ground colour reveals every quad.
- Three ways to obtain the base colour, in order of robustness: (a) screen-space lookup of the already-rendered terrain pixel (t3ssel8r V1 — abandoned for flicker at band boundaries under camera motion), (b) re-evaluating the terrain's lighting at the root with the terrain's normal and shadow lookup (t3ssel8r V2 and all recreations), (c) a top-down terrain colour map (used by generic stylised-grass assets, not found in any t3ssel8r recreation, and it cannot capture shadows/cloud shade).
- For a custom Metal renderer: this is scene-authored content (instance buffer of root position + ground normal + seed) plus a shader requirement — the grass fragment stage must call the same lighting function as the ground with position and normal replaced by per-instance values, including shadow-map and cloud lookups. It cannot be added as a post-process.
- In Dylearn's demo the pixel density is about 360 / 6.085 ≈ 59 art pixels per world unit, so a 0.2 × 0.3 quad is roughly 12 × 18 art pixels. The sprites are sampled with `filter_nearest` and alpha-scissored at 1.0 (binary coverage), and nothing snaps the quad or its texels to the screen grid; crispness comes from nearest sampling, hard alpha, a single flat colour per sprite, and 5 fps stepped motion rather than from texel snapping.
- t3ssel8r's wind (flipbook frames chosen by position and time) keeps every frame an artist-drawn sprite, whereas the Godot/Unity recreations rotate the quad, which resamples the sprite at arbitrary angles; the stepped frame rate is what hides the resampling.
- Outline handling splits two ways: let grass write depth (t3ssel8r, Holland, Dylearn) and accept that depth edges see tufts, or keep grass out of the depth/normal prepass (bababuyyy) and accept crease lines at object bases. Giving grass the ground's normal (pixel3d, forum shader) removes normal-based edges on grass in either case.

### Gaps
- t3ssel8r never stated sprite size in pixels, instance counts, or whether billboards are snapped to the texel grid.
- Whether his later grass (Unity terrain details with a custom shader) still passes an explicit base normal per instance or derives it from the terrain is not stated.
- No public recreation of the grab-pass V1 or of a top-down terrain colour texture specific to this style was found.
- Dylearn's transcript is auto-generated; wording may contain recognition errors ("tune shader" = toon shader, "GDAU" = Godot).

## Trees and foliage: leaf billboards lit with a proxy mesh's normals

### Takeaway
t3ssel8r spawns one camera-facing leaf sprite on each vertex of a hidden crown mesh and copies that vertex's normal to the sprite, so a crown shades as a few toon bands over a lumpy volume; the "jagged spheres" stay in the scene as shadow casters. Recreations use the same proxy-mesh idea with the grass shader, and stabilise it by moving shadow casting to the static proxy and stepping the leaf animation.

### Cited Findings

What t3ssel8r showed and said:

- First version (2020-11-08): "Some jagged spheres are used as shadow-casters and a bunch of randomly-placed leaf sprites are drawn over them, lit using the sphere normal. The initial results look ok, but still a bit too messy compared to artist results. I think I need to work on a more evenly-distributed sprite placement, perhaps using blue noise, like I did with the grass." — [t3ssel8r, "Procedural Pixel Art Trees" description](https://www.youtube.com/watch?v=pslJg8vpeHo)
- Next day: "Normals, sprite placement, and shading have been updated for a hopefully more convincing look. I also turned the grass and leaf sprite sheets into animations, and animated in the shader via UV-offset based on position and time". — [t3ssel8r, "Wind Animations" description](https://www.youtube.com/watch?v=JMhDEPIJths)
- The method as he later described it: "I spawn a leaf sprite on each vertex of the tree mesh and transfer the normals of the mesh to the sprite so the shading works. then I use a vertex shader to make the sprites face the camera." Also: "the game populates leaf sprites on all the vertices of the original mesh, and transfers the vertex normals to the sprites so that the lighting matches." — [t3ssel8r, comment replies on "Creating a Scene…"](https://www.youtube.com/watch?v=ERA7-I5nPAU)
- Leaves and grass share machinery: "the grass is just unity's terrain grass system, and the tree leaves are handled very similarly. both have custom shaders." — [t3ssel8r, comment reply on "Dynamic 3D Pixel Art Particle Lighting"](https://www.youtube.com/watch?v=0xJqzUHJ2fI)
- In rain, one listed layer is "randomized bobbing of the upward-facing leaves on trees". — [t3ssel8r, "Pixel Art Rain Shader" description](https://www.youtube.com/watch?v=ony4o3E0J20)
- The crown and rock meshes are made with a Blender modifier stack (subdivide or remesh → procedural displacement → planar decimate), no UVs or baked textures. He rejected metaballs as "too fiddly". — [t3ssel8r, comment replies on "Creating a Scene…"](https://www.youtube.com/watch?v=ERA7-I5nPAU)

What recreations do:

- Holland: "the shader is basically the same as the grass"; leaves are billboard instances placed by a custom multithreaded Poisson-disk sampler over the mesh surface (keeps ~10% of uniformly sampled points at a minimum radius). Cost note: "a bit expensive due to the number of billboard instances used for the leaves". — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Dylearn (2025-08-13): crown proxy built from stacked, flattened low-poly icospheres joined into one mesh; a MultiMesh spawns quads on its surface; leaf texture is a white silhouette with an alpha-scissor threshold; albedo is a flat green; shader starts from the same toon shader. Sizing trade-off: quads too big "clip through each other when moving the camera", too small need more instances and expose the spawning shape. — [Dylearn, "Creating stylized trees in Godot for my 3D pixel art game" (auto-transcript)](https://www.youtube.com/watch?v=8pBMvbwhcwE)
- Dylearn's stability fix: "having moving leaves cast shadows may result in deeper leaves flickering between light thresholds in our [toon] shader. The way I got around this was by unhiding the spawning mesh from earlier and setting it to shadow only while disabling shadows for the multimesh." — [Dylearn trees video](https://www.youtube.com/watch?v=8pBMvbwhcwE)
- Dylearn adds falling leaves as a particle system of quads with gravity and rotation, with the rotation centre offset as the leaf falls to fake turbulence. — [Dylearn trees video](https://www.youtube.com/watch?v=8pBMvbwhcwE)
- pxe-engine README: leaf sprites in clumps that "share a tilt so [the] leaves light together"; "The leaves move together on one 12 fps beat and turn between a few set poses, so neighbouring clusters do not shimmer against each other"; "Each leaf takes a whole toon band from its own tilted normal"; "The crown body sits a band darker than its leaves, so gaps read as depth." — [OlliePrentice/pxe-engine README](https://github.com/OlliePrentice/pxe-engine)
- A commercial Godot kit advertises a cel shader for foliage cards with vertex-shader wind sway and a texture atlas for variants (feature list as summarised by a fetch tool; no code). — [Brunich, itch.io](https://brunich.itch.io/3d-pixel-art-shadergame-kit-t3ssel8r-style-renderer)
- General (non-pixel-art) "fluffy tree" practice transfers normals from an enclosing sphere onto leaf cards, e.g. with Blender's Data Transfer modifier (reported via search summary of an Unreal forum thread, not read in full). — [Epic forums, "Stylized/Fluffy Tree style"](https://forums.unrealengine.com/t/stylized-fluffy-tree-style/625736)

### Inferences
- t3ssel8r's "transfer normals" is the same idea as spherised normals in stylised-foliage tutorials, but the source is the displaced, decimated crown mesh rather than a perfect sphere, which gives lumpier, clump-level banding.
- Unlike grass, each leaf keeps its own normal and (per t3ssel8r's wording) no statement says leaves are lit at a single root point; the one-flat-colour-per-sprite property follows from using one normal per sprite with hard toon bands.
- For a custom renderer this is scene-authored: a crown proxy mesh (also the shadow caster), an instance buffer of position + normal per leaf, and the grass shader with a different sprite. Using the proxy as the only shadow caster is both the documented t3ssel8r setup and the documented fix for band flicker.
- Outline treatment of leaves is not documented by any source; with leaves alpha-tested into depth, a depth-only silhouette test would outline the crown's ragged edge and a normal test would fire between adjacent leaves with different normals.

### Gaps
- No source states how outlines treat foliage (excluded, depth-only, or masked). t3ssel8r's videos show it but he did not describe it.
- Leaf sprite pixel sizes, counts per tree, and whether leaf positions are texel-snapped are not published by t3ssel8r.
- Cyanilux, Minions Art and Kristof Dedene fluffy-tree write-ups were not retrieved in this pass; nothing found ties them specifically to the pixel-art variant.

## Water: mirrored-camera reflection, texel-aligned refraction, one-pixel shore highlight

### Takeaway
t3ssel8r's water is three things: a one-pixel highlight drawn where the scene depth behind a water texel is about one pixel deeper than the water (the shoreline and around anything standing in it), a planar reflection from a second orthographic camera mirrored about the water plane blended with a refraction of the scene displaced horizontally by a screen-space, pixel-perfect displacement map, and small wiggling marks on the surface. The reflection needs a second scene render; the highlight and refraction are screen-space and need only scene colour and depth.

### Cited Findings

What t3ssel8r showed and said:

- "The most striking part of pixel art water is the sharp highlight at the edge of the water. I am accomplishing this again using the depth pass, and drawing the highlight only if the depth of the background is 1 pixel behind the depth of the water texel being shaded. This method isn't perfect, but does result in nice looking edges most of the time. The rest of the effect is sold by a screenspace pixel-perfect horizontal displacement map for refraction wiggles, and some wiggling particles on the surface of the water." — [t3ssel8r, "3D Pixel Art Water Shader" description, recorded 2020-10-18](https://www.youtube.com/watch?v=-E0QaU70twc)
- Reflections: "a custom orthographic light probe is generated for the water surface, which captures the reflection from the perspective of the viewer. The water shader then blends this reflection with the refraction for a final look. The artist can control the blending colors and transparencies in order to fine tune the effect in different lighting conditions." — [t3ssel8r, "Realtime Reflections in a 3D Pixel Art Scene" description](https://www.youtube.com/watch?v=_0PpBepvjFk)
- What the "light probe" is: "essentially just a second camera mirrored about the water surface plane, with the same camera intrinsics as the view camera. It's a pretty popular method." Asked how the reflection displacement avoids distorting at object intersections: "I think I referenced the catlike coding tutorial on water reflections". — [t3ssel8r, comment replies on "Realtime Reflections…"](https://www.youtube.com/watch?v=_0PpBepvjFk)
- Everything is procedural, so the water level can move: "all of the aesthetics of the water are entirely procedural and generated in realtime, it's possible to update the water level dynamically". — [t3ssel8r, "Nighttime Dynamic Pixel Art Water Level" description](https://www.youtube.com/watch?v=a0Sv5xqvmzU)
- Rain ripples are "a texture on the water surface itself", unlike the screen-space rain layers. — [t3ssel8r, comment reply on "Pixel Art Rain Shader"](https://www.youtube.com/watch?v=ony4o3E0J20)
- He will not share source: "I'm not at liberty to share any of the source for this project at this time." The water video was made on Unity's built-in pipeline; he later moved to a custom SRP. — [t3ssel8r, comment replies on "3D Pixel Art Water Shader"](https://www.youtube.com/watch?v=-E0QaU70twc)

Reference maths t3ssel8r pointed to (Catlike Coding, Unity built-in pipeline):

- Refraction offset from a normal map, corrected for aspect, faded by depth difference and snapped to texel centres. Key lines: `float2 uvOffset = tangentSpaceNormal.xy * _RefractionStrength;`, `uvOffset.y *= _CameraDepthTexture_TexelSize.z * abs(_CameraDepthTexture_TexelSize.y);`, `uvOffset *= saturate(depthDifference);`, `uv = AlignWithGrabTexel((screenPos.xy + uvOffset) / screenPos.w);`; the snap is `(floor(uv * _CameraDepthTexture_TexelSize.zw) + 0.5) * abs(_CameraDepthTexture_TexelSize.xy)`. Underwater fog: `float fogFactor = exp2(-_WaterFogDensity * depthDifference); return lerp(_WaterFogColor, backgroundColor, fogFactor);`. A refracted sample that lands on geometry in front of the water has negative depth difference, so `saturate(depthDifference)` zeroes the offset there and depth is re-sampled at the corrected UV. (Lines extracted by a fetch tool from the tutorial; the function is built across several sections there.) — [Catlike Coding, "Looking Through Water"](https://catlikecoding.com/unity/tutorials/flow/looking-through-water/)

What recreations do — David Holland:

- "the particulars of making a pixel-perfect water shader with refraction and orthographic planar reflections was quite the challenge." — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Refraction reads the screen texture, which in stock Godot lacked outlines because outlined objects ended up in the transparent pass; he modified the engine (removed shader-language checks on depth/normal texture access and moved back-buffer copies) so "outlines were now visible below water". — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Wave marks: "world-space, view-aligned, horizontal lines for the little animated waves", driven by one procedural texture made in Material Maker, "utilising all the color channels for aspects of direction, variance, and timing". — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Reflections: "I couldn't get screen-space reflections looking good, so I decided to go with planar reflections", adapted from [eldskald's Unity planar reflections](https://github.com/eldskald/planar-reflections-unity); needed a custom projection on the reflecting camera (Godot [PR 84454](https://github.com/godotengine/godot/pull/84454)), using the oblique near-plane matrix for orthographic cameras from [Aras Pranckevičius](https://aras-p.info/texts/obliqueortho.html) (theory: [Lengyel](https://www.terathon.com/lengyel/Lengyel-Oblique.pdf)). "After that, I render the camera to a viewport and slap the texture onto the water plane." — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- His listed water references: Roystan's toon water, Catlike Coding's "Looking Through Water", paddy-exe's "Stylized Water with DepthFade", Bramwell's Godot 4 water tutorial. — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)

What recreations do — others:

- Dylearn: "Water shader using an oblique camera projection for reflections." (22-second clip, no code.) — [Dylearn, "3D pixel art water shader", 2024-11-04](https://www.youtube.com/watch?v=PlUNS6WmzEI)
- Roystan's toon water (the common base for foam and depth colour), verbatim — [Roystan, "Toon Water Shader"](https://roystan.net/articles/toon-water/); [IronWarrior/ToonWaterShader, Assets/Shaders/ToonWater.shader](https://github.com/IronWarrior/ToonWaterShader):

```hlsl
float existingDepth01 = tex2Dproj(_CameraDepthTexture, UNITY_PROJ_COORD(i.screenPosition)).r;
float existingDepthLinear = LinearEyeDepth(existingDepth01);
float depthDifference = existingDepthLinear - i.screenPosition.w;

float waterDepthDifference01 = saturate(depthDifference / _DepthMaxDistance);
float4 waterColor = lerp(_DepthGradientShallow, _DepthGradientDeep, waterDepthDifference01);

float3 existingNormal = tex2Dproj(_CameraNormalsTexture, UNITY_PROJ_COORD(i.screenPosition));
float3 normalDot = saturate(dot(existingNormal, i.viewNormal));
float foamDistance = lerp(_FoamMaxDistance, _FoamMinDistance, normalDot);
float foamDepthDifference01 = saturate(depthDifference / foamDistance);

float surfaceNoiseCutoff = foamDepthDifference01 * _SurfaceNoiseCutoff;

float2 distortSample = (tex2D(_SurfaceDistortion, i.distortUV).xy * 2 - 1) * _SurfaceDistortionAmount;
float2 noiseUV = float2((i.noiseUV.x + _Time.y * _SurfaceNoiseScroll.x) + distortSample.x, 
(i.noiseUV.y + _Time.y * _SurfaceNoiseScroll.y) + distortSample.y);
float surfaceNoiseSample = tex2D(_SurfaceNoise, noiseUV).r;

// float surfaceNoise = surfaceNoiseSample > surfaceNoiseCutoff ? 1 : 0;
float surfaceNoise = smoothstep(surfaceNoiseCutoff - SMOOTHSTEP_AA, surfaceNoiseCutoff + SMOOTHSTEP_AA, surfaceNoiseSample);
```

  Defaults: shallow `(0.325, 0.807, 0.971, 0.725)`, deep `(0.086, 0.407, 1, 0.749)`, `_DepthMaxDistance = 1`, `_SurfaceNoiseCutoff = 0.777`, `_SurfaceDistortionAmount = 0.27`, `_SurfaceNoiseScroll = (0.03, 0.03)`, `_FoamMaxDistance = 0.4`, `_FoamMinDistance = 0.04`, `SMOOTHSTEP_AA 0.01`. The commented-out hard comparison is the non-anti-aliased form. — [Roystan](https://roystan.net/articles/toon-water/)
- A Godot "pixel art water shader" (taillight-games, Sept 2024; N64-flavoured, not a t3ssel8r recreation) quantises its normal-map UVs to texels with `round_to_pixel(vec2 i, int width)` — `denom = 1.0 / float(width); _x = i.x + abs(mod(i.x, denom) - denom);` — and takes foam from a red-channel mask rendered by a separate top-down orthographic camera; it has no reflection pass. — [godotshaders.com](https://godotshaders.com/shader/pixel-art-water-shader/); [taillight-games repo](https://github.com/taillight-games/godot-4-pixelated-water-shader)
- pxe-engine README: "a second pass draws everything above the water plane mirrored (meshes and leaves, not grass), clipped and scissored to the pond's area on screen"; the water pass reads a copy of the scene and its depth; "the shallows show the pond bed darkly through a blue tint, deeper water shows the reflection… with a one-pixel ripple, and a thin light contact line traces the shore and everything standing in the water." — [OlliePrentice/pxe-engine README](https://github.com/OlliePrentice/pxe-engine)
- The Brunich Godot kit lists pixelated floor reflections and torch lights whose position drifts so that specular highlights on nearby water and brick shift (feature list as summarised by a fetch tool; wording not verbatim). — [Brunich, itch.io](https://brunich.itch.io/3d-pixel-art-shadergame-kit-t3ssel8r-style-renderer)

### Inferences
- t3ssel8r's shore highlight is a binary, one-texel test on depth difference (highlight if the background is roughly one pixel's worth of depth behind the water), which is the hard-edged, fixed-width counterpart of Roystan's `depthDifference / foamDistance` ramp. With an orthographic camera at a fixed pitch, "one pixel behind" corresponds to a fixed world-space depth step, so the line is one texel wide wherever the bed slopes away at a moderate angle and widens on very shallow slopes ("This method isn't perfect").
- "Screenspace pixel-perfect horizontal displacement" reads as: offset only the x coordinate of the refraction (and probably reflection) lookup by a whole number of texels taken from a scrolling map, i.e. the Catlike `AlignWithGrabTexel` idea restricted to horizontal integer shifts. No source confirms the integer rounding step explicitly beyond the words "pixel-perfect".
- Classification for a custom Metal renderer: shoreline highlight, depth-based tint and refraction wiggle are screen-space (need a copy of scene colour and depth taken before water is drawn, at the low resolution). The planar reflection needs a second render of the scene with a mirrored view matrix at the same low resolution and an oblique near plane (or a clip plane) at the water height. The water surface itself is scene-authored (a plane and a level), and surface ripples/wave marks are textures mapped on that plane in world space.
- Because the reflection camera shares the main camera's orthographic intrinsics, the mirrored image lands on the same texel grid as the main view, which is why the reflection stays pixel-aligned without extra filtering.
- Order matters: water must sample a scene colour that already includes outlines if outlines should show through the water (Holland's engine patch exists for exactly this), which implies either outlining before water or running a second outline pass.

### Gaps
- t3ssel8r gave no numbers: reflection/refraction blend weights, displacement amplitude in texels, scroll speeds, or the form of the "wiggling particles on the surface".
- No recreation publishes code for the one-pixel depth highlight or the integer-texel displacement; Holland describes his water but has not released the shader (his repo was promised for outlines only).
- How t3ssel8r handles the reflection of grass and billboards (which face the main camera) is not stated; pxe-engine simply omits grass from the mirror pass.
- Imgur gallery "Creating a Pixel Art Scene in Realtime 3D" by t3ssel8r (cited by Holland) could not be fetched.

## Cloud shadows: scrolling noise evaluated in the lighting, clamped before the toon step

### Takeaway
In every source the cloud shadow is a term in the surface lighting evaluated from world position, not a post-process: t3ssel8r projects a scrolling, evolving fractal noise from the sun's direction and combines it with the sun's shadow (he confirms a light-cookie-style setup), and recreations take `min(diffuse, cloud)` before quantising to toon bands, which is what makes the cloud edge a hard step. t3ssel8r additionally blends a "flat relief" projection with the true world-space one so shadows do not wrap over object edges.

### Cited Findings

What t3ssel8r showed and said:

- The design problem and his answer: "1. A purely screenspace approach looks great, but does not behave consistently when the camera perspective changes 2. A purely worldspace approach is stable to camera rotation, but looks artistically inconsistent, and betrays the core 3D engine when the shadows roll over the edge of any object. The solution is a clever mix of the two approaches, by building a worldspace formulation which assumes the world is a flat relief, and blending it with the physically correct worldspace formulation. The method is similar in spirit to normal smoothing in toon shaders for shading character faces in anime-styled rendering. The clouds themselves are rendered using a 3D FBM that scrolls in space and evolves over time." — [t3ssel8r, "Cloud Shader with a Pixel Art Aesthetic" description, recorded 2020-10-17](https://www.youtube.com/watch?v=_uxV9R3JrXo)
- Where it is evaluated: "it's mostly just a multiscale noise (fractal noise) that gets projected onto the geometry from the direction of the sun and evaluated in a fragment shader where it gets combined with the sun's shadow. There are a few other esoteric details to get it to look nice." — [t3ssel8r, comment reply on "Creating a Scene…"](https://www.youtube.com/watch?v=ERA7-I5nPAU)
- A commenter guessed "a directional light with an animated light cookie which the shadowmap may also use"; reply: "You're right about the light cookie for the clouds." — [t3ssel8r, comment reply on "God Rays in 3D Pixel Art Game Engine"](https://www.youtube.com/watch?v=fSNdZ82I-eQ)
- Quantisation happens after lighting: "the first step after initial computation of the lighting is to match luminance to the object's palette. It's similar to the shading technique in wind waker", with "material sliders to adjust the quantization thresholds for each object." — [t3ssel8r, comment replies on "Creating Particle Effects Without Particles"](https://www.youtube.com/watch?v=39A0n24PX8g)

What recreations do:

- Holland: "The cloud shadows are implemented as a noise texture set up as a global shader uniform and incorporated into the lighting model via convenient shader includes. I have a get_cloud_attenuation(some_world_pos) function to abstract away the cloud projection." — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Dylearn's include, verbatim (project the shaded point along the light direction to a cloud plane at height `cloud_world_y`, sample one noise texture twice with diverging scroll directions, multiply, apply contrast and threshold, clamp to a floor) — [clouds.gdshaderinc](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/clouds.gdshaderinc):

```glsl
float get_cloud_noise(vec3 world_pos) {
	float t = (cloud_world_y - world_pos.y) / light_direction.y;
	vec3 hit_pos = world_pos + t * light_direction;
	float inv_scale = 1.0 / cloud_scale;
	
	//// Non-repeating clouds
	// Rotate wind noise direction left and right
	vec2 cloud_direction1 = rotate_vec2(cloud_direction, cloud_diverge_angle);
	vec2 cloud_direction2 = rotate_vec2(cloud_direction, -cloud_diverge_angle);
	// Scroll noises using time
	vec2 cloud_time_direction1 = TIME * cloud_speed * normalize(cloud_direction1);
	vec2 cloud_time_direction2 = TIME * cloud_speed * normalize(cloud_direction2);
	// Sample noise value (change speed and scale of 2nd one to avoid obvious repeating of texture)
	float cloud_sample1 = texture(cloud_noise, hit_pos.xz * inv_scale + cloud_time_direction1).r;
	float cloud_sample2 = texture(cloud_noise, hit_pos.xz * (inv_scale * 0.8) + (cloud_time_direction2 * 0.89 * PI / 3.0)).r;
	// Combine noise samples
	float cloud_sample = (cloud_sample1 * cloud_sample2);
	float light_value = clamp(cloud_sample + cloud_threshold, 0.0, 1.0);
	...
	light_value = (light_value - 0.5) * cloud_contrast + 0.5;
	light_value = clamp(light_value + cloud_threshold, cloud_shadow_min, 1.0);
	return light_value;
}
```

- How it enters lighting (same three lines in the toon, floor and grass shaders): `if (LIGHT_IS_DIRECTIONAL) { ... float light_value = get_cloud_noise(vertex_world_pos); diffuse_amount = min(diffuse_amount, light_value); }` followed by the `ceil(diffuse_amount * cuts)` step. Grass passes the instance origin, so a whole tuft switches at once. — [ToonShader.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/ToonShader.gdshader); [Grass.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/Grass.gdshader)
- Dylearn demo parameters: `cloud_contrast = 3.845`, `cloud_direction = (0, -1)`, `cloud_diverge_angle = 20.0`, `cloud_scale = 40.0`, `cloud_speed = -0.01`, `cloud_threshold = 0.27`, `cloud_shadow_min = 0.2`, `cloud_world_y = 50.0`; the noise texture is seamless. — [Demo.tscn](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Scenes/Demo.tscn)
- Dylearn's earlier approach and why he dropped it: "I used a large quad with a noise texture to cast shadow onto my scene… This had its limitations though with camera clipping and finite size". — [Dylearn grass video](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- bababuyyy ports the same function to HLSL (adds a horizon guard `if (abs(_CloudLightDirection.y) < 0.05f) return 1.0f;` and a final `pow(lightValue, _CloudPower)`). Script defaults: scale 50, cloud height 20, speed 0.02, contrast 2, threshold 0.3, direction (1, 0), shadow min 0.3, diverge 10°, power 1. README starting values: "Scale 60, Contrast 3, Threshold 0.4, ShadowMin 0.3". — [ToonLit.shader](https://github.com/bababuyyy/unity-isometric-pixel-pipeline/blob/f08bc6bf34b81c265171972610b23a8ef7c8d019/Assets/Shaders/ToonLighting/ToonLit.shader); [CloudShadowManager.cs](https://github.com/bababuyyy/unity-isometric-pixel-pipeline/blob/f08bc6bf34b81c265171972610b23a8ef7c8d019/Assets/Scripts/Systems/CloudShadowManager.cs); [README](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)
- bababuyyy fixes the projection direction instead of following the sun: "Using a dynamic `_CloudLightDirection` driven by the sun angle causes shadow compression and stretching at low sun angles — mathematically correct, visually wrong for pixel art." Recommended fixed direction `(0.2, -1, 0.2)`. — [bababuyyy README](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)
- Known limitation of clamp-before-step: "Under heavy cloud shadow, toon stepping bands can collapse because the cloud shadow clamps the diffuse value before toon stepping occurs." — [bababuyyy README](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)
- three.js (pixel3d) multiplies the direct light colour by a thresholded two-octave value noise: `vec2 p = worldPos.xz * 0.15 + vec2( uCloudTime * 0.05, uCloudTime * 0.02 ); float n = valueNoise( p ) * 0.65 + valueNoise( p * 2.3 ) * 0.35; return mix( 1.0, 0.35, smoothstep( 0.58, 0.6, n ) );`, patched into each material's lighting. — [zungbt/pixel3d, src/sky.js](https://github.com/zungbt/pixel3d)
- A Godot blog series on the same topic has a "Cloud Shadows" post next to its god-ray posts (listed in the site navigation; body not retrieved). — [cclarke-magrab blog](https://blog.cclarke-magrab.me/blogs/graphics/god-rays-02)

### Inferences
- Answer to "light shader or post-process": light shader, in world space, in all documented cases. The reason is structural: the cloud term must be combined with N·L and the sun shadow before the palette/toon quantisation, and grass must evaluate it at the tuft root. A post-process that darkens the finished image using reconstructed world position would multiply already-quantised colours and produce off-palette tones, and would cut through grass tufts rather than switching whole tufts.
- A deferred-style variant is possible in a renderer that keeps per-pixel world position (from depth) and applies toon quantisation in a later full-screen lighting pass: the cloud lookup can then live in that pass. Grass would still need its root position, not its fragment position, written to the buffer the pass reads.
- The hard cloud edge in recreations is produced by the toon step itself, steepened by the contrast multiplier (2–4) around 0.5; the floor value (0.2–0.3) decides which band a fully clouded surface falls into.
- t3ssel8r's "flat relief" blend likely means evaluating the noise at the point's position projected to a reference ground height (so a pillar's side and top receive the shadow of the ground beneath them) mixed with the true projected position; he gives no formula or blend weight. Dylearn's and bababuyyy's versions are the "physically correct" half only, with bababuyyy's fixed projection direction being a partial move toward the flat formulation.
- Cost for a custom renderer: one or two texture fetches per shaded fragment plus a handful of uniforms; no geometry.

### Gaps
- t3ssel8r's flat-relief formulation, blend factor, FBM octave count, scroll speed and threshold are unpublished; "a few other esoteric details" are not explained.
- Whether his cloud term is thresholded on its own before being combined with the sun shadow, or only through the palette match, is not stated.
- Holland's `get_cloud_attenuation` body is not published.

## Volumetric light, god rays and fog

### Takeaway
t3ssel8r's god rays are not ray-traced: a stack of planes parallel to the sun direction is drawn (as full-screen quads moved in the vertex shader), each fragment's world position on its plane is tested against the sun's shadow map, and lit fragments add a hard-edged tint; strength follows camera angle, time of day and rain density. Holland rebuilt this first as instanced quads and then as one full-screen pass that marches over mathematically defined planes (at least 10 planes, about 1.7 ms at 640×360 on a GTX 1060 laptop). Fog appears in t3ssel8r's work only as a depth-based fog tying a perspective background to the orthographic foreground; no source documents stepped fog bands.

### Cited Findings

What t3ssel8r showed and said:

- "Using the light-space shadow map of the sun, I can project some quads on the scene to compute sunbeams (god rays) with just some texture sampling, without the need to do any raycasting or raytracing. This effect can then be modulated by the camera angle, time of day, and rain density, to create some pretty nice atmospheric effects. Hard edges on the rays helps to preserve the crisp, pixel art aesthetic." — [t3ssel8r, "God Rays in 3D Pixel Art Game Engine" description, recorded 2021-01-23](https://www.youtube.com/watch?v=fSNdZ82I-eQ)
- "it's just a regular vertex+fragment shader that projects fullscreen quads which sample the depth and light-space shadowmap, and colors based on shadowing, view normal, light direction, and screen position." — [t3ssel8r, comment reply on "God Rays…"](https://www.youtube.com/watch?v=fSNdZ82I-eQ)
- Orientation: "they are parallel to the light actually, but there's no need to use compute shaders. vertex shader is enough to manipulate vertex locations." — [t3ssel8r, comment reply on "God Rays…"](https://www.youtube.com/watch?v=fSNdZ82I-eQ)
- "what I'm sampling is the light space depth map (maybe what you refer to as shadow map) based on world-space coordinates of a series of parallel planes aligned with the light direction to test whether each position is shadowed." — [t3ssel8r, comment reply on "God Rays…"](https://www.youtube.com/watch?v=fSNdZ82I-eQ)
- The god rays are a screen-space pass in his pipeline, and other effects ride on it: "I already need to apply an entire screenspace effect to produce the god rays, so it's just an additional texture fetch in that shader". Dust motes are masked by the beams: "I modulate the particle brightness by the beams of sunlight in the game." — [t3ssel8r, comment reply and narration, "Creating Particle Effects Without Particles"](https://www.youtube.com/watch?v=39A0n24PX8g)
- First public clip: "sunbeams after the rain (realtime god rays)". — [t3ssel8r on X, 2021-01-24](https://twitter.com/t3ssel8r/status/1353138706790539266)
- Fog: in the parallax setup (a perspective camera for distant geometry meeting an orthographic camera for near geometry, "2 cameras with frustums that meet so the far clip of one matches the near clip of the other"), "A depth-based fog helps tie the scene together." Rain includes "mist blowing around the scene" as a layer. — [t3ssel8r, "Parallax Effect for 3D Pixel Art Engine" description and reply](https://www.youtube.com/watch?v=cCUCMBmc9yQ); [t3ssel8r, "Pixel Art Rain Shader" description](https://www.youtube.com/watch?v=ony4o3E0J20)

What recreations do — David Holland:

- First version: planes in point-normal form "implemented… as a number of instanced quads"; he notes this is the same idea as shell texturing. — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Intersections: "The planes would create clearly defined intersections with terrain and objects, so I implemented a depth-fade to slowly de-emphasize their appearance the closer to objects they were." The depth fade then outlined grass tufts, so he box-blurred the depth texture. — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Cost and numbers: "I needed a blur radius of ~7 pixels and at least 10 planes for the effect to work. Even at 640x360, this was just way too expensive" when blurred per plane; rewritten "as a single post-processing effect. I would define the planes entirely in the shader, and raymarch into the scene, testing depths, and sampling shadows"; final cost "~1.7ms on my 1060 laptop". This relied on a `sample_directional_shadow()` function he added to Godot's source. — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- The marching step in his words: "there is a mathematically defined plane in world space that is parallel to the sun direction; in view space, using the x/y coords of the current fragment, I solve for z to get… a point on the plane; I check the shadow attenuation at that point (using a custom Godot shader language function), coloring the fragment if lit; then ray march a few more times using a defined gap to create the layers of light." — [David Holland on Bluesky, 2025-05-25](https://bsky.app/profile/davidhol.land/post/3lpxxvmmeck2y)
- His verdict on value: "this is still an expensive effect… but it makes such a drastic improvement to the overall look of the scene, it must be justified." — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)

What recreations do — others:

- Dylearn: "Using multimeshed planes parallel to the direction of the light, you can create a decent looking godray effect. This isn't perfect however". A separate clip uses "Fake godrays made using a cone mesh with shaders." — [Dylearn, "3D pixel art godrays in godot", 2024-11-04](https://www.youtube.com/watch?v=7nrOzgK6gxE); [Dylearn, "duck nest with fake godrays"](https://www.youtube.com/watch?v=-NhJjDy7cO4)
- Carson Clarke-Magrab (Godot 4.3 beta, June 2024) places billboard quads by hand, stretches their top edge toward the sun in the vertex shader (`stretch_amount = 30.0`), and multiplies alpha by scene-depth proximity, camera distance, the sun shadow map and a scrolling stripe noise. Core lines, verbatim — [God Rays - Part 2](https://blog.cclarke-magrab.me/blogs/graphics/god-rays-02):

```glsl
void light() {
	if(LIGHT_IS_DIRECTIONAL) {
		vec2 ndc = (2.0f * FRAGCOORD.xy - VIEWPORT_SIZE.xy) / VIEWPORT_SIZE.xy;
		vec4 fragment_view = INV_PROJECTION_MATRIX * vec4(ndc.x, ndc.y, FRAGCOORD.z, 1.0);
		fragment_view.xyz /= fragment_view.w;
		ALPHA *= sample_directional_shadow(LIGHT_INDEX, fragment_view.xyz);
	}
	DIFFUSE_LIGHT = vec3(1, 1, 1);	// Prevent shading
}
...
	ALPHA *= clamp((fragment_depth - scene_depth) * god_ray_depth_strength, 0.0f, 1.0f);						// Scene Depth
	ALPHA *= smoothstep(god_ray_camera_cutoff, god_ray_camera_falloff, max(linear_fragment_depth, 0.0f));		// Camera Distance
	ALPHA *= texture(god_ray_stripe_noise, vec2(UV.x, (TIME * god_ray_stripe_speed) + (_node_position.x))).r;	// Stripes
```

  Defaults: `god_ray_depth_strength = 0.3`, `god_ray_camera_cutoff = 0.25`, `god_ray_camera_falloff = 1.0`, `god_ray_stripe_speed = 0.2`. `sample_directional_shadow` and `LIGHT_INDEX` are engine modifications ("As of writing this, Godot does not support the ability to query shadow maps"). — [God Rays - Part 2](https://blog.cclarke-magrab.me/blogs/graphics/god-rays-02)
- pxe-engine README: "In the post pass the air in front of each pixel is cut into 32 level slices from the ground to the treetops, and each slice is one lookup in the shadow map… The share of lit air is cut into three hard steps of warm haze, so the beams keep crisp pixel-art edges, and each pixel's slices are offset by a world-anchored pattern so the steps never line up into streaks." Light is gated by "a tiling pattern fixed in the light's own space" standing in for a canopy above the frame; rays are strong at low sun, strengthened by drizzle and removed in heavier rain. — [OlliePrentice/pxe-engine README](https://github.com/OlliePrentice/pxe-engine)
- Robert-K's Godot project lists "Stylized volumetric godrays" among three features (screenshots only). — [Robert-K/godot-3d-pixel-art](https://github.com/Robert-K/godot-3d-pixel-art)
- Ground fog in the three.js example is a per-material term by absolute height with drifting noise: `float layer = exp( -0.5 * max( worldPos.y, 0.0 ) );` … `return uFogAmount * layer * mix( 0.45, 1.0, n ) * 0.5;`, mixed toward a day colour `0xdfe6ea` or night colour `0x323c58`. It is not stepped. — [zungbt/pixel3d, src/sky.js](https://github.com/zungbt/pixel3d)

### Inferences
- The effect needs three inputs that a low-resolution renderer with shadow mapping already has: scene depth, the sun's shadow map with its light-space matrix, and the camera matrices. Given those, it is a pure post-process (one full-screen pass at the art resolution) and can be added to any scene with a shadowed directional light. It needs no scene-authored geometry, but it only produces shafts where something casts shadows into the air — t3ssel8r's forest and pxe-engine's off-screen "canopy" pattern both supply occluders above the frame; a light cookie on the sun does the same job.
- The pixel-art look comes from (a) evaluating at the art resolution, (b) a binary lit/shadowed test per plane so each plane contributes a hard-edged layer, and (c) few planes, so the accumulated brightness takes only a small number of discrete values. pxe-engine makes (c) explicit by quantising the lit fraction to three steps; t3ssel8r only says "Hard edges on the rays".
- Plane-based sampling (planes parallel to the light, a fixed gap apart) differs from an ordinary view-ray march with fixed step length: the sample positions are fixed in world space relative to the light, so beams do not crawl when the camera pans. This is consistent with Holland solving for the plane point from the fragment's view-space x/y each step.
- Soft intersection with geometry is a real issue: Holland needed a depth fade plus a ~7 px depth blur because alpha-tested grass in the depth buffer was being outlined by the fade. A renderer whose grass does not write depth avoids that particular artefact.
- Dithered or noise-jittered ray marching is not described by t3ssel8r or Holland; pxe-engine's "world-anchored pattern" offset is the only documented jitter and it is anchored in world space, not screen space.

### Gaps
- No source documents depth fog quantised into stepped bands for this style; t3ssel8r mentions only "a depth-based fog" and "mist". Whether his fog is banded is unknown.
- t3ssel8r's plane count, spacing, ray colour, and the exact use of "view normal, light direction, and screen position" in the colouring are not given.
- Holland's Bluesky thread includes a diagram that was not retrieved (text only).
- Whether t3ssel8r's rays are composited before or after outlines is not stated.

## Particles, rain, snow, fireflies, falling leaves and wind streaks

### Takeaway
t3ssel8r's weather and ambient particles are mostly not particles: they are small tiling, looping textures authored with one-pixel, un-anti-aliased sprites, sampled in the existing post-process pass and scrolled against camera translation so they appear embedded in the world. This works because an orthographic camera turns any camera translation into a uniform screen shift; it degrades when the camera rotates. Effects that need real particles (fire) are simulated normally, drawn to a buffer, and colour-quantised in post, with sub-parts animated at different low frame rates.

### Cited Findings

What t3ssel8r showed and said:

- The core argument: "As isometric cameras don't have any foreshortening, translational camera motions only result in bulk translational movement of the particles on screen. This means that particles can be entirely prerendered to an animated texture… The only requirement is that it tiles perfectly in space, and loops perfectly in time." — [t3ssel8r, "Creating Particle Effects Without Particles" narration (auto-captions), 2021-04-29](https://www.youtube.com/watch?v=39A0n24PX8g)
- Authoring recipe: "In After Effects, I create a 30fps 128x128 composition, and configure a particle system to emit uniformly within a flat plane at a constant rate over time for a total of 64 frames. As this is a pixel art effect, I create a white square particle, set the size to be a single pixel, and disable anti-aliasing. I then have the particles fade in and out of existence". Tiling in space: four clones of the emitter offset to the four corners. Looping in time: duplicate the composition and offset one copy by 64 frames. Limit: "particles do not travel a span of more than 128 pixels over their lifetime, or live for longer than 64 frames." Result: 64 frames of 128×128 "fits within a 1024x1024 texture sheet". — [t3ssel8r, same video](https://www.youtube.com/watch?v=39A0n24PX8g)
- Runtime: "The only thing left is to move the texture on screen depending on the movement of the camera to give the illusion that the particles are embedded in the world… replacing them with a single UV calculation and texture fetch." The particle plane must be orthographic in the authoring tool so particles stay in the plane they were born in (description note). — [t3ssel8r, same video and description](https://www.youtube.com/watch?v=39A0n24PX8g)
- Cost: "it's just part of my existing post-processing shader, so the cost is simply the cost of sampling an additional texture"; "Pixel art also helps here, since my game resolution is only 360p". — [t3ssel8r, comment replies on the same video](https://www.youtube.com/watch?v=39A0n24PX8g)
- Rain is eight layers: "1. streaks representing rain drops 2. splashes on all gently-sloped ground 3. spatter on the top edges of objects on screen 4. ripples in the water 5. mist blowing around the scene 6. randomized bobbing of the upward-facing leaves on trees 7. lightning flashes (with sharp shadows) 8. color grading". "Most of the effects are built on the GPU using a few tiling/looping textures and a single post-processing draw call… The downside is that the effect does not show well while the camera is rotating." — [t3ssel8r, "Pixel Art Rain Shader" description, recorded 2020-11-30](https://www.youtube.com/watch?v=ony4o3E0J20)
- "the raindrops, ground splashes, etc are just screenspace textures. The water ripples are a texture on the water surface itself. Intensity just controls average opacity of the textures (but local regions can be completely opaque or transparent)". — [t3ssel8r, comment reply on "Pixel Art Rain Shader"](https://www.youtube.com/watch?v=ony4o3E0J20)
- Fire: "a typical game-engine procedural particle-based fire… rendered to a buffer and then post-processed onto the viewport with a color quantization shader… this torch flame effect [runs] on only 100 active particles. Different parts of the fire (core, flames, embers) run at different frame rates to emulate a hand-animation look." — [t3ssel8r, "Procedural Pixel Art Fire" description, recorded 2020-11-23](https://www.youtube.com/watch?v=erQ8PvxIjS8)
- Viewer criticism he accepted: the fire's saturation makes it "look glued on like a sticker" — "you're right, the colors need some more work". — [t3ssel8r, comment reply on "Procedural Pixel Art Fire"](https://www.youtube.com/watch?v=erQ8PvxIjS8)

What recreations do:

- Holland: "A lot of the work in 3D pixel art is getting 3D effects to look 2D (surprise). So it's nice to put some actual 2D effects in there to really sell it." He uses Pixel Composer "to generate perfectly tiling and looping animated particle textures for things such as rain, water splashes, and dust particles", and refers to these as "screen space particles". — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Dylearn: falling leaves as a real particle system of quads under gravity, rotated with an offset rotation centre. — [Dylearn trees video](https://www.youtube.com/watch?v=8pBMvbwhcwE)
- pxe-engine README: rain is "sparse one-pixel streaks in two layers that hold still and are redrawn about ten times a second, for a stepped, low-frame-rate flicker, leaning with the wind"; "occasional three-stage splashes (a dot, a little crown, two droplets)"; "Splashes are hashed on cells of the surfaces themselves, rebuilt from depth, and the two streak layers drift at their own depths as the camera turns, so the rain stays with the world as the camera pans or turns." Fire: "about a hundred particles drawn as soft discs into a heat buffer, which the post pass cuts into three flat colours", core at 8 fps, flames at 12, embers at 10; embers are "single red pixels". Fireflies: "about forty… Each lit one is a pale yellow-green pixel or two in a faint halo, drawn into the fire's heat buffer and depth-tested against the scene", paths and blinks "fixed functions of time". — [OlliePrentice/pxe-engine README](https://github.com/OlliePrentice/pxe-engine)
- three.js (pixel3d): fireflies are instanced cubes with `const SIZE = 0.075; // about one art pixel`, kept out of the pixel pass's depth-edge darkening. — [zungbt/pixel3d, src/fireflies.js](https://github.com/zungbt/pixel3d)

### Inferences
- The "whole texels, no sub-pixel shimmer" property is obtained at authoring time (1-pixel square particles, anti-aliasing off, in a texture whose texels map 1:1 to art pixels) and preserved at run time by scrolling the texture by the camera's on-screen displacement. Since t3ssel8r's camera is itself snapped to the art-pixel grid with the residual applied only at upscale ("the camera is aligned to a 'pixel'-sized grid by shifting it in xy of the view space. the error caused by this shift is then used to un-shift the resulting rendered image"), the scroll offset is naturally a whole number of art pixels if it is derived from the snapped camera position. He does not state this explicitly.
- This whole family (dust, rain streaks, splashes, mist, snow by extension) is screen-space/post-process and the cheapest to add to an existing low-res renderer: one tiling flipbook texture per layer, a UV offset from camera translation projected onto the view plane, optional masks from depth (so streaks hide behind near geometry), from normals (splashes "on all gently-sloped ground", spatter "on the top edges of objects") and from the god-ray term (dust visible only in beams).
- The method assumes an orthographic camera and translation only. For a perspective camera or a rotating one, the texture layers would need parallax per depth layer (pxe-engine drifts two streak layers "at their own depths as the camera turns") or real particles.
- The stepped look in time is explicit design: fire parts at different low frame rates (t3ssel8r), 10 Hz rain redraw (pxe-engine), 5 fps grass (Dylearn). Lowering update rate is the standard substitute for sub-pixel motion.
- For real particles (fireflies, embers, falling leaves), the documented choices are one-art-pixel primitives depth-tested against the scene, drawn either in the main pass or into a side buffer that is quantised in post.

### Gaps
- No source found for snow, wind streaks or falling leaves from t3ssel8r himself; snow and wind streaks have no documented recreation in this style either (searches returned only 2D weather assets).
- t3ssel8r does not say how splashes are restricted to "gently-sloped ground" or "top edges" (presumably the normals buffer and the edge detector, but that is not stated).
- The exact UV scroll formula (world units to texels, handling of camera height changes) is not given.
- Holland published no shader for his screen-space particles.

## Lighting specifics: stepped point lights, hard shadows, palette by time of day, post effects

### Takeaway
t3ssel8r quantises lighting per object against that object's palette right after the lighting calculation (he compares it to Wind Waker), adds dynamic point lights as a separate additive pass whose level is quantised to a preset number of steps and whose position and intensity are "wiggled at a very low framerate", uses ordinary shadow maps with hard edges, and changes time of day by interpolating whole material palettes (day, night, golden hour, twilight) by sun angle. No statement or recreation shows bloom in the look; the only post-upscale processing he documents is an anti-aliased pixel-art upscaling filter.

### Cited Findings

What t3ssel8r showed and said:

- Base shading: "shading is performed with a color ramp filter on a standard BRDF". — [t3ssel8r, "Pixel Art Block Shader" description, recorded 2020-10-05](https://www.youtube.com/watch?v=Lm5tRVNQxFs)
- Palette quantisation: "the first step after initial computation of the lighting is to match luminance to the object's palette. It's similar to the shading technique in wind waker." "there are material sliders to adjust the quantization thresholds for each object." — [t3ssel8r, comment replies on "Creating Particle Effects Without Particles"](https://www.youtube.com/watch?v=39A0n24PX8g)
- Point lights at night: "Dynamic lights are simulated using an additive lighting pass on the base shading, ignoring the color ramp. To help sell the aesthetic, the light position and intensity is wiggled at a very low framerate, and the lighting level is quantized to a preset number of levels, to provide the intentional banding effect typical in limited-palette pixel art." — [t3ssel8r, "Nighttime Lighting in a Pixel Art Scene" description, recorded 2020-10-05](https://www.youtube.com/watch?v=VEP4INri_1U)
- Many lights, deferred-style: "A quick and dirty light volume shader uses the existing depthnormals pass I'm rendering to compute some pixel-art appropriate approximation of deferred lighting without having to re-render any geometry… allowing for a lot more lights in scene without too much overhead. Just for fun, I also implemented a screenspace shadow option which raymarches the depth map. It may be useful for creating pixel-accurate contact shadows at higher light eccentricities." — [t3ssel8r, "Dynamic 3D Pixel Art Particle Lighting" description, recorded 2021-01-30](https://www.youtube.com/watch?v=0xJqzUHJ2fI)
- On dithering the light bands (viewer suggestion citing the INSIDE GDC talk): "good idea… I think will experiment with this when I get back to working on point lights". On moving lights breaking the illusion ("you should intentionally downgrade your graphics in the case of moving lights"): "good point. I think probably I was a bit overzealous for the sake of demoing the tech." — [t3ssel8r, comment replies on "Dynamic 3D Pixel Art Particle Lighting"](https://www.youtube.com/watch?v=0xJqzUHJ2fI)
- Shadows: "shadow maps." Lightning is rendered as "flashes (with sharp shadows)". — [t3ssel8r, comment reply on Grass Shader V2](https://www.youtube.com/watch?v=thUXblUXKeU); [t3ssel8r, "Pixel Art Rain Shader" description](https://www.youtube.com/watch?v=ony4o3E0J20)
- Time of day: "The material colors are blended by interpolating between different variants of the materials for day, night, golden hour, and twilight depending on the angle of the sun. This gives the artist full control over the color palette for specific sun angles, while making the day/night system itself entirely procedural." — [t3ssel8r, "Procedural Day/Night Cycle" description, recorded 2020-11-02](https://www.youtube.com/watch?v=YJSal0UocLY)
- Ambient occlusion was not in use in 2020: to a suggestion to add AO before quantisation, "I might play with some form of SSAO, or maybe fake larger scale AO." — [t3ssel8r, comment reply on "Procedural Day/Night Cycle"](https://www.youtube.com/watch?v=YJSal0UocLY)
- Edges take part in lighting: "light-aware edge coloration"; highlights are "some edge detection on the depth and normals of the viewport, and then shading based on the light." — [t3ssel8r, "Pixel Art Shader Updates" description](https://www.youtube.com/watch?v=ZsMHY4LDyRE); [comment reply on "3D Pixel-Art Terrain Authoring"](https://www.youtube.com/watch?v=mZjSmJ3dxHw)
- Post effects he names: colour quantisation of the fire buffer; rain "color grading"; a screen-space god-ray/particle pass; and, for final presentation, an anti-aliased upscaling filter ("rendering pixel art with anti-aliasing"), with all blending in linear colour: "modern engines do all operations in linear color space and only apply the display gamma at the end. that is also what happens here." — [t3ssel8r, "Procedural Pixel Art Fire" description](https://www.youtube.com/watch?v=erQ8PvxIjS8); ["Pixel Art Rain Shader" description](https://www.youtube.com/watch?v=ony4o3E0J20); ["Crafting a Better Shader for Pixel Art Upscaling" description and reply, 2023-05-26](https://www.youtube.com/watch?v=d6tp43wZqps)
- Pipeline: a fully custom Unity SRP "based off the catlike coding tutorial series", forward with a depth-normals pass ("In the future, I will likely move the entire engine over to a fully deferred pipeline"); "very few textures are used"; "all rendertextures are low resolution". Studied references: A Short Hike and Breath of the Wild. — [t3ssel8r, comment replies on "Fire/Rain/Grass Interaction System"](https://www.youtube.com/watch?v=AcVDCCNqvzg); ["Dynamic 3D Pixel Art Particle Lighting" description](https://www.youtube.com/watch?v=0xJqzUHJ2fI); [comment replies on "Creating a Scene…"](https://www.youtube.com/watch?v=ERA7-I5nPAU)

What recreations do:

- Holland: "It's toon lighting! There's nothing particularly special about the lighting setup. Though, I handle the directional light differently from other lights, smoothing out the attenuation to avoid some of the shadow flickering of a slow moving sun. Adding noise to the normals can be done as well, to help with shadow popping on flat surfaces. Lighting is also integrated with the outlines and edges". For night: "changing the color of the directional light, adding a vignette, and most importantly a film grain shader." — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Holland on the role of direct light: "The direct lighting is not that interesting on its own, it's trying to be clean, flat, and minimal; however, things become deeper and more visually rich when the stylised volumetrics and screen space particles are introduced." — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Dylearn and derived shaders: 3 cuts, `wrap = 0`, `steepness = 1`; Godot's shadow `ATTENUATION` is folded into the diffuse term before stepping (`NdotL + (ATTENUATION - 1.0) + wrap`), so shadow edges are snapped to a band by the same step. The base is the "Flexible Toon Shader" (CaptainProton42 / atzuk4451 port). — [ToonShader.gdshader](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo/blob/7486b9b99834d95c4287cc917971b3d74ba37d8c/Shaders/ToonShader.gdshader); [Dylearn, "Recreating t3ssel8r style…" description](https://www.youtube.com/watch?v=g1vH3HeePco)
- bababuyyy: toon stepping with optional 4×4 Bayer dithering "to break up toon band boundaries"; optional palette mode `albedo × lerp(ShadowColor, HighlightColor, lit)`; day/night with sun colour gradient `#FF6619 → #FFF2CC`, moon `#000000 → #99B3FF`, ambient `#1A1A2E → #262633`, `maxSunIntensity` 1.2, `maxMoonIntensity` 0.2, sun orbit axis rotated 45° "to align the sun arc with the isometric camera". It states "No palette blending per time of day — Material colors don't change with the cycle" as a limitation relative to t3ssel8r. PBR is rejected: "At 640×360, PBR gradients become visual noise between the discrete bands." — [bababuyyy README](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)
- A Godot forum user wanting deeper shadows was told to adjust the directional light and environment; they had already "set all my shadows to hard shadows only in the project settings". — [Godot Forum thread](https://forum.godotengine.org/t/trying-to-replicate-t3ssel8r-grass-shader/123816)
- pxe-engine README: hard three-colour ramp per material; material variants for day, golden hour, twilight and night after t3ssel8r; small shadowless lights are evaluated in the post pass from depth and normals with 16-pixel screen tiles; a campfire casts hard shadows from a cube shadow map; "Direct sun drowns it out". — [OlliePrentice/pxe-engine README](https://github.com/OlliePrentice/pxe-engine)
- The Brunich kit raises torch light energy by about 60% and range by about 25% at night and flickers with multi-phase sines and position drift (feature list as summarised by a fetch tool; wording not verbatim). — [Brunich, itch.io](https://brunich.itch.io/3d-pixel-art-shadergame-kit-t3ssel8r-style-renderer)

### Inferences
- "Stepped attenuation" in t3ssel8r's sense is quantising the accumulated point-light contribution to N levels in an additive pass separate from the palette ramp, which yields concentric bands around each light; low-rate jitter of the light's position and intensity makes those bands move in discrete jumps like hand-animated flicker.
- Hard shadows are a consequence of the pipeline order as much as a setting: any soft shadow factor fed into a hard quantiser comes out hard. Recreations get this for free by adding shadow attenuation to N·L before the step.
- Time-of-day by palette interpolation (t3ssel8r) keeps every displayed colour on an artist-chosen ramp at every hour; changing only light colour (bababuyyy, Holland at night) is simpler but tints quantised colours off-palette. For a renderer with a fixed-palette post-process, the palette-swap approach maps directly onto swapping or interpolating ramps.
- Bloom: nothing in t3ssel8r's descriptions or replies, in Holland's article, or in the examined recreation code enables or mentions bloom or glow; the documented post effects are colour quantisation, colour grading, vignette and film grain (Holland, night only), god rays/particles, and the upscale filter. Absence of evidence only — the comment sample is partial.
- Light-volume point lights computed from depth+normals are a post-process and can be added to any scene; they need only light positions, radii and colours as data.

### Gaps
- Whether t3ssel8r uses bloom, tonemapping or any filter after upscaling other than the AA upscale shader is not stated in any retrieved source.
- Number of quantisation levels for point lights, falloff curve, and the jitter rate ("very low framerate") are not given.
- Skylight/ambient treatment in t3ssel8r's pipeline is not described; recreations use a flat ambient colour or engine defaults.
- His shadow-map resolution, filtering and bias choices are not stated beyond "shadow maps" and "sharp shadows".

## Which effects are essential to the look and which are garnish

### Takeaway
No source ranks the effects formally, but the statements line up: the core is a low-resolution orthographic render, per-material stepped lighting and one-pixel depth/normal edges; grass that melts into the terrain is the first environment effect every recreator adds and the one most often singled out as hard; cloud shadows are cheap and are what make the grass readable. Water reflections, god rays, rain and particle layers are described by their own authors as atmosphere that enriches an otherwise flat image, with god rays the most expensive.

### Cited Findings
- Dylearn's ordering of what makes a render read as the style: orthographic projection ("this step is really important in recreating the style"), a 640×360 viewport ("now we have chunky pixels but it doesn't really look like pixel art yet there's two things we're missing step lighting and Edge highlights"), then models, then "to bring it all together we need to add some grass". — [Dylearn, "Recreating t3ssel8r style 3D pixel art in Godot" (auto-transcript)](https://www.youtube.com/watch?v=g1vH3HeePco)
- t3ssel8r's own summary of the look: "mostly rendering with low resolution, limited colors, and edge detection. just imagine what a pixel artist would do and try to write code to mimic it." — [t3ssel8r, comment reply on "Dynamic 3D Pixel Art Particle Lighting"](https://www.youtube.com/watch?v=0xJqzUHJ2fI)
- Holland starts from the outlines ("pixel perfect… edge highlights that only appeared on the convex edges"), calls direct lighting deliberately "clean, flat, and minimal", and says the scene becomes "deeper and more visually rich when the stylised volumetrics and screen space particles are introduced"; the volumetrics make "such a drastic improvement to the overall look of the scene, it must be justified" despite ~1.7 ms. — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- bababuyyy's credits name what it took from t3ssel8r: "Pixel art 3D in realtime, outline technique, cloud shadows on grass, palette-driven iteration." It calls running the outline at internal resolution "the most important architectural decision" and treats grass and day/night as optional setup steps ("Step 6 — Day/Night Cycle (Optional)", "Step 8 — Grass (Optional)"). — [bababuyyy README](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)
- t3ssel8r on water: "The most striking part of pixel art water is the sharp highlight at the edge of the water." On clouds: "It gives a real liveliness to the test scene." On reflections: "The water looks really nice when paired with the dynamic clouds." — [t3ssel8r, "3D Pixel Art Water Shader"](https://www.youtube.com/watch?v=-E0QaU70twc); ["Cloud Shader with a Pixel Art Aesthetic"](https://www.youtube.com/watch?v=_uxV9R3JrXo); ["Realtime Reflections…"](https://www.youtube.com/watch?v=_0PpBepvjFk)
- t3ssel8r on rain: "Selling the atmosphere of rain is a matter of layering together a bunch of individual effects". — [t3ssel8r, "Pixel Art Rain Shader" description](https://www.youtube.com/watch?v=ony4o3E0J20)
- Viewers single out grass and cloud shadows together: "Are the grass at the end a part of the pixel art game engine that you are developing? Paired with the moving non-static shadows of the clouds, those look simply awesome"; "your work looks absolutely stunning. especiall gras and trees". — [viewer comments on "Creating a Scene…"](https://www.youtube.com/watch?v=ERA7-I5nPAU); [viewer comment on "Fire/Rain/Grass Interaction System"](https://www.youtube.com/watch?v=AcVDCCNqvzg)
- Grass is the effect people report being unable to reproduce from available tutorials: "none of the sources really explain or show exactly how the effect is done, and nothing I find online produces the same result." Dylearn: "Since my last video came out, a lot of people have been asking for a more in-depth explanation on how to recreate the grass effect." — [Godot Forum thread](https://forum.godotengine.org/t/trying-to-replicate-t3ssel8r-grass-shader/123816); [Dylearn grass video](https://www.youtube.com/watch?v=OxsuWDtjuGw)
- Effects that can damage the illusion: smooth moving point lights ("This completely defeats the illusion that it's pixel art" — accepted by t3ssel8r as "overzealous") and over-saturated fire ("glued on like a sticker"). — [comment and reply on "Dynamic 3D Pixel Art Particle Lighting"](https://www.youtube.com/watch?v=0xJqzUHJ2fI); [comment and reply on "Procedural Pixel Art Fire"](https://www.youtube.com/watch?v=erQ8PvxIjS8)
- Holland on 2D layers: "it's nice to put some actual 2D effects in there to really sell it." — [David Holland](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- A t3ssel8r-style Godot kit sold in 2026 ships outlines, camera stabilisation, a foliage cel shader, floor reflections, time of day and torches, and lists no grass, cloud shadows, god rays, fog or particles. — [Brunich, itch.io](https://brunich.itch.io/3d-pixel-art-shadergame-kit-t3ssel8r-style-renderer)

### Inferences
- Rough tiers implied by the sources. Core: low-res orthographic target with camera snapping, per-material stepped lighting with hard shadows, one-pixel outlines and convex-edge highlights. Signature environment layer: terrain-matched billboard grass plus scrolling cloud shadows (the cloud edge is what reveals the grass fringe on open ground, which is why they are credited as a pair). Scene-dependent: leaf-billboard trees, water with shore highlight and mirrored reflection. Atmosphere: god rays, dust/rain/particle texture layers, fire, point-light volumes, day/night palettes.
- Classification requested in the brief (derived from the cited implementations, not stated by any one source):

| Effect | Where it runs | Needs scene-authored content? | Inputs beyond colour |
|---|---|---|---|
| Cloud shadows | Surface lighting, world space, before quantisation | No (uniforms + one noise texture) | World position; grass passes root position |
| God rays | Full-screen pass at art resolution | No, but needs shadow casters or a cookie above the view | Depth, sun shadow map and matrix |
| Dust, rain streaks, splashes, mist (snow by extension) | Full-screen pass, tiling flipbook textures scrolled by camera translation | No | Camera translation; optional depth/normal/god-ray masks |
| Point-light volumes with stepped falloff | Full-screen or light-volume pass | Only light positions | Depth, normals |
| Depth fog | Full-screen pass | No | Depth |
| Fire/embers quantised in post | Particles to a side buffer, then post quantisation | Emitter placement | Depth for occlusion |
| Water shore highlight, depth tint, refraction wiggle | Water surface shader reading the screen | Water plane and level | Scene colour copy, depth |
| Water planar reflection | Extra mirrored scene render | Water plane | Second render target at art resolution |
| Grass | Instanced geometry with the terrain's lighting function | Yes: per-instance root position, ground normal, seed; sprites | Shadow map and cloud lookup at root |
| Tree foliage | Instanced leaf billboards | Yes: crown proxy mesh (also shadow caster), per-leaf normal | Same as grass |
| Day/night palettes | Material/ramp data | Yes: palette variants per material | Sun angle |

- For a renderer that already has low-res lighting and a pixel-art post-process, the cheapest additions with the largest reported payoff are cloud shadows (in the light shader) and the screen-space texture layers; god rays are next if a sun shadow map exists; grass, trees and reflected water require content and shader coupling with the terrain.
- The grass technique presupposes a terrain whose colour at a point can be recomputed from position and normal alone (flat per-material colours or world-space procedural patches, quantised to a few bands). Terrains with detailed painted textures would need the texture lookup repeated at the root as well.

### Gaps
- No commentator or article was found that explicitly ranks these effects against each other; the tiers above are inferred from how authors order and describe their own work.
- Reddit threads (r/godot, r/Unity3D, r/gamedev) and Holland's Reddit comment history could not be fetched (Reddit blocked automated access), so commentary there is not represented.
- No t3ssel8r statement postdating May 2023 on environment effects was found; whether his current pipeline still uses the 2020–2021 techniques is unknown.
- Popularity signals (view counts, repo stars) were recorded on 2026-11-29 and say nothing about technical correctness; pxe-engine and pixel3d in particular are tiny projects whose READMEs were taken at face value.
