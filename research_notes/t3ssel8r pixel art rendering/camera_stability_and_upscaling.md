# Temporal stability for low-resolution 3D pixel art: camera texel snapping, sub-pixel scroll compensation, and anti-aliased upscaling

Retrieved 29 November 2026. Code blocks marked "verbatim" were pulled from the raw file or page at the URL given and are unedited. Anything marked "reconstruction" is my own derivation and has no source. Where a fact reached me only through a search-result summary and I did not open the page, the bullet says "search summary only".

Notation used in my own formulas: `H`, `W` = low-res target size in texels (without padding); `h` = orthographic half-height in world units; `s` = world-space size of one texel; `R`, `U`, `F` = camera right, up, forward unit vectors; `p` = camera position; `k` = display scale in screen pixels per texel; `w` = texels per screen pixel = `1/k`.

## 1. Camera snapping: how an orthographic camera is snapped to the texel grid, how the remainder is applied as a screen shift, and what overscan is needed

### Takeaway
Every published implementation does the same three things: express the camera position in the camera's own right/up axes, round those two coordinates to multiples of the world-space texel size `s = ortho_height / H`, and slide the upscaled image by the rounding error (in texels, times the display scale) so the pan stays smooth. One texel of padding on each side of the low-res target (322x182 for a 320x180 view) is the standard overscan. The snap only stabilises things that are static in the world, and only while the camera's rotation and zoom are constant.

### Cited Findings

