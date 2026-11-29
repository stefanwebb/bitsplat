#!/usr/bin/env node
// Works out a bitsplat camera that frames a scene the way Sierra's SCI0 backgrounds are framed: eye level at a
// chosen row, and a standing figure a chosen number of rows tall with its feet on a chosen row. The picture is
// rendered at its finished size, 320x190 art pixels, with --fov setting the lens and --lens-shift moving the
// horizon up or down without tilting the camera.
//
//   node sierra_camera.mjs --horizon 50 --hero 40 --feet 165 [--lens 200] [--mode shift|mixed|pitch]
//                          [--max-lean 2] [--match pairs|perceptual|hue] [--rows 190] [--person 1.7] [--at X,Z]
//                          [--framing 10] [--json]
//
//   --horizon  row of eye level in the finished 320x190 picture (0 = top; negative = above the picture)
//   --hero     height in rows of a standing person whose feet are on --feet (Sierra: 33 to 53)
//   --feet     row where that person's feet are drawn at that size (Sierra: about 150 to 175)
//   --lens     focal length in art rows (default 200, measured from Sierra's floor tiles: 65 degrees across).
//              Longer flattens the perspective (side walls narrow, the floor recedes slowly); shorter steepens it
//   --mode     shift (default): a level camera with the lens shifted to put the horizon on its row, so vertical
//                     edges stay exactly vertical, as in Sierra's art
//              pitch: tilt the camera down instead (vertical edges lean towards a point below the picture)
//              mixed: tilt only until vertical edges at the picture's sides lean --max-lean degrees (default 2),
//                     shift for the rest
//   --match    how the scene's dithers are chosen, for the look printed with the camera: pairs (default;
//              --dither-pairs, every pair reachable, Sierra.Match .pairs), perceptual or hue (the older modes,
//              45 pairs each, Sierra.Match .perceptual or .hue)
//   --person   that person's height in scene units (bitsplat scenes use about 1.7 for a person)
//   --at       where on the ground (x, z) that person stands; the camera looks down -z at it
//   --framing  the radius the scene sets in `model.framing` (SierraKit uses 10)
//
// Prints the SplatViewer camera options, the whole SceneDefaults line (look and camera), and the Sierra.Stage
// line to paste into the scene; --json prints them all as JSON (sierra_render.mjs reads that).

const ASPECT = 1 / 1.2;                          // SCI0 art pixels on a 4:3 screen: 1.2 times as tall as wide
const HALF_WIDTH = 160 * ASPECT;                 // half the picture's width, in rows

const args = process.argv.slice(2);
const opt = (name, fallback) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : fallback; };
const fail = (message) => { console.error(message); process.exit(2); };
const num = (name, fallback) => { const v = opt(name); if (v === undefined) return fallback; const n = Number(v); if (!Number.isFinite(n)) fail(`${name} expects a number`); return n; };
const usage = 'usage: node sierra_camera.mjs --horizon ROW --hero ROWS --feet ROW [--lens ROWS] [--mode shift|mixed|pitch] [--max-lean DEGREES] [--match pairs|perceptual|hue] [--rows 190] [--person 1.7] [--at X,Z] [--framing 10] [--json]';
if (args.includes('-h') || args.includes('--help') || opt('--horizon') === undefined) { console.error(usage); process.exit(args.includes('-h') || args.includes('--help') ? 0 : 2); }

const rows = num('--rows', 190), horizon = num('--horizon'), hero = num('--hero', 40), feet = num('--feet', 165);
const lens = num('--lens', 200), person = num('--person', 1.7), framing = num('--framing', 10), maxLean = num('--max-lean', 2);
const mode = opt('--mode', 'shift'), match = opt('--match', 'pairs');
const [atX, atZ] = (opt('--at', '0,0')).split(',').map(Number);
if (!['shift', 'mixed', 'pitch'].includes(mode)) fail('--mode expects shift, mixed or pitch');
if (!['pairs', 'perceptual', 'hue'].includes(match)) fail('--match expects pairs, perceptual or hue');
if (feet <= horizon) fail('--feet must be below --horizon (a larger row number): the ground is below eye level');
if (hero <= 0 || hero >= feet - horizon) fail(`--hero must be between 0 and ${feet - horizon} rows here: a person taller than the gap between the horizon and their feet would have the camera's eye below their head, and Sierra's camera is always above it`);
const fovDegrees = 2 * Math.atan(rows / 2 / lens) * 180 / Math.PI;
if (!(fovDegrees >= 5 && fovDegrees <= 150)) fail(`--lens ${lens} gives a ${fovDegrees.toFixed(1)}-degree field of view; bitsplat's --fov takes 5 to 150 (a lens from ${Math.ceil(rows / 2 / Math.tan(75 * Math.PI / 180))} to ${Math.floor(rows / 2 / Math.tan(2.5 * Math.PI / 180))} rows)`);

// The camera is tilted down by `pitch` and its optical axis crosses the picture on row `centre`; the horizon is
// then on row centre - lens * tan(pitch). Shift keeps pitch 0 and moves the axis; pitch keeps the axis on the
// middle row; mixed tilts as far as the lean allows and shifts the rest.
const pitchOnly = Math.atan((rows / 2 - horizon) / lens);
const leanOf = (p) => Math.atan(HALF_WIDTH * Math.tan(Math.abs(p)) / lens) * 180 / Math.PI;
let pitch = 0;
if (mode === 'pitch') pitch = pitchOnly;
if (mode === 'mixed') pitch = Math.sign(pitchOnly) * Math.min(Math.abs(pitchOnly), Math.atan(Math.tan(maxLean * Math.PI / 180) * lens / HALF_WIDTH));
const centre = horizon + lens * Math.tan(pitch);
const lensShift = (centre - rows / 2) / rows;   // in picture heights; bitsplat takes -2 to 2
if (Math.abs(lensShift) > 2) fail(`the horizon on row ${horizon} needs a lens shift of ${lensShift.toFixed(2)} picture heights; bitsplat takes -2 to 2 (use --mode mixed or pitch, or a shorter --lens)`);

// A point seen at angle b below the horizontal lands on row centre + lens * tan(b - pitch).
const below = (row) => pitch + Math.atan((row - centre) / lens);
const feetAngle = below(feet), headAngle = below(feet - hero);
const distance = person / (Math.tan(feetAngle) - Math.tan(headAngle));      // along the ground to the person
const eyeHeight = distance * Math.tan(feetAngle);
const eye = [atX, eyeHeight, atZ + distance];
const reach = framing * 1.1 / Math.tan(fovDegrees * Math.PI / 360);         // Camera.frame's distance at --zoom 1
const target = [eye[0], eye[1] - Math.sin(pitch) * reach, eye[2] - Math.cos(pitch) * reach];
const across = 2 * HALF_WIDTH / lens * Math.hypot(distance, eyeHeight - person / 2);

const f = (v, d = 3) => +v.toFixed(d);
const options = ['--perspective', '--yaw', '0', '--pitch', `${f(pitch, 5)}`, '--fov', `${f(fovDegrees, 4)}`, '--lens-shift', `0,${f(lensShift, 5)}`,
  '--zoom', '1', '--target', target.map((v) => f(v)).join(','), '--pixels-high', `${rows}`, '--pixel-aspect', '0.8333333', '--size', `1600x${rows * 6}`];
// The Sierra look: the 16 EGA colours, 50% checkerboards only, unlit, no supersampling (it would average the
// pixels two shapes share into a third colour), and a narrow filter and no level of detail so that every shape
// covers exactly the pixels inside its outline.
const look = ['--perspective', '--top-k', '0', '--no-lit', '--palette', 'ega', '--palette-match', match === 'hue' ? 'hue' : 'perceptual',
  '--dither', '1', '--dither-pattern', 'checker', ...(match === 'pairs' ? ['--dither-pairs'] : []), '--no-supersample', '--filter', '0.05', '--no-lod'];
const stage = `Sierra.Stage(eye: SIMD3(${eye.map((v) => f(v)).join(', ')}), pitch: ${f(pitch, 5)}, focalRows: ${f(lens, 2)}, centreRow: ${f(centre, 2)})`;
const out = {
  mode, match, options: options.join(' '), look: look.join(' '), defaults: [...look, ...options.slice(1)].join(' '), stage,
  eye: eye.map((v) => f(v)), eyeHeight: f(eyeHeight), distanceToPerson: f(distance), pitchDegrees: f(pitch * 180 / Math.PI, 2),
  focalRows: f(lens, 2), fovDegrees: f(fovDegrees, 4), lensShift: f(lensShift, 5), centreRow: f(centre, 2), sierraFocalRows: 200,
  edgeLeanDegrees: f(leanOf(pitch), 2), widthAtPerson: f(across, 2), personHeights: f(eyeHeight / person, 2),
};
if (args.includes('--json')) { console.log(JSON.stringify(out, null, 1)); process.exit(0); }

console.log(`Camera (${mode} mode): eye at (${out.eye.join(', ')}), ${out.eyeHeight} units up (${out.personHeights} person-heights) and ${out.distanceToPerson} back from the person at (${atX}, ${atZ})`);
console.log(`  lens ${out.focalRows} rows (${out.fovDegrees} degrees high; Sierra's art is about 200), pitch ${out.pitchDegrees} degrees, lens shift ${out.lensShift} picture heights`);
console.log(`  the picture spans ${out.widthAtPerson} units across at the person`);
if (pitch !== 0) console.log(`  vertical edges at the picture's sides lean ${out.edgeLeanDegrees} degrees${out.edgeLeanDegrees > 0.5 ? ' (Sierra drew them exactly vertical: --mode shift keeps them so)' : ''}`);
if (out.personHeights < 1.2 || out.personHeights > 3.5) console.log(`  note: Sierra's eye is usually 2-3 person-heights up (Camelot's grand halls 1.3); this one is ${out.personHeights}`);
console.log(`SplatViewer camera options (after --demo NAME):\n  ${out.options}`);
console.log(`SceneDefaults line (the look and the camera, so --demo NAME --snapshot out.png renders the finished picture):\n  "${out.defaults}"`);
console.log(`For SierraKit, to place things by picture position:\n  let stage = ${stage}`);
console.log(`  let match: Sierra.Match = .${match}`);