#### The two-step recipe as stated by practitioners
- David Holland: "Snap the camera to a view-aligned, texel-sized grid. This removes pixel creep, but movement is no longer smooth. Take the render output and shift it back in screen space by the snap error, regaining smooth movement." He points to an aarthificial video (https://youtu.be/jguyR4yJb1M) for the 2D version and his own video (https://youtu.be/LQfAGAj9oNQ) for the 3D adaptation. — [Holland, "3D Pixel Art Rendering", 2024-09-24](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- UPixelator states the same pipeline in three lines: "Camera gets snapped to a grid of size of a pixel in world space which makes pixel colors consistent but shows a zig-zag movement. Zig-zag is smoothed out with offseting the upscaled image for the difference from the original camera position. This makes the scene stable for non moving objects so for moving objects a Snappable script is provided." — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- The upscale filter does not remove creep by itself. A Unity user who copied t3ssel8r's upscale shader onto a render texture still had creep, then concluded: "i need to snap the first camera to a pixel grid while the second one moves which is arguably the most important part of the process and the shader being a more fancy and precise filter." — [Unity Discussions, March 2025](https://discussions.unity.com/t/pixel-art-filter-to-fix-creep-and-jitter/1610967)

#### Godot: David Holland (denovodavid), camera script, part 3 of his tutorial project (verbatim, CC0)
Source: [We-Have-No-Gameplay/3d-pixel-art-in-godot-fork, 01-camera/part03/camera_3d_texel_snapped3.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/camera_3d_texel_snapped3.gd), a GitHub fork of Holland's [sourcehut repo](https://git.sr.ht/~denovodavid/3d-pixel-art-in-godot). Made with Godot 4.4.1 per the README.

```gdscript
func _process(_delta: float) -> void:
	# rotation changes the snap space
	if global_rotation != _prev_rotation:
		_prev_rotation = global_rotation
		_snap_space = global_transform
	_texel_size = size / float((get_viewport() as SubViewport).size.y)
	# camera position in snap space
	var snap_space_position := global_position * _snap_space
	# snap!
	var snapped_snap_space_position := snap_space_position.snapped(Vector3.ONE * _texel_size)
	# how much we snapped (in snap space)
	var snap_error := snapped_snap_space_position - snap_space_position
	if snap:
		# apply camera offset as to not affect the actual transform
		h_offset = snap_error.x
		v_offset = snap_error.y
		# error in screen texels (will be used later)
		texel_error = Vector2(snap_error.x, -snap_error.y) / _texel_size
		if snap_objects:
			_snap_objects.call_deferred()
	else:
		texel_error = Vector2.ZERO
```

- The camera node's real transform is never changed; the snap is applied through the camera's `h_offset` / `v_offset` frustum offsets ("apply camera offset as to not affect the actual transform"). — [same file](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/camera_3d_texel_snapped3.gd)
- Part 1 of the same project hard-codes the grid as `var texel_size := size / 180.0` for a 180-line target. — [part01/camera_3d_texel_snapped.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part01/camera_3d_texel_snapped.gd)

#### Godot: Holland's display script, which applies the remainder (verbatim)
Source: [01-camera/part03/display2.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/display2.gd)

```gdscript
func _process(_delta: float) -> void:
	var screen_size := Vector2(get_window().size)
	# viewport size minus padding
	var game_size := Vector2(viewport.size - Vector2i(2, 2))
	var display_scale := screen_size / game_size
	# maintain aspect ratio
	var display_scale_min: float = minf(display_scale.x, display_scale.y)
	_sprite.scale = Vector2(display_scale_min, display_scale_min)
	# scale and center control node
	size = (_sprite.scale * game_size).round()
	position = ((screen_size - size) / 2).round()
	# smooth!
	if pixel_movement:
		var cam := viewport.get_camera_3d() as Camera3DTexelSnapped3
		var pixel_error: Vector2 = cam.texel_error * _sprite.scale
		_sprite.position = -_sprite.scale + pixel_error
		var is_integer_scale := display_scale == display_scale.floor()
		if is_integer_scale and not sub_pixel_movement_at_integer_scale:
			_sprite.position = _sprite.position.round()
```

- The overscan is one texel per side: the sub-viewport is two texels larger than the game size in each dimension (`viewport.size - Vector2i(2, 2)`), and the sprite is positioned at `-scale + pixel_error`, so one texel is hidden off each edge of the clipping control and the error slides the image inside that margin. — [display2.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/display2.gd)
- A working Godot rig built on Holland's Reddit comment uses "Resolution is 320x180 with some padding to account for the screen texel error": `const width: int = 322`, `const height: int = 182`, `const orthographic_size: float = 10`, `const texel_snap: float = float(height) / orthographic_size`. — [godotforums.org thread](https://godotforums.org/d/36180-subpixel-snapping-in-a-3d-pixel-art-game)
- An earlier version of Holland's code (as adapted by BradFitz66) uses `floor` instead of round: `var snapped_snap_space_pos: Vector3 = floor(snap_space_pos * texel_snap) / texel_snap`, then `texel_error = Vector2(snap_error.x, -snap_error.y) * texel_snap`, and the display does `_display.position = -_display.scale + pixel_error`. — [BradFitz66/Godot-3D-pixel-art-camera, 3DPixelCam.gd](https://github.com/BradFitz66/Godot-3D-pixel-art-camera/blob/HEAD/Code/Rendering/3DPixelCam.gd), [3DPixelCamDisplay.gd](https://github.com/BradFitz66/Godot-3D-pixel-art-camera/blob/HEAD/Code/Rendering/3DPixelCamDisplay.gd)
- SysL's 2025 Godot write-up reproduces the same rig: a SubViewport of 322x182, the `Camera3DTexelSnapped3` script, a Control plus Sprite2D display, and the upscale shader credited "based on code by t3ssel8r ... adapted to Godot by denovodavid". — [SysL, "Godot Effort Post: 3D Pixel Art Rendering", January 2025](https://systemlogoff.com/index.php?code=blog&get_post=202501220010000-Godot+Effort+Post%EF%BC%9A+3D+Pixel+Art+Rendering)

#### three.js: official example `webgl_postprocessing_pixel` (verbatim, `dev` branch)
Source: [mrdoob/three.js, examples/webgl_postprocessing_pixel.html](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)

```js
function pixelAlignFrustum( camera, aspectRatio, pixelsPerScreenWidth, pixelsPerScreenHeight ) {

	// 0. Get Pixel Grid Units
	const worldScreenWidth = ( ( camera.right - camera.left ) / camera.zoom );
	const worldScreenHeight = ( ( camera.top - camera.bottom ) / camera.zoom );
	const pixelWidth = worldScreenWidth / pixelsPerScreenWidth;
	const pixelHeight = worldScreenHeight / pixelsPerScreenHeight;

	// 1. Project the current camera position along its local rotation bases
	const camPos = new THREE.Vector3(); camera.getWorldPosition( camPos );
	const camRot = new THREE.Quaternion(); camera.getWorldQuaternion( camRot );
	const camRight = new THREE.Vector3( 1.0, 0.0, 0.0 ).applyQuaternion( camRot );
	const camUp = new THREE.Vector3( 0.0, 1.0, 0.0 ).applyQuaternion( camRot );
	const camPosRight = camPos.dot( camRight );
	const camPosUp = camPos.dot( camUp );

	// 2. Find how far along its position is along these bases in pixel units
	const camPosRightPx = camPosRight / pixelWidth;
	const camPosUpPx = camPosUp / pixelHeight;

	// 3. Find the fractional pixel units and convert to world units
	const fractX = camPosRightPx - Math.round( camPosRightPx );
	const fractY = camPosUpPx - Math.round( camPosUpPx );

	// 4. Add fractional world units to the left/right top/bottom to align with the pixel grid
	camera.left = - aspectRatio - ( fractX * pixelWidth );
	camera.right = aspectRatio - ( fractX * pixelWidth );
	camera.top = 1.0 - ( fractY * pixelHeight );
	camera.bottom = - 1.0 - ( fractY * pixelHeight );
	camera.updateProjectionMatrix();

}
```

- Here the grid is anchored at the world origin (dot products of the world position with the camera's right and up), and the snap is applied by offsetting the orthographic frustum bounds, not by moving the camera. — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- The example computes the low-res grid from a fixed on-screen pixel size: `pixelsPerScreenWidth = Math.floor( rendererSize.x / params[ 'pixelSize' ] )` (default `pixelSize: 6`). — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- It saves the true camera position, quaternion and zoom before snapping and restores them after `composer.render()`, "so OrbitControls interaction is unaffected by snapping". — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)

#### Unity (URP): bababuyyy's t3ssel8r-style pipeline, commit f08bc6b, 16 May 2026 (verbatim)
Source: [bababuyyy/unity-isometric-pixel-pipeline, Assets/Scripts/Systems/IsometricCameraController.cs](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)

```csharp
int pixelRenderHeight = pixelRendererFeature != null ? pixelRendererFeature.settings.height : 360;
float texelSize = _cam.orthographicSize * 2f / pixelRenderHeight;

// Convert to local space of the camera's visual perspective.
Vector3 localPos = _cam.transform.InverseTransformPoint(_truePosition);

// Snap XY to texel grid.
float snappedX = Mathf.Round(localPos.x / texelSize) * texelSize;
float snappedY = Mathf.Round(localPos.y / texelSize) * texelSize;

// Calculate rounding error.
Vector2 snapError = new Vector2(localPos.x - snappedX, localPos.y - snappedY);

// Convert error to UV space.
float uvOffsetX = snapError.x / (_cam.orthographicSize * 2f * _cam.aspect);
float uvOffsetY = snapError.y / (_cam.orthographicSize * 2f);

// Apply snapped position to pivot.
Vector3 snappedPos = new Vector3(snappedX, snappedY, localPos.z);
transform.position = _cam.transform.TransformPoint(snappedPos);

// Pass global UV offset to the upscale shader to compensate for movement.
Shader.SetGlobalVector("_PixelPanOffset", new Vector4(uvOffsetX, uvOffsetY, 0, 0));
```

- The compensation here is a UV offset inside the upscale shader, not a moved quad: `uv += _PixelPanOffset.xy;` runs before the anti-aliased filter and the sample uses `sampler_LinearClamp`. — [SharpUpscaleShader.shader in the same repo](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)
- Unity's own 2D Pixel Perfect Camera does not do sub-pixel compensation. Its "Pixel Snapping" option will "snap Sprite Renderers to a grid in world space at render-time. The grid size is based on the Assets Pixels Per Unit value", it "prevents subpixel movement and make Sprites appear to move in pixel-by-pixel increments", and "This does not affect any GameObjects' Transform positions." — [Unity 2D Pixel Perfect documentation](https://github.com/Unity-Technologies/2d-pixel-perfect/blob/master/Documentation/2D%20Pixel%20Perfect%20Camera.md)
- Unity's "Upscale Render Texture" option renders "to a temporary texture set as close as possible to the Reference Resolution, while maintaining the full screen aspect ratio. This temporary texture is then upscaled to fit the full screen", giving "unaliased and unrotated pixels". — [Unity 2D Pixel Perfect documentation](https://github.com/Unity-Technologies/2d-pixel-perfect/blob/master/Documentation/2D%20Pixel%20Perfect%20Camera.md)
- Search summary only: a Unity Discussions thread describes the 2D form as an output texture one pixel larger than the screen, whole-pixel steps going to the camera and the leftover fraction shifting the output texture; a Lunar Labs post computes the offset as the camera position's fractional remainder times the upscale factor. — [Unity Discussions 829087](https://discussions.unity.com/t/pixel-perfect-camera-optimization-for-seamless-camera-movement/829087), [Lunar Labs](https://lunarlabs.pt/blog/post/pixel-perfect-rendering-in-unity)

#### Known failure modes of the rig itself
- Update order matters. On the Godot forum the accepted fix for residual jitter with a lerp-follow camera was to run player movement and camera code in the same callback (`_process`), not split across `_process` and `_physics_process` (search summary only). — [Godot Forum thread 116363](https://forum.godotengine.org/t/pixellated-3d-smooth-camera-prevent-jitter/116363)
- Parenting the camera to a followed object at an offset "reintroduces pixel swim and pixel creep" in the BradFitz66 rig, and that rig "Only seems to work for 640x320" in its author's words. — [godotforums.org thread](https://godotforums.org/d/36180-subpixel-snapping-in-a-3d-pixel-art-game)
- Holland ships a variant that runs the snapper as a child node so that a camera system (Phantom Camera) updates first and the snap is applied afterwards: "this script should be inside Camera3D under PhantomCameraHost, so that Phantom Camera updates first, then texel snapping is applied." — [camera_3d_texel_snapper.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/extra01_phantom_camera/camera_3d_texel_snapper.gd)
- Anything fixed in screen space is wobbled by the compensation shift: "skybox position will not be correct as it's fixed in screen space so when camera snaps subpixel offset will move the skybox." — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)

### Inferences
- Reconstruction of the maths common to all four implementations. With `s = 2h / H` (Godot's `size` is the full height, so `s = size / H`; Unity's `orthographicSize` is the half-height, so `s = 2 * orthographicSize / H`):
  ```
  c  = ( dot(p, R), dot(p, U) )        // camera position in its own image plane
  cs = round(c / s) * s                // snapped
  e  = cs - c                          // snap error in world units, each component in [-s/2, s/2]
  p' = p + e.x * R + e.y * U           // position actually rendered from
  shift_texels = ( e.x / s, -e.y / s ) // image shift in texels, y flipped for y-down screen space
  shift_screen = shift_texels * k      // in screen pixels
  ```
  The rendered camera sits at `p + e`, so every world point appears displaced by `-e` relative to the true camera. Shifting the presented image by `+e` restores the true position. Holland's `texel_error` (shift the sprite by `+snap_error.x`, `-snap_error.y`) and the Unity repo's `uv += (true - snapped) / extent` (sampling further along by `-e` moves the picture by `+e`) are the same sign convention.
- For a renderer with its own projection matrices, the three.js and Godot variants show the snap can live entirely in the projection: leave the view matrix alone and translate the orthographic frustum by `e` (equivalently add `(-2 e.x / (r - l), -2 e.y / (t - b))` to NDC x and y). This keeps gameplay code, picking and culling on the true camera. This is a reconstruction; neither source states it in matrix form.
- Padding arithmetic (reconstruction). With `round`, the shift is within plus or minus half a texel, so one texel per side is twice what the shift needs; the spare half texel gives the bilinear upscale filter a valid neighbour at the frame edge. With the older `floor` variant the shift is in (-1, 0] texels and the `-scale + pixel_error` placement uses the whole two-texel slack exactly. One texel per side is therefore sufficient for both, and zero padding with clamp sampling (the Unity repo's shader as quoted) will smear up to half a texel at the frame edge. I did not check whether that repo's render feature pads its target.
- The grid origin is arbitrary. three.js anchors it at the world origin; Holland anchors it at the camera transform captured when rotation last changed. Both are stable under translation because the grid is fixed in the world for as long as the camera basis is fixed.
- In Holland's code `_snap_space` is reset to the camera's current transform on every frame in which rotation changed, so the camera's position in snap space is the origin, the snapped position equals it, and the error is zero. Snapping is effectively off while the camera rotates. This is my reading of the code (assuming Godot's `Vector3 * Transform3D` applies the inverse transform), not a statement by the author.
- Snapping the third (depth) component as Holland does (`Vector3.ONE * _texel_size`) is harmless under orthographic projection since depth does not affect screen position; the Unity repo leaves `localPos.z` unsnapped.

### Gaps
- t3ssel8r's own camera code or written description was not found. Every implementation above is a third-party reconstruction of what his videos show.
- The aarthificial video Holland cites (https://youtu.be/jguyR4yJb1M) could not be read as text, and aarthificial's public `pixelgraphics` repository contains a velocity-simulation feature, not a camera script, so I have no verbatim aarthificial code.
- Dylearn's public repository ([Dylearn-3D-Pixel-Art-Grass-Demo](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo)) contains grass, toon, outline and cloud shaders but no camera snapping script; his camera method, if published, is only in video form.
- I did not confirm whether the three.js example applies a compensating sub-pixel shift after the snap; the functions I read only snap.
- No source gives a measured comparison of `round` versus `floor` snapping or states a required padding larger than one texel.

## 2. What still creeps after snapping (rotation, perspective, moving and rotating objects, zoom) and what people do about each

### Takeaway
Camera snapping fixes exactly one case: static geometry under a translating orthographic camera with fixed rotation and zoom. Moving objects are handled by snapping them to the same grid at render time (at the price of stepped, zig-zag motion); rotation and zoom are handled only by quantising them or by accepting a re-rasterised frame; deforming meshes are unsolved. For perspective, vendors say outright that creep cannot be removed on the screen grid, and the only published answers move the pixel grid into the world (cubemap probes with reprojection or splatting), each with disocclusion shimmer.

### Cited Findings

#### Moving objects
- "Since snapping to a grid is what makes the pixel colors stable, moving objects will flicker by default. To prevent flickering `UPixelatorSnappable` can be attached which makes them snap to the same grid as the camera. This will however introduce zig-zag motion which is less noticeable with higher movement speed." A "diagonal stabilization" fix is listed as work in progress. — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- ProPixelizer: "Pixel creep can be removed by aligning objects to the pixels of the screen before rendering them." Its `ObjectRenderSnapable` components "will snap object positions before rendering and restore them afterwards. The implementation respects transform hierarchies." — [ProPixelizer, Eliminating Pixel Creep](https://propixelizer.github.io/docs/usage/eliminate-pixel-creep)
- ProPixelizer's definition of the artefact: "The underlying cause is because the object is rasterized differently to the screen each time, resulting in an inconsistent set of pixels being drawn, which is most commonly due to sub-pixel motion of the object. The result is a visually distracting artefact, which is particularly noticeable in outlines." — [ProPixelizer, Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts)
- Holland's render-time object snap (verbatim). Objects in a "snap" group are snapped in the camera's snap space on x and y only, just before drawing, and restored on `RenderingServer.frame_post_draw`:
  ```gdscript
  func _snap_objects() -> void:
  	_snap_nodes = get_tree().get_nodes_in_group("snap")
  	_pre_snapped_positions.resize(_snap_nodes.size())
  	for i in _snap_nodes.size():
  		var node := _snap_nodes[i] as Node3D
  		var pos := node.global_position
  		_pre_snapped_positions[i] = pos
  		var snap_space_pos := pos * _snap_space
  		var snapped_snap_space_pos := snap_space_pos.snapped(Vector3(_texel_size, _texel_size, 0.0))
  		node.global_position = _snap_space * snapped_snap_space_pos


  func _snap_objects_revert() -> void:
  	for i in _snap_nodes.size():
  		(_snap_nodes[i] as Node3D).global_position = _pre_snapped_positions[i]
  	_snap_nodes.clear()
  ```
  — [camera_3d_texel_snapped3.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/camera_3d_texel_snapped3.gd)
- three.js object snap (verbatim): decompose the position onto the camera's right, up and forward, round the first two, leave depth alone.
  ```js
  // 3. Snap the screen-space (right/up) components to the pixel grid, leaving depth untouched
  const snappedRight = Math.round( posRight / pixelWidth ) * pixelWidth;
  const snappedUp = Math.round( posUp / pixelHeight ) * pixelHeight;

  // 4. Recompose the world position from the snapped basis components
  pos.set( 0, 0, 0 );
  pos.addScaledVector( camRight, snappedRight );
  pos.addScaledVector( camUp, snappedUp );
  pos.addScaledVector( camForward, posForward );
  ```
  — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- Multi-part objects need a shared grid: ProPixelizer can "align the pixel grids of child objects to their root transform ... you have different meshes but want the complete object to look like one sprite", otherwise a "slightly 1 pixel misalignment" shows between parts. — [ProPixelizer, Eliminating Pixel Creep](https://propixelizer.github.io/docs/usage/eliminate-pixel-creep)
- Deforming or skinned meshes are not fixed by origin snapping: "Any idea on how to get rid of the edge jittering of moving meshes? Aligning their position to the grid doesn't really do anything since the vertices are not grid aligned." The thread has no answer. — [godotforums.org thread](https://godotforums.org/d/36180-subpixel-snapping-in-a-3d-pixel-art-game)

#### Object rotation
- ProPixelizer: "The ObjectRenderSnapable MonoBehaviour can also snap the angles of objects being rendered. Set ShouldSnapAngles to true if object angles should also be snapped, by the desired Angle Resolution. If you have nested transformations (eg for equipment), I recommend you only do this on the root transform." — [ProPixelizer, Eliminating Pixel Creep](https://propixelizer.github.io/docs/usage/eliminate-pixel-creep)
- three.js snaps object rotation in camera space, per Euler axis, with a default step of 15 degrees (`rotationSnap: 15`) (verbatim):
  ```js
  // 1. Express the object's rotation relative to the camera
  const camRot = new THREE.Quaternion(); camera.getWorldQuaternion( camRot );
  const relative = camRot.clone().invert().multiply( object.quaternion );

  // 2. Snap each euler axis (in camera space) to the nearest increment
  const euler = new THREE.Euler().setFromQuaternion( relative );
  euler.x = Math.round( euler.x / increment ) * increment;
  euler.y = Math.round( euler.y / increment ) * increment;
  euler.z = Math.round( euler.z / increment ) * increment;
  ```
  — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- The same example drives the object's spin with a stop-and-go easing (`stopGoEased( t, 6, 8 )`) and restores the true transform after rendering "so the next frame's motion builds on the real trajectory". — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)

#### Camera rotation (orbit) and zoom
- three.js quantises both, defaults `cameraRotationSnap: 9` degrees and `cameraZoomSnap: 0.1` (verbatim):
  ```js
  // Snap the camera's orbit to the nearest increment of azimuth/polar angle around the target. Working
  // in spherical coordinates (rather than snapping the euler angles) keeps the orbit translation locked
  // onto the target and guarantees a roll-free orientation, since we re-aim with lookAt and world up.
  if ( rotationIncrementDegrees > 0 ) {

  	const increment = THREE.MathUtils.degToRad( rotationIncrementDegrees );
  	const offset = new THREE.Vector3().subVectors( camera.position, target );
  	const spherical = new THREE.Spherical().setFromVector3( offset );
  	spherical.theta = Math.round( spherical.theta / increment ) * increment;
  	spherical.phi = Math.round( spherical.phi / increment ) * increment;
  	spherical.makeSafe();
  	offset.setFromSpherical( spherical );
  	camera.position.copy( target ).add( offset );
  	camera.up.set( 0.0, 1.0, 0.0 );
  	camera.lookAt( target );

  }

  // Snap the camera's zoom to the nearest increment so the pixel grid stays a stable size while scaling
  if ( zoomIncrement > 0 ) {

  	camera.zoom = Math.max( zoomIncrement, Math.round( camera.zoom / zoomIncrement ) * zoomIncrement );
  	camera.updateProjectionMatrix();

  }
  ```
  — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- Ordering is stated explicitly: "Snap the camera's rotation and scale first, so the translation snap below derives its pixel grid and screen-space basis from the already-snapped orientation and zoom". — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- Holland's code treats rotation as a grid reset: "rotation changes the snap space". — [camera_3d_texel_snapped3.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/camera_3d_texel_snapped3.gd)
- The camera angle itself affects line quality: a camera "first rotated 45 degrees about the vertical, and then tilted 30 degrees below horizontal" makes cube edges run "2 pixels up/down for every one pixel across", and other angles interrupt those staircases ("jaggies"). — [ProPixelizer, Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts)
- UPixelator handles window resizes by holding the on-screen pixel size constant: it "Maintains pixel size and adjusts orthographicSize to keep objects the same size on screen". — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- Search summary only: a Godot 4.6 "3D Pixelart Starter Kit" pairs pixel snapping and sub-pixel compensation with 45-degree snap rotation on Q/E; a 2017 UE4 pixel-snapped camera supports top-down, isometric or side views but not camera roll. — [itch.io starter kit](https://oddpotatodev.itch.io/godot-3d-pixelart-starter-kit), [UE4 thread](https://itch.io/t/130077/pixel-snapped-camera-for-ue4)

#### Perspective cameras
- "Pixel creep can only ever be solved for orthographic projections; in a perspective projection, the object size changes as it moves on the screen." — [ProPixelizer, Eliminating Pixel Creep](https://propixelizer.github.io/docs/usage/eliminate-pixel-creep)
- "This asset is intended to be used with orthographic camera, even though it will pixelize a perspective camera. Please note that only the orthographic camera has the benefit of pixel creep reduction." — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- Ebert's statement of why: under orthographic projection "every pixel shifts by the same amount, and a single snap corrects all of them", whereas "Perspective breaks this. Pixels at different depths drift at different rates, and no single snap corrects all depths", and "no screen-space correction can". (Quotes as relayed by the fetch tool from the arXiv HTML.) — [Ebert, "Texel Splatting: Perspective-Stable 3D Pixel Art", arXiv:2603.14587, 15 March 2026](https://arxiv.org/html/2603.14587v1)
- Texel marching (tesseractcat, February 2026), a reconstruction of the look of the first-person game Project Shadowglass: "By rendering into a low-res cubemap, you could rotate the camera (look around) without the pixels moving at all", then for translation "We can render the cubemap at a low 'framerate' (i.e. at fixed positions) and reproject the cubemap as we move around in space" by ray-marching a depth cubemap. The author concedes "the pixel effect is still somewhat fake: Just like Minecraft, you're rendering a high-res slice of the low-res cubemap", and that the fallback for rays that pass behind reprojected surfaces "results in some shimmering around the edges of objects". Three cubemaps (far, medium, near) with different re-render distances are blended. — [tesseractcat, "Replicating the Shadowglass 3D pixel-art style"](https://tesseractc.at/shadowglass)
- Texel splatting (Ebert): the probe origin is "the camera position rounded to the nearest grid vertex", and "Moving within a grid cell does not change the origin". Three probes are kept (an eye probe at the camera, a grid probe at the snapped origin, a previous probe during transitions) and "A 4×4 Bayer dither pattern crossfades between the two grid probes." Each cubemap texel stores a Chebyshev depth `d` and is splatted as a world-space quad at `p = o + (d / ||r||_inf) r`. — [Ebert](https://arxiv.org/html/2603.14587v1)
- Its limits: "The primary limitation is that a fixed origin cannot see all geometry"; the eye probe that fills holes has unstable texel assignments, "the same surface point maps to different texels each frame, producing shimmer"; "large cells produce more stable content but increase the disoccluded area; small cells reduce disocclusion at the cost of more frequent transitions"; and "Adaptive probe placement, additional stable probes, specular materials, animated geometry, and level-of-detail across probe cells remain open." Reported cost: 40 fps on an iPhone 15 and under 4 ms on an RTX 4090 at 384x384 texels per face. — [Ebert](https://arxiv.org/html/2603.14587v1)
- Search summary only: a November 2026 Unity Discussions thread on 2D pixel art under a perspective camera has a reply recommending the same integer-step view plus frame nudge. — [Unity Discussions 1741321](https://discussions.unity.com/t/how-to-configure-urp-for-a-2d-pixel-art-game-while-utilizing-a-perspective-camera/1741321)

### Inferences
- Reconstruction of the perspective limit in numbers. With vertical field of view `fovy` and `H` lines, a texel at view depth `z` covers `s(z) = 2 z tan(fovy / 2) / H` world units. If the camera is snapped laterally to multiples of `s(z0)` for one chosen depth `z0`, a point at depth `z` moves `z0 / z` texels per step. That is a whole number only at `z = z0 / n`, so exactly one fronto-parallel plane (for example the plane through the player or the focus point) can be made creep-free, with nearer geometry stepping by more than one texel and farther geometry creeping by a fraction. The compensating image shift is likewise correct only for that plane. No source states this "stabilise one depth plane" compromise; it follows from the orthographic rule and Ebert's argument.
- Pure rotation of a perspective camera is a homography of the image, not a shift, so there is no rotational analogue of the snap-and-shift trick on a planar screen grid. The cubemap methods avoid this by fixing the texel grid on a camera-independent parameterisation and letting the display resample it, which is why their on-screen pixels are no longer screen-aligned squares.
- Forward (dolly) motion of a perspective camera changes `s(z)` for everything, which is the same problem as zoom in the orthographic case: the grid scale changes continuously and nothing on the screen grid can hold it.
- The stack of mitigations sorts by what the texel grid is anchored to. Screen-anchored grid: snap camera translation, snap movers, quantise rotation and zoom. Object-anchored grid (ProPixelizer's per-object pixelation and aligned child grids): stable under object motion by construction but still tied to an orthographic view. World-anchored grid (probes, splats): stable under perspective at the cost of disocclusion handling.
- For an orthographic camera, zoom can be kept stable two ways: step the orthographic size in increments that keep `s` on a fixed ladder (three.js), or hold the low-res render fixed and change only the display scale `k`, which changes the on-screen size of an art pixel and relies on the non-integer upscale filter in section 3.

### Gaps
- No source recommends specific rotation step sizes; 9 and 15 degrees are just the three.js example's defaults.
- No published method keeps a continuously orbiting orthographic camera stable on a screen grid. Sources either quantise the orbit or accept re-rasterisation.
- I found no statement by t3ssel8r on perspective, rotation or zoom.
- Project Shadowglass's actual algorithm is unpublished; tesseractcat says "It's hard to say for sure how Shadowglass is actually achieving this effect".
- Nothing found on stabilising skinned or vertex-animated meshes beyond snapping the root and stepping the animation frame rate.

## 3. Upscaling filters: the "sharp bilinear" / anti-aliased nearest-neighbour family

### Takeaway
All of these filters are one idea: sample with hardware bilinear filtering but warp the texture coordinate so it sits on the texel centre everywhere except in a narrow band around each texel boundary, where it ramps across to the next centre. They differ in the band's width (exactly one screen pixel, 1.5 pixels, two pixels, or a fixed fraction of a texel), its shape (linear, smoothstep, sine), whether the width comes from `fwidth` or a uniform, and whether the band is centred on the boundary. For a full-screen blit at a non-integer scale with a sub-pixel scroll, the one-pixel-wide, boundary-centred, derivative-driven versions (Cole Cecil's with a uniform, Inigo Quilez's / CptPotato's with derivatives, t3ssel8r's with smoothstep) are the ones practitioners use; they collapse to plain nearest-neighbour at integer scales with an aligned grid.

### Cited Findings

#### t3ssel8r's filter (as ported; original is in video form)
Godot port, verbatim. Header comment: "based on code by t3ssel8r: https://youtu.be/d6tp43wZqps / adapted to Godot by denovodavid". Source: [BradFitz66/Godot-3D-pixel-art-camera, PixelArtUpscale.gdshader](https://github.com/BradFitz66/Godot-3D-pixel-art-camera/blob/HEAD/Code/Shaders/PixelArtUpscale.gdshader) (the same file ships in Holland's project as `pixel_art_upscale.gdshader`).

```glsl
shader_type canvas_item;
render_mode unshaded;

void fragment() {
	// box filter size in texel units
	vec2 box_size = clamp(fwidth(UV) / TEXTURE_PIXEL_SIZE, 1e-5, 1);
	// scale uv by texture size to get texel coordinate
	vec2 tx = UV / TEXTURE_PIXEL_SIZE - 0.5 * box_size;
	// compute offset for pixel-sized box filter
	vec2 tx_offset = smoothstep(vec2(1) - box_size, vec2(1), fract(tx));
	// compute bilinear sample uv coordinates
	vec2 uv = (floor(tx) + 0.5 + tx_offset) * TEXTURE_PIXEL_SIZE;
	// sample the texture
	COLOR = textureGrad(TEXTURE, uv, dFdx(UV), dFdy(UV));
}
```

- A Unity user's HLSL transcription from the video, which the thread calls "Crafting a Better Shader for Pixel Art Upscaling", has the same five steps: `float2 boxSize = clamp(fwidth(data.uv) * _MainTex_TexelSize.zw, 1e-5, 1);`, `float2 tx = data.uv * _MainTex_TexelSize.zw - 0.5 * boxSize;`, `float2 txOffset = smoothstep(1 - boxSize, 1, frac(tx));`, `float2 uv = (floor(tx) + 0.5 + txOffset) * _MainTex_TexelSize.xw;`, `return tex2Dgrad(_MainTex, uv,ddx(data.uv), ddy(data.uv));`. (The `.xw` in the fourth line is as posted and looks like a typo for `.xy`; that is my observation.) — [Unity Discussions, March 2025](https://discussions.unity.com/t/pixel-art-filter-to-fix-creep-and-jitter/1610967)
- A respondent in that thread notes the video contains more than one shader and that for a full-screen blit "the part labeled 'first shader' is more along the lines of what you need", and that t3ssel8r "said in the video that he only uses some of the features for his own 3D game". — [Unity Discussions, March 2025](https://discussions.unity.com/t/pixel-art-filter-to-fix-creep-and-jitter/1610967)
- A URP version with the pan offset folded in (verbatim): — [bababuyyy/unity-isometric-pixel-pipeline, SharpUpscaleShader.shader](https://github.com/bababuyyy/unity-isometric-pixel-pipeline)
  ```hlsl
  float2 uv = input.texcoord;

  // Apply snap error compensation during texture sampling.
  uv += _PixelPanOffset.xy;

  float2 px = _BlitTexture_TexelSize.xy;

  float2 fw = clamp(fwidth(uv) / px, 1e-5, 1.0);
  float2 grid = uv / px - 0.5 * fw;
  float2 blend = smoothstep(1.0 - fw, float2(1.0, 1.0), frac(grid));
  float2 finalUV = (floor(grid) + 0.5 + blend) * px;

  half4 color = SAMPLE_TEXTURE2D_LOD(_BlitTexture, sampler_LinearClamp, finalUV, 0);
  ```

#### Claudio Santos (csantosbh), "Manual texture filtering for pixelated games in WebGL", 25 January 2014
This is the post the brief attributes to Casey Muratori / d7samurai; the author is Claudio Santos, and it is the "A Personal Wonderland" blog that Cole Cecil credits. Fragment shader, verbatim: — [csantosbh](https://csantosbh.wordpress.com/2014/01/25/manual-texture-filtering-for-pixelated-games-in-webgl/)

```glsl
  // I chose this alpha because it looked nice in
  // my demo
  vec2 alpha = vec2(0.07);
  vec2 x = fract(vUv);
  vec2 x_ = clamp(0.5 / alpha * x, 0.0, 0.5) +
            clamp(0.5 / alpha * (x - 1.0) + 0.5,
                  0.0, 0.5);
  vec2 texCoord = (floor(vUv) + x_) / vec2(w, h);
  gl_FragColor = texture2D(texSampler, texCoord);
```

- The offset function "increases linearly at the margin of the texel, remains constant at its 'blocky' region (with a value of 0.5) and then increases to 1.0 on the opposite margin of the texel". Alpha "must be in the range ]0, 0.5[. For α=0 ... the equivalent of the nearest filter. For α=0.5 ... equivalently to just using a linear filter. The ideal value for α really depends on how stretched your textures will be". — [csantosbh](https://csantosbh.wordpress.com/2014/01/25/manual-texture-filtering-for-pixelated-games-in-webgl/)
- His follow-up replaces the hand-tuned alpha with a derivative; Sassone's transcription is `vec2 alpha = 0.7 * fwidth(pixels);`. — [Sassone, "Pixel Art Filtering", 2021-04-12](https://jorenjoestar.github.io/post/pixel_art_filtering/)
- White fringes at transparent edges with this family are fixed with premultiplied alpha (comment thread on the post). — [csantosbh](https://csantosbh.wordpress.com/2014/01/25/manual-texture-filtering-for-pixelated-games-in-webgl/)

#### Cole Cecil, "Scaling Pixel Art Without Destroying It", 30 April 2017
(The brief calls it "How to better filter pixel art"; the published title is as above, now hosted at colececil.dev.) Vertex shader scales UVs to texels (`output.textureCoords = input.textureCoords * _MainTex_TexelSize.zw;`). Fragment shader, verbatim: — [Cole Cecil](https://colececil.dev/blog/2017/scaling-pixel-art-without-destroying-it/)

```hlsl
fixed4 fragmentShader(vertexOutput input) : SV_Target
{
  float2 locationWithinTexel = frac(input.textureCoords);
  float2 interpolationAmount = clamp(locationWithinTexel / texelsPerPixel, 0,
    .5) + clamp((locationWithinTexel - 1) / texelsPerPixel + .5, 0, .5);
  float2 finalTextureCoords = (floor(input.textureCoords) +
    interpolationAmount) / _MainTex_TexelSize.zw;
  return tex2D(_MainTex, finalTextureCoords) * input.color;
}
```

- `texelsPerPixel` is a uniform set from script: "We can calculate this value by dividing the screen width/height by the width/height of the game's native resolution ... if the aspect ratios are different, you need to choose the dimension that doesn't get letterboxed or pillarboxed." (The sentence describes the ratio the wrong way round for the name; his worked example has "2 screen pixels for each texel, so the texelsPerPixel value is .5".) — [Cole Cecil](https://colececil.dev/blog/2017/scaling-pixel-art-without-destroying-it/)
- His rationale: nearest filtering at a non-integer scale shows texels "in different sizes and shapes", bilinear is uniformly blurry, and the fix is nearest everywhere with bilinear "at the borders between texels ... because, if a screen pixel is situated at one of these borders, it would contain parts of more than one texel." — [Cole Cecil](https://colececil.dev/blog/2017/scaling-pixel-art-without-destroying-it/)

#### Klems (Shadertoy MllBWf), Inigo Quilez's reply, and related Shadertoy variants
All as transcribed verbatim by Gabriel Sassone, who adapted them to return a UV; I did not retrieve the Shadertoy originals. — [Sassone, "Pixel Art Filtering"](https://jorenjoestar.github.io/post/pixel_art_filtering/)

```glsl
vec2 uv_klems( vec2 uv, ivec2 texture_size ) {

    vec2 pixels = uv * texture_size + 0.5;

    // tweak fractional value of the texture coordinate
    vec2 fl = floor(pixels);
    vec2 fr = fract(pixels);
    vec2 aa = fwidth(pixels) * 0.75;

    fr = smoothstep( vec2(0.5) - aa, vec2(0.5) + aa, fr);

    return (fl + fr - 0.5) / texture_size;
}
```

```glsl
vec2 uv_iq( vec2 uv, ivec2 texture_size ) {
    vec2 pixel = uv * texture_size;

    vec2 seam = floor(pixel + 0.5);
    vec2 dudv = fwidth(pixel);
    pixel = seam + clamp( (pixel - seam) / dudv, -0.5, 0.5);

    return pixel / texture_size;
}
```

- Sassone attributes the second to Inigo Quilez "From the comments in the Klems filter". A near-identical "Blocky" variant (Shadertoy ltfXWS) replaces `fwidth` with the Euclidean length of the derivatives, `sqrt( a * a + b * b )` of `dFdx(pixels)` and `dFdy(pixels)`. Ben Golus's two variants add a tunable `width` (default 1.5): linear `clamp( (pixels - pixels_floor) / fwidth(pixels) / width, -0.5, 0.5)` and smoothstep with `pixels_aa = fwidth(pixels) * width * 0.5`. — [Sassone](https://jorenjoestar.github.io/post/pixel_art_filtering/)
- Sassone's summary of the family: "apply neighbour/nearest filter on pixels that are fully inside a texel, and use bilinear with custom weights at the edges", and "the usage of fwidth is crucial to work with resolution independent filtering". His testbed requires that "textures are sampled with Bilinear filtering and Alpha Blending is enabled". — [Sassone](https://jorenjoestar.github.io/post/pixel_art_filtering/)

#### Inigo Quilez, "improved texture interpolation" (the article proper)
Verbatim: — [iquilezles.org/articles/texture](https://iquilezles.org/articles/texture/)

```glsl
vec4 getTexel( sampler2D sam, vec2 p )
{
    float texResolution = float(textureSize(sam,0).x);
    p = p*texResolution + 0.5;
    vec2 i = floor(p);
    vec2 f = p - i;
    p = i + f*f*f*(f*(f*6.0-15.0)+10.0);
    p = (p - 0.5)/texResolution;
    return texture( sam, p );
}
```

- Its purpose is smoothness, not pixel-art sharpness: linear interpolation has a piecewise-constant derivative, so he pre-distorts the fraction with a quintic fade `sm(x) = x^3(6x^2 - 15x + 10)` whose first and second derivatives vanish at the ends, "and in the end it only makes one texture fetch". — [iquilezles.org](https://iquilezles.org/articles/texture/)
- libretro's `smootheststep.slang` is "based on 'Improved texture interpolation' by Iñigo Quílez" and swaps in a seventh-order curve, `f = f * f * f * f * (f * (f * (-20.0 * f + vec2(70.0, 70.0)) - vec2(84.0, 84.0)) + vec2(35.0, 35.0));`, commented "smootheststep - This is even sharper than Quilez!". — [libretro/slang-shaders, smootheststep.slang](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/smootheststep.slang)

#### Themaister's `sharp-bilinear` in libretro (public domain)
Verbatim fragment stage. Header: "Does a bilinear stretch, with a preapplied Nx nearest-neighbor scale, giving a sharper image than plain bilinear." Parameters: `SHARP_BILINEAR_PRE_SCALE` default 4.0, `AUTO_PRESCALE` default 1.0. — [libretro/slang-shaders, sharp-bilinear.slang](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/sharp-bilinear.slang)

```glsl
void main()
{
   vec2 texel = vTexCoord * params.SourceSize.xy;
   vec2 texel_floored = floor(texel);
   vec2 s = fract(texel);
   float scale = (params.AUTO_PRESCALE > 0.5) ? floor(params.OutputSize.y / params.SourceSize.y + 0.01) : params.SHARP_BILINEAR_PRE_SCALE;
   float region_range = 0.5 - 0.5 / scale;

   // Figure out where in the texel to sample to get correct pre-scaled bilinear.
   // Uses the hardware bilinear interpolator to avoid having to sample 4 times manually.

   vec2 center_dist = s - 0.5;
   vec2 f = (center_dist - clamp(center_dist, -region_range, region_range)) * scale + 0.5;

   vec2 mod_texel = texel_floored + f;

   FragColor = vec4(texture(Source, mod_texel / params.SourceSize.xy).rgb, 1.0);
}
```

- `sharp-bilinear-simple.slang` (author rsn8887, "Sharp-Bilinear filter for non-integer scaling. Warp UVs to get sharp pixel interiors with hardware filtered edges.") is the same maths with `vec2 scale = max(floor(params.OutputSize.xy * params.SourceSize.zw), vec2(1.0));` computed per axis in the vertex stage. — [sharp-bilinear-simple.slang](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/sharp-bilinear-simple.slang)
- Klems and Themaister are different authors of different filters: Klems wrote the Shadertoy smoothstep filter above; Themaister wrote `sharp-bilinear` and the band-limited filter below. — [Sassone](https://jorenjoestar.github.io/post/pixel_art_filtering/), [sharp-bilinear.slang](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/sharp-bilinear.slang)

#### Themaister's pseudo-band-limited filter (2018) and its libretro port
- Motivation: Octopath Traveler's "PS1-level" filtering "with severe shimmering artifacts". "A classic solution for this problem is to pre-scale the texture by some integer multiple with NEAREST, then sample this texture with LINEAR filtering", which costs memory and caps sharpness. His premise: "The pixel art assumption is that each texel has proper area", so the right filter is a rect (the texel) convolved with a low-pass kernel sized in screen space. — [Themaister, "Pseudo-bandlimited pixel art filtering in 3D – a mathematical derivation", 25 August 2018](https://themaister.net/blog/2018/08/25/pseudo-bandlimited-pixel-art-filtering-in-3d-a-mathematical-derivation/)
- Single-tap case, verbatim from the post:
  ```glsl
  // Get derivatives in texel space.
  // Need a non-zero derivative since we need to divide it later.
  vec2 d = max(fwidth(uv) * texture_size, 1.0 / 256.0);
  ```
  ```glsl
  // Get base pixel and phase, range [0, 1).
  vec2 pixel = uv * texture_size - 0.5;
  vec2 base_pixel = floor(pixel);
  vec2 phase = pixel - base_pixel;

  // We can resolve the filter by just sampling a single 2x2 block.
  mediump vec2 shift = 0.5 + 0.5 * taylor_sin(PI_half * clamp((phase - 0.5) / min(d, vec2(0.5)), -1.0, 1.0));
  vec2 filter_uv = (base_pixel + 0.5 + shift) * inverse_texture_size;
  ```
  — [Themaister](https://themaister.net/blog/2018/08/25/pseudo-bandlimited-pixel-art-filtering-in-3d-a-mathematical-derivation/)
- "This is very similar to a smoothstep, which explains why smoothstep techniques for this kind of filtering works so well ... if we use smoothstep, we would get a filter kernel which is the derivative of smoothstep." And: "the good old smoothstep with fwidth is a well known hack, it cannot deal with larger kernels than 2×2", which is why he adds a four-tap 4x4 path for `d <= 1.5` (slight minification) and falls back to trilinear beyond that. Measured cost on an RX 470 at 1440p: 207.68 microseconds full screen for the 2x2 case, 441.44 for the 4x4 case. — [Themaister](https://themaister.net/blog/2018/08/25/pseudo-bandlimited-pixel-art-filtering-in-3d-a-mathematical-derivation/)
- The libretro port widens the extent with a parameter: `vec2 extent = max(fwidth(uv) * size * (global.SMOOTHNESS + 0.5), 1.0 / 256.0);` with `SMOOTHNESS` default 0.5, and outputs `sqrt` of the result (it filters in linear light). — [libretro/slang-shaders, bandlimit-pixel.slang](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/bandlimit-pixel.slang)
- Themaister's next post is titled "Why coverage based pixel art filtering is terrible"; I have only the title, not the argument. — [Themaister (post navigation)](https://themaister.net/blog/2018/08/25/pseudo-bandlimited-pixel-art-filtering-in-3d-a-mathematical-derivation/)

#### CptPotato, Smooth Pixel Filtering for Godot
Verbatim: — [CptPotato/GodotThings, SmoothPixelFiltering](https://github.com/CptPotato/GodotThings/tree/master/SmoothPixelFiltering)

```glsl
vec4 texturePointSmooth(sampler2D smp, vec2 uv, vec2 pixel_size)
{
	vec2 ddx = dFdx(uv);
	vec2 ddy = dFdy(uv);
	vec2 lxy = sqrt(ddx * ddx + ddy * ddy);
	
	vec2 uv_pixels = uv / pixel_size;
	
	vec2 uv_pixels_floor = round(uv_pixels) - vec2(0.5);
	vec2 uv_dxy_pixels = uv_pixels - uv_pixels_floor;
	
	uv_dxy_pixels = clamp((uv_dxy_pixels - vec2(0.5)) * pixel_size / lxy + vec2(0.5), 0.0, 1.0);
	
	uv = uv_pixels_floor * pixel_size;
	
	return textureGrad(smp, uv + uv_dxy_pixels * pixel_size, ddx, ddy);
}
```

- It "requires the `Filter` flag of the texture to be set and supports Mipmapping and Anisotropic Filtering", and "Integer scales will remain pixel-perfect while non-integer scales produce a softer, antialiased look. It is useful for the final scaling pass or when rendering low resolution pixel art in a higher resolution game." A separate "manual" variant exists for GLES 2, where "you ... calculate the width of the filter manually". — [CptPotato](https://github.com/CptPotato/GodotThings/tree/master/SmoothPixelFiltering)

#### d7samurai, "pixel art antialiasing" (the "fat pixel" shader Casey Muratori discussed)
Verbatim, the whole algorithm: — [d7samurai gist](https://gist.github.com/d7samurai/9f17966ba6130a75d1bfb0f1894ed377)

```hlsl
float2 pix = floor(p.tex) + min(frac(p.tex) / fwidth(p.tex), 1) - 0.5;
```

- Described as "A minimal Direct3D 11 implementation of 'antialiased point sampling', useful for smooth fractional movement and non-integer scaling of pixel art AKA 'fat pixel' aesthetics." "The actual sampler is set to bilinear filtering ... in order to utilize single texture-read hardware interpolation, then emulating point sampling in the shader and applying AA at the fat pixel boundaries. Use with premultiplied alpha textures and keep a one pixel transparent border around each sprite/tile." The gist links the original Shadertoy, ltBGWc. — [d7samurai gist](https://gist.github.com/d7samurai/9f17966ba6130a75d1bfb0f1894ed377)
- Sassone identifies Shadertoy ltBGWc ("Fat Pixel") as "the shader that was mentioned by Casey Muratori in his video", and transcribes the uniform-driven form: `fat_pixel = floor(pixel) + 0.5; fat_pixel += 1 - clamp((1.0 - fract(pixel)) * locals.texels_per_pixel, 0, 1);` (his `texels_per_pixel` is inverted so that it multiplies). — [Sassone](https://jorenjoestar.github.io/post/pixel_art_filtering/)
- On the Handmade Network forum, Mārtiņš Možeiko confirms the reading "if the pixel is inside the texel then don't do the bilinear filter, if not then do it" and gives (with the caveat "no guarantees it is correct") the seam-centred form, verbatim:
  ```glsl
  vec2 size = vec2(textureSize(tex, 0));
  vec2 duv = fwidth(uv);
  uv *= size;
  vec2 fuv = floor(uv + 0.5);
  uv = fuv + clamp((uv - fuv) / duv, -0.5, 0.5);
  uv /= size;
  // now sample as usual
  color = texture(tex, uv);
  ```
  A user reports that an earlier, uncentred version in the same thread "made the sprite shift down and left". — [Handmade Network thread, December 2021](https://hero.handmade.network/forums/code-discussion/t/8239-how_to_render_pixel_art_correctly)

#### Other libretro members of the family
- `pixellate.slang` (Fes, 2011-2012) is an explicit area average: it takes the output pixel's footprint (`range`), point-samples the four texels at its corners and weights them by overlap area, optionally in linear gamma (`INTERPOLATE_IN_LINEAR_GAMMA`, default on). — [pixellate.slang](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/pixellate.slang)
- `aann.slang` ("AntiAliased Nearest Neighbor" by jimbo1qaz and wareya) computes per-axis coverage in a `percent()` function, takes four taps, and interpolates in "a pseudo-perceptual colorspace" by default. — [aann.slang](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/aann.slang)
- `pixel_aa` uses a `slopestep` ("Similar to smoothstep, but has a configurable slope at x = 0.5") between `trans_lb = sharpness_upper * (0.5 - 0.5 * tx_per_px)` and `trans_ub = 1.0 - sharpness_upper * (1.0 - (0.5 + 0.5 * tx_per_px))`, does the blend in linear light ("When the input is in a gamma-corrected color space, we have to do four taps and interpolate manually"), and has an optional RGB sub-pixel mode that shifts sampling "by 1/3rd of an output pixel for each subpixel". — [pixel_aa/shared.inc](https://github.com/libretro/slang-shaders/blob/master/pixel-art-scaling/shaders/pixel_aa/shared.inc)

#### Use with sub-pixel scrolling and non-integer scale
- Holland's display uses a fractional scale (`minf(display_scale.x, display_scale.y)`) with the t3ssel8r filter, and offers a switch for integer scales: when `sub_pixel_movement_at_integer_scale` is off and the scale is whole, the sprite position is rounded to whole screen pixels. — [display2.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/display2.gd)
- ProPixelizer: "If the target is upscaled onto the screen by a non-integer multiple, aliasing of the low-resolution target will occur, causing rows and columns of pixels to be of different sizes and interrupting the staircase. ProPixelizer provides a pixel art antialiasing filter to mitigate this effect." — [ProPixelizer, Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts)

### Inferences
- One form covers the whole family (reconstruction). Let `t = uv * texSize`, `seam = floor(t + 0.5)`, `x = t - seam` in [-0.5, 0.5], and `w` = texels per screen pixel. Each filter samples bilinearly at `t' = seam + g(x)`, where `g` is -0.5 on the left of a band, +0.5 on the right, and ramps inside it:

  | Filter | Band width (screen px) | Ramp | Width source | Centred on seam |
  |---|---|---|---|---|
  | Cole Cecil | 1 | linear | uniform `texelsPerPixel` | yes |
  | CSantos 2014 | fixed `2 * alpha` texels (0.14 texel in demo) | linear | constant | yes |
  | CSantos follow-up | 1.4 | linear | `0.7 * fwidth` | yes |
  | IQ (Shadertoy reply), Možeiko, Blocky, BGolus linear at width 1 | 1 | linear | `fwidth` (Blocky: Euclidean length) | yes |
  | CptPotato | 1 | linear | Euclidean derivative length, `textureGrad` | yes |
  | d7samurai / Fat Pixel | 1 | linear | `fwidth` or uniform | no (band sits wholly on one side of the seam) |
  | t3ssel8r | 1, clamped to at most one texel | smoothstep | `fwidth`, `textureGrad` | yes (via the `- 0.5 * box_size` term) |
  | Klems, BGolus smoothstep at width 1.5 | 1.5 | smoothstep | `0.75 * fwidth` each side | yes |
  | Themaister band-limited, single tap | 2 (`d` each side), up to the whole texel | sine | `fwidth`; libretro scales by `SMOOTHNESS + 0.5` | yes |
  | Themaister `sharp-bilinear` | `k / floor(k)`, between 1 and 2 | linear | uniform integer prescale `floor(k)` | yes |
  | IQ article, `smootheststep` | whole texel, independent of scale | quintic / seventh-order | none | yes |

  The table rows are my reading of the quoted code, not statements by the authors.
- A linear ramp one screen pixel wide is the exact box filter for an axis-aligned blit (reconstruction). A screen pixel of width `w` texels centred at distance `x` past a seam, `0 <= x <= w/2`, overlaps the previous texel by fraction `0.5 - x/w`. Cole Cecil's coordinate puts the bilinear sample `x/w` past the seam, where the hardware weight of the previous texel is also `0.5 - x/w`. The match is exact and separable in x and y. So for a translated, uniformly scaled full-screen image, Cole Cecil / IQ / CptPotato produce true area coverage: every texel has the same apparent size at any scale, and a sub-pixel scroll changes edge pixels linearly with position.
- At an integer scale with the image aligned to the screen, no screen-pixel centre falls strictly inside a one-pixel band (centres are at odd multiples of `w/2` from the seam), so the one-pixel filters return exactly nearest-neighbour output. This matches CptPotato's "Integer scales will remain pixel-perfect". Once a sub-pixel scroll offset is added, the same filter blends one screen pixel along each texel edge, which is what makes the snap-compensation shift look continuous. Holland's `sub_pixel_movement_at_integer_scale` switch is the choice between that blend and whole-screen-pixel stepping.
- `sharp-bilinear` equals the one-pixel box filter only when the scale is a whole number. At, say, `k = 2.9` its band is `2.9 / 2 = 1.45` px wide, so it is softer than the derivative-based filters just below each integer scale. It needs no derivatives and no per-pixel division, which is why it suits a fixed full-screen pass, but it does not adapt to rotation, per-axis stretch or perspective.
- t3ssel8r's version differs from IQ's in three ways visible in the code: smoothstep instead of a linear ramp (steeper mid-slope, so slightly crisper edges and not exact coverage); a clamp of the box to one texel so that under minification it degrades to a smoothstep-bilinear filter across the whole texel; and `textureGrad` with the unwarped derivatives, so mip selection and anisotropy use the true footprint, not the discontinuous warped coordinate. CptPotato's has the last property too.
- d7samurai's one-liner places the whole transition after the seam, which is equivalent to shifting the image by half a screen pixel; that is consistent with the "shift down and left" complaint about an uncentred variant in the Handmade thread. For a full-screen blit with a compensating scroll this is a constant offset and harmless, but it should not be mixed with centred filters in one frame.
- For a single full-screen upscale of a snapped orthographic render there is no rotation or anisotropy, so `fwidth` is a constant equal to `1/k` and a uniform (Cole Cecil's approach) gives identical results without derivative instructions. Derivative-based forms matter when the low-res image is drawn on a transformed quad or in perspective.
- The blend should happen in linear light. `pixel_aa`, `pixellate`, `aann` and the band-limit shader all handle gamma explicitly. With a single-tap warped-UV filter this means the low-res texture needs an sRGB (or linear float) format so the hardware bilinear weights are applied to linear values; otherwise edge pixels come out too dark.
- Which is preferred: for a non-integer scale combined with sub-pixel scrolling, the evidence favours a one-pixel, seam-centred filter. The 3D pixel-art practitioners found (Holland, SysL, bababuyyy) all use t3ssel8r's smoothstep form. The linear form is the exact-coverage choice; Themaister's wider sine kernel trades sharpness for less aliasing in 3D minification, which a full-screen magnifying blit never encounters. No source compares them side by side in motion.

### Gaps
- t3ssel8r's shader is published only in a video; the text above is from ports whose authors credit it. I could not confirm the video's exact title (one source calls it "Crafting a Better Shader for Pixel Art Upscaling", Ebert's reference list labels the same URL "3D pixel art rendering in Unity") or whether the original has further branches.
- Klems's and Inigo Quilez's Shadertoy code is quoted through Sassone's transcription, not the originals.
- I did not retrieve the text of "Why coverage based pixel art filtering is terrible", so Themaister's case against the box filter is unreported here. It may conflict with the inference above that the box filter is the right choice for a full-screen blit.
- Sassone's article states no ranking of the filters in motion, and I found no measured comparison of linear versus smoothstep ramps for scrolling.
- The author credit for libretro's `pixel_aa` is in a file I did not fetch.

## 4. Integer versus non-integer scale: choosing the low-res target size and handling leftover screen pixels

### Takeaway
There are two policies. Fix the number of lines (commonly 180 or 360) and accept a fractional display scale, hidden by an anti-aliased upscale filter or avoided by flooring to an integer scale and letterboxing. Or fix the on-screen pixel size and let the number of texels, and so the visible world extent, vary with the window. Engines default to the first with integer scaling and black bars; the 3D pixel-art rigs use either the fractional-scale-plus-filter route (Holland) or the fixed-pixel-size route (three.js, UPixelator).

### Cited Findings
- Godot: "Since Godot 4.2, the Stretch Scale Mode setting allows you to constrain the automatically determined scale factor ... to integer values." With `fractional`, a 640×360 viewport in a 1366×768 window is shown at "scale factor ... roughly 2.133×" and "this will lead to uneven pixel scaling which results in incorrect appearance of pixel art"; with `integer`, "the viewport is displayed at a resolution of 1280×720 (scale factor is 2×). The remaining space is filled with black bars on all four sides". — [Godot docs, Multiple resolutions](https://github.com/godotengine/godot-docs/blob/master/tutorials/rendering/multiple_resolutions.rst)
- Godot: with stretch mode `viewport`, "the viewport's resolution is divided by Scale. This makes pixels look larger and reduces rendering resolution". — [Godot docs, Multiple resolutions](https://github.com/godotengine/godot-docs/blob/master/tutorials/rendering/multiple_resolutions.rst)
- Unity Pixel Perfect Camera: "By default, the Scene is rendered at the pixel perfect resolution closest to the full screen resolution"; "Upscale Render Texture" instead renders "as close as possible to the Reference Resolution, while maintaining the full screen aspect ratio" and upscales; "Crop Frame" "Crops the viewport along the checked axis with black bars to match the Reference Resolution." — [Unity 2D Pixel Perfect documentation](https://github.com/Unity-Technologies/2d-pixel-perfect/blob/master/Documentation/2D%20Pixel%20Perfect%20Camera.md)
- Holland (fixed line count, fractional scale): the game size is the sub-viewport minus two texels, the scale is `min(screen / game)` on both axes, the display rectangle is rounded to whole screen pixels and centred (`position = ((screen_size - size) / 2).round()`), and the t3ssel8r filter does the non-integer upscale. His article mentions working "at 640x360". — [display2.gd](https://github.com/We-Have-No-Gameplay/3d-pixel-art-in-godot-fork/blob/HEAD/01-camera/part03/display2.gd), [Holland article](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- three.js (fixed on-screen pixel size): `pixelsPerScreenWidth = Math.floor( rendererSize.x / params[ 'pixelSize' ] )` and likewise for height, with `pixelSize` an integer slider from 1 to 16. — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- UPixelator (fixed on-screen pixel size): "Works with both a set resolution or with `Free Aspect` even when resizing the game window", "Maintains pixel size and adjusts orthographicSize to keep objects the same size on screen", and "Supports changing screen size from even to odd game window size without flickering". — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- ProPixelizer "provides useful functions to set your low-res target resolution to an integer ratio of the screen resolution". — [ProPixelizer, Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts)
- Non-integer scale interacts with dither: "A Moiré pattern can occur when dithered objects are drawn one on texture, which is then scaled and displayed on the screen at non-integer zoom ... Movement of the objects or camera can cause these patterns to shimmer in a very distracting manner." — [ProPixelizer, Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts)
- Cole Cecil's scale uniform must come from "the dimension that doesn't get letterboxed or pillarboxed" when aspect ratios differ. Sassone's helper picks height when the screen is wider than the camera aspect and width otherwise, then divides by camera zoom. — [Cole Cecil](https://colececil.dev/blog/2017/scaling-pixel-art-without-destroying-it/), [Sassone](https://jorenjoestar.github.io/post/pixel_art_filtering/)
- Sassone on when integer-only is enough: "use both integer-only camera movement increments, and scale to only integer number. This works only for sprite based games, and it can suffice if you don't add any zoom or rotation to the game." — [Sassone](https://jorenjoestar.github.io/post/pixel_art_filtering/)

### Inferences
- The two policies as formulas (reconstruction). Fixed pixel size `k` (integer screen pixels per texel): `W = ceil(window_w / k)`, `H = ceil(window_h / k)`, add the two-texel padding, and let the last partial texel be cropped by the window edge. Nothing is left over, the scale is always whole, and the view shows more world in a bigger window. Fixed line count `H`: `k = window_h / H`, usually fractional; either use an anti-aliased filter and fill the window, or take `floor(k)` and centre the image with bars of `(window - floor(k) * size) / 2` on each side.
- 640x360 and 320x180 are popular because they divide the common 16:9 panels exactly: 640x360 is 2x at 1280x720, 3x at 1920x1080, 4x at 2560x1440 and 6x at 3840x2160; 320x180 doubles each factor. This is arithmetic, not a sourced claim. On displays with other sizes (for example 1366x768, or notched laptop panels) a fixed line count always lands on a fractional scale.
- With a fixed pixel size, an odd leftover between window size and `k * size` moves the image centre by half a texel when the window changes between even and odd sizes; UPixelator's explicit mention of even-to-odd resizing "without flickering" suggests the grid origin has to be pinned to one corner or the snap recomputed on resize. That reading is mine.
- Dither patterns argue for integer scale more strongly than outlines do: a one-pixel AA band on a 2x2 checkerboard at a fractional scale turns a large share of every texel into blend, and the beat between the dither period and the screen grid is what ProPixelizer calls moiré. If ordered dither is part of the look, the fixed-pixel-size policy is the safer one.

### Gaps
- No source states how t3ssel8r chooses his target size or scale.
- No source gives a rule for the smallest acceptable non-integer scale (for instance, whether the AA filter remains acceptable below 2x).
- Unity's newer "Stretch Fill" style options were not in the documentation version I retrieved.

## 5. Temporal issues inside the low-res image: outlines and thin features, stepped lighting bands, shadow-map edge crawl, dither and animated textures

### Takeaway
Documented mitigations are thin and mostly reduce to "make whatever produces the pattern move in whole texels or not at all": snap movers, quantise animation and brightness, snap the shadow map's projection to its own texel grid, and anchor dither to the world or the surface. Outlines are named as the place creep shows most, and no source claims a general fix for thin features under rotation.

### Cited Findings

#### Outlines and thin geometry
- Creep is "particularly noticeable in outlines"; the remedy offered is snapping relative object motion. — [ProPixelizer, Common artefacts](https://propixelizer.github.io/docs/tips_and_tricks/artefacts)
- Holland keeps outlines one texel thick with "a kernel consisting of just the up, down, left, and right texels" on depth and normals, and adds: "I'm not sure it's quite possible to create a perfect outline shader that works for all models and all camera angles at this low resolution. Low poly models with clearly defined outer edges suit best, but shader parameters still need to be tweaked to fit each scene." — [Holland article](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- "Ocassional pixel flicker might happen on alpha clipped textures or geometry edges." — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- Texel splatting derives outlines per texel in the stable buffer: "Object ID discontinuities between neighboring texels mark silhouette edges; normal discontinuities mark creases", applied as lightness shifts in OKLab. — [Ebert](https://arxiv.org/html/2603.14587v1)

#### Stepped lighting bands
- Holland: "I handle the directional light differently from other lights, smoothing out the attenuation to avoid some of the shadow flickering of a slow moving sun. Adding noise to the normals can be done as well, to help with shadow popping on flat surfaces." — [Holland article](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- View-dependent lighting moves with a snapped camera: "Unity does not treat orthographic cameras as truely infinitely distant and infinitely zoomed in. Because of that the lights slightly move with the camera and change color intensities for specular/reflective materials. This can be mitigated by moving the camera backwards from player position as screen size is the same, see `camController.extraOrthoOffset`." — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- The three.js example quantises a pulsing emissive in time as well as value: "Quantize the pulsing glow to a few discrete brightness levels to match the pixelated aesthetic", with `brightnessLevels = 6`. — [three.js example](https://github.com/mrdoob/three.js/blob/dev/examples/webgl_postprocessing_pixel.html)
- Texel splatting makes shading camera-independent by shading once per stored texel, then "OKLab posterization quantizes lightness to discrete bands". — [Ebert](https://arxiv.org/html/2603.14587v1)

#### Shadow-map edge crawl
- Microsoft's cascaded-shadow guidance: "The shimmering edge error occurs because the light projection matrix is being recalculated every time the camera moves", and for directional lights "the solution to this problem is to round the minimum/maximum value in X and Y (that make up the orthographic projection bounds) to pixel size increments." Verbatim:
  ```cpp
  vLightCameraOrthographicMin /= vWorldUnitsPerTexel;
  vLightCameraOrthographicMin = XMVectorFloor( vLightCameraOrthographicMin );
  vLightCameraOrthographicMin *= vWorldUnitsPerTexel;
  vLightCameraOrthographicMax /= vWorldUnitsPerTexel;
  vLightCameraOrthographicMax = XMVectorFloor( vLightCameraOrthographicMax );
  vLightCameraOrthographicMax *= vWorldUnitsPerTexel;
  ```
  with `fWorldUnitsPerTexel = fCascadeBound / (float)m_CopyOfCascadeConfig.m_iBufferSize;`. "Bounding the maximum size of the view frustum results in a looser fit for the orthographic projection", and "the texture is 1 pixel larger in width and height when using this technique." — [Microsoft, "Common Techniques to Improve Shadow Depth Maps"](https://learn.microsoft.com/en-us/windows/win32/dxtecharts/common-techniques-to-improve-shadow-depth-maps)
- UPixelator's tuning list for the pixelated view: "Increase the shadow resolution" and, for the built-in pipeline, "Set `Quality > Shadow Projection: Stable Fit`". — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- Ebert cites cascaded-shadow-map grid snapping (Engel 2007) as prior art for snapping an origin to a grid, and uses "shadow rays traced against scene geometry" per texel instead of shadow maps. — [Ebert](https://arxiv.org/html/2603.14587v1)

#### Dither, screen-space patterns and textures
- "Large screen space effects are not supported but repeating patterns like 2,4,8 pixels wide are, see `uPixelator.ditherRepeatSize`." — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- Prior work on stabilising dither, as summarised by the Pixelat3D authors: Pope (2017) "proposes mapping a dither matrix onto a sphere fixed in the scene to stabilize the image and reduce frame-to-frame inconsistencies during camera movement, improving rotational consistency but still exhibiting artifacts during translation", and Johansen (2025, "Dither3d: Surface-stable fractal dithering") "addresses this limitation by stabilizing the texture directly on surfaces and adapting the matrix based on the camera, maintaining a consistent apparent size." — [Ribes, Maciel, Torchelsen, "Pixelat3D", SBGames 2026](https://sol.sbc.org.br/index.php/sbgames/article/download/45414/45175/)
- Pixelat3D targets texture shimmer in perspective 3D, where "the angle between textures and the camera changes dynamically, altering the visible area of each texture"; it "uses priority maps to dynamically adjust the texture level of detail (LOD) based on object distance and viewing angle". In its 62-person study, at a distance 90.2% and 91.8% preferred the method on two questions, and the authors conclude "although there is flickering, it gets noticeably reduced with its use." — [Pixelat3D](https://sol.sbc.org.br/index.php/sbgames/article/download/45414/45175/)
- Holland builds animated water lines as "world-space, view-aligned, horizontal lines" driven by a single texture whose channels encode "direction, variance, and timing". — [Holland article](https://www.davidhol.land/articles/3d-pixel-art-rendering/)
- Stepped animation is offered as a feature, not explained as a stabiliser: ProPixelizer lists "Stepped Animation Tools", and Dylearn's grass demo lists "Stepped frame rate" and "World-space cloud simulation". — [ProPixelizer docs navigation](https://propixelizer.github.io/docs/usage/eliminate-pixel-creep), [Dylearn grass demo README](https://github.com/DylearnDev/Dylearn-3D-Pixel-Art-Grass-Demo)
- UPixelator warns that a low-res camera target makes Unity pick lower mips; its workaround is to disable mipmaps and use point filtering on source textures (built-in pipeline). — [UPixelator documentation](https://github.com/Radivarig/UPixelator_Documentation)
- Screen-space post effects applied after a stable stage are "camera-dependent" again (bloom, haze, light shafts in texel splatting). — [Ebert](https://arxiv.org/html/2603.14587v1)

### Inferences
- The shadow fix and the camera fix are the same operation applied to two different projections: round an orthographic frame's position to multiples of its own world-units-per-texel. In a pixel-art renderer both grids exist at once, and a shadow edge is only stable on screen if the shadow map is snapped in light space; snapping the view camera does nothing for it. Going further and making the shadow lookup itself per-view-texel (evaluate the shadow at the world position of the texel centre, with no filtering) gives edges that sit on the art-pixel grid, at the cost of stair-stepping at some light angles; my earlier project notes cite forum threads for that idea, and I did not re-verify them in this session.
- A slowly moving sun cannot be fixed by snapping, since the light direction changes continuously; Holland's two measures (soften the attenuation near the terminator, perturb normals so large flat faces do not flip band all at once) both spread a band transition over time and space. Quantising the sun's angle in time (stepping it every N seconds) would be the direct analogue of rotation snapping; no source describes doing that.
- UPixelator's rule that only screen-space patterns with periods of 2, 4 or 8 texels are supported follows from the snap: after snapping, the world moves under the screen in whole texels, so a screen-anchored dither stays visually attached to the world only if its phase is advanced by the camera's integer texel coordinate modulo the pattern period. A Bayer matrix indexed by `(screen_texel + camera_texel_index) mod N` is world-anchored for translation. This is a reconstruction; UPixelator does not show its code.
- Thin features (one-texel lines, small alpha-tested details, distant texture detail) flicker because they are sampled once per texel at the texel centre. The sourced options are to keep such features at least a texel wide through authoring ("Low poly models with clearly defined outer edges"), to derive lines in image space from depth, normals or object IDs so they are always exactly one texel, and to control texture detail with LOD (Pixelat3D). None of the screen-grid sources recommends supersampling inside the low-res pass.

### Gaps
- No source documents a mitigation specific to flicker of quantised lighting bands on moving or rotating objects beyond Holland's two remarks.
- No source in the pixel-art literature I found describes texel-snapped shadow maps for this look in its own words; the technique above is from general cascaded-shadow guidance.
- Animated textures: I found nothing beyond stepped frame rates and Holland's world-space water lines. In particular, nothing on keeping scrolling UV animation on the texel grid.
- No guidance found on MSAA, TAA or supersampling for the low-res pass; my earlier notes flag the same hole.
- The Pixelat3D paper has no mention of creep, snapping, t3ssel8r or ProPixelizer in its text (keyword search of the extracted PDF), so it does not address camera-induced instability.

## 6. Academic and conference treatment of 3D-to-pixel-art rendering with temporal coherence

### Takeaway
Peer-reviewed work on pixel art is almost all about still images or 2D animation; the temporal-coherence problem for real-time 3D is addressed by one 2026 arXiv paper (texel splatting), one 2026 blog reconstruction (texel marching), and a 2026 Brazilian conference paper on texture LOD. The camera-snapping technique itself appears in no paper as a contribution, only as cited practice.

### Cited Findings
- Ebert, "Texel Splatting: Perspective-Stable 3D Pixel Art", arXiv:2603.14587, submitted 15 March 2026, single author, code and demo at dylanebert.com/texel-splatting. It frames the problem as temporal coherence for stylised rendering, citing Bénard, Bousseau and Thollot's 2011 survey for the shimmer that unstable texel assignment produces, t3ssel8r's video for screen-grid snapping, and ProPixelizer for the statement that creep is solvable only under orthographic projection. — [Ebert](https://arxiv.org/html/2603.14587v1)
- tesseractcat, "Replicating the Shadowglass 3D pixel-art style", 3 February 2026 (updated 25 February): names "texel marching" and gives pseudocode for ray-marching a depth cubemap with exponential steps. Ebert distinguishes his method from it as projecting world-space quads where texel marching marches rays in screen space. — [tesseractcat](https://tesseractc.at/shadowglass), [Ebert](https://arxiv.org/html/2603.14587v1)
- Ribes, Maciel and Torchelsen, "Pixelat3D: a Technique to Render 3D Scenes with Pixel Art Aesthetics", XXV SBGames 2026 (Goiânia), Computing track: priority maps for texture LOD plus a post-process outline, evaluated with 62 participants. Its related work cites Han et al. 2018 "Deep unsupervised pixelization", Kuo, Yang and Chu 2016 "Feature-aware pixel art animation", King 2018 (the three.js pixelation pass), Pope 2017 and Johansen 2025 on dithering. — [Pixelat3D](https://sol.sbc.org.br/index.php/sbgames/article/download/45414/45175/)
- Inglis and Kaplan, "Pixelating vector line art", NPAR 2012, pp. 21-28: rasterises vector line art following pixel-artist conventions, evaluated by user study (search summary). Follow-up: Inglis, Vogel and Kaplan, "Rasterizing and antialiasing vector line art in the pixel art style" (Superpixelator), NPAR 2013, adding manual-style antialiasing. — [ACM DL 2012](https://dl.acm.org/doi/10.5555/2330147.2330153), [ACM DL 2013](https://dl.acm.org/doi/abs/10.1145/2486042.2486044)
- Gerstner, DeCarlo, Alexa, Finkelstein, Gingold and Nealen, "Pixelated image abstraction", NPAR 2012, pp. 29-36: a high-resolution image to a very low-resolution, limited-palette image by jointly optimising the pixel mapping and the palette; journal version "Pixelated image abstraction with integrated user constraints", Computers & Graphics 37(5), 2013 (search summary). — [Semantic Scholar](https://www.semanticscholar.org/paper/Pixelated-image-abstraction-Gerstner-DeCarlo/a2ec19c136440e0ed62555b23415305249cdb67c), [ACM DL](https://dl.acm.org/doi/10.1016/j.cag.2012.12.007)
- Kuo, Yang and Chu, "Feature-Aware Pixel Art Animation", Computer Graphics Forum 35(7), 2016: animates an existing pixel-art image by keyframing and warping, then optimises per-pixel for frame-to-frame smoothness. Input is 2D pixel art, not a 3D scene (search summary). — [Bath PDF](https://purehost.bath.ac.uk/ws/files/148567276/paper1228_CRC_nocopyright.pdf)
- Dead Cells: Thomas Vasseur, "Art Design Deep Dive: Using a 3D pipeline for 2D animation in Dead Cells" (Game Developer, 2018). Per search summaries: characters are 3D models with cel shading rendered at low resolution with anti-aliasing off, each frame exported with a normal map for a toon shader, chosen so one artist could retime and reuse animation without redrawing. One summary reports that leftover flickering pixels are an accepted side effect because manual cleanup would defeat the pipeline's speed. I did not open the article. — [Game Developer](https://www.gamedeveloper.com/production/art-design-deep-dive-using-a-3d-pipeline-for-2d-animation-in-i-dead-cells-i-)
- Leads from search summaries only, unverified: a 2025 article in the Indonesian journal Kohesi (vol. 10 no. 6) proposing a Blender 3D pixel-art pipeline with a temporal-stability evaluation protocol, with limited testing by its own account; and a 2024 conference paper "RETRÔ" on simulating pixel art from 3D models via non-photorealistic rendering. — [Kohesi](https://cibinstitute.id/index.php/kohesi/article/download/2236/1959/6446), [ResearchGate listing](https://www.researchgate.net/publication/366945584_An_art-oriented_pixelation_method_for_cartoon_images)
- General temporal-coherence background that surfaced: Bénard, Bousseau and Thollot's state-of-the-art report on temporal coherence for stylised animations (2011), and Bénard et al.'s dynamic solid textures (2009), which keep 2D-looking marks attached to 3D motion. Neither is about pixel art. — [ResearchGate](https://www.researchgate.net/publication/220507275_State-of-the-Art_Report_on_Temporal_Coherence_for_Stylized_Animations), [Inria PDF](https://maverick.inria.fr/Publications/2009/BBT09/BBT09.pdf)

### Inferences
- The still-image pixelisation papers (Gerstner et al., Inglis and Kaplan, Han et al.) optimise each image independently, so applied per frame they would have no temporal coherence; none of the summaries I saw claims otherwise. They are useful as statements of what good pixel art looks like, not as stabilisation methods.
- The Bénard et al. survey's framing (trade-offs between flatness, motion coherence and temporal continuity) maps directly onto the three anchoring choices seen in practice: screen grid (perfect flatness, no motion coherence without snapping), object or surface grid (motion coherence, flatness lost under perspective), and world probes (a compromise with popping at transitions). This mapping is mine.
- Dead Cells and the texel-splatting paper sit at opposite ends: one bakes offline and accepts per-frame flicker as a stylistic cost, the other builds a camera-independent texel buffer to remove it.

### Gaps
- Guilty Gear Xrd's GDC 2015 talk (limited animation, holding key poses without interpolation so 3D reads as drawn 2D) was not retrieved in this session, so I have no sourced claim for it; it is relevant as precedent for stepped animation and should be cited from the talk directly if used.
- I found no 2020-2026 paper specifically on temporally coherent pixelisation of video or of rendered 3D sequences by learning-based methods; two targeted searches returned only adjacent work.
- The Dead Cells details are from search summaries; the flicker remark in particular should be checked against the article before quoting.
- I did not open the Kohesi or RETRÔ papers.
- No GDC or SIGGRAPH talk on the t3ssel8r-style real-time pipeline was found.
