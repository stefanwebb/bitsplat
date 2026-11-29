#!/usr/bin/env node
// Works out a bitsplat camera that frames a scene the way Sierra's SCI0 backgrounds are framed: eye level at a
// chosen row, and a standing figure a chosen number of rows tall with its feet on a chosen row.
//
//   node sierra_camera.mjs --horizon 50 --hero 40 --feet 165 [--rows 190] [--person 1.7] [--at X,Z]
//                          [--framing 10] [--mode mixed|pitch|shift] [--max-lean 2] [--json]
//
//   --horizon  row of eye level in the finished 320x190 picture (0 = top; negative = above the picture)
//   --hero     height in rows of a standing person whose feet are on --feet (Sierra: 33 to 53)
//   --feet     row where that person's feet are drawn at that size (Sierra: about 150 to 175)
//   --person   that person's height in scene units (bitsplat scenes use about 1.7 for a person)
//   --at       where on the ground (x, z) that person stands; the camera looks down -z at it
//   --framing  the radius the scene sets in `model.framing` (SierraKit uses 10)
//   --mode     pitch: tilt the camera down to raise the horizon (verticals lean at the sides)
//              shift: keep the camera level and render a taller picture, then crop it (verticals stay
//                     exactly vertical, as in Sierra's art, at the cost of a longer lens)
//              mixed (default): tilt only until verticals at the sides lean --max-lean degrees (default 2),
//                     and shift for the rest; it is plain pitch when that is enough
//
// Prints the SplatViewer options and, for shift mode, the crop to apply with sierra_frame.mjs.

const FOV_Y = 0.7;                              // bitsplat's Camera.fovY, radians (fixed)
const TAN_HALF = Math.tan(FOV_Y / 2);
const ASPECT = 1 / 1.2;                         // SCI0 art pixels on a 4:3 screen: 1.2 times as tall as wide

const args = process.argv.slice(2);
const opt = (name, fallback) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : fallback; };
const num = (name, fallback) => { const v = opt(name); if (v === undefined) return fallback; const n = Number(v); if (!Number.isFinite(n)) { console.error(`${name} expects a number`); process.exit(2); } return n; };
if (args.includes('-h') || args.includes('--help') || opt('--horizon') === undefined) {
  console.error('usage: node sierra_camera.mjs --horizon ROW --hero ROWS --feet ROW [--rows 190] [--person 1.7] [--at X,Z] [--framing 10] [--mode mixed|pitch|shift] [--max-lean DEGREES] [--json]');
  process.exit(args.includes('-h') || args.includes('--help') ? 0 : 2);
}
const rows = num('--rows', 190), horizon = num('--horizon'), hero = num('--hero', 40), feet = num('--feet', 165);
const person = num('--person', 1.7), framing = num('--framing', 10);
const [atX, atZ] = (opt('--at', '0,0')).split(',').map(Number);
if (feet <= horizon) { console.error('--feet must be below --horizon (a larger row number): the ground is below eye level'); process.exit(2); }
if (hero <= 0 || hero >= feet - horizon) { console.error(`--hero must be between 0 and ${feet - horizon} rows here: a person taller than the gap between the horizon and their feet would have the camera's eye below their head, and Sierra's camera is always above it`); process.exit(2); }

function solve(mode) {
  // Rows are measured in the picture that is rendered: for shift mode a taller one, cropped afterwards.
  let total = rows, cropTop = 0, pitch;
  if (mode === 'shift') {
    total = 2 * Math.ceil(Math.max(horizon, rows - horizon));
    cropTop = total / 2 - horizon;
    pitch = 0;
  } else if (typeof mode === 'number') {
    // Tilted by `mode` radians, the horizon sits focal * tan(pitch) above the centre of a picture `total` rows
    // high; make that picture just tall enough to hold the finished one below and above the horizon.
    pitch = mode;
    const k = Math.tan(pitch) / (2 * TAN_HALF);
    total = Math.max(rows, 2 * Math.ceil((rows - horizon) / (1 + 2 * k) ), 2 * Math.ceil(horizon > 0 ? horizon / Math.max(1 - 2 * k, 1e-3) : 0));
    const f0 = total / (2 * TAN_HALF), horizonRow = total / 2 - f0 * Math.tan(pitch);
    cropTop = Math.round(horizonRow - horizon);
    if (cropTop < 0 || cropTop + rows > total) return null;
  }
  const focal = total / (2 * TAN_HALF);         // in rows
  const centre = total / 2;
  if (mode === 'pitch') pitch = Math.atan((centre - horizon) / focal);
  const y = (row) => row + cropTop;             // a row of the finished picture, in the rendered one
  // A point seen at angle b below the horizontal lands on row centre + focal * tan(b - pitch).
  const below = (row) => pitch + Math.atan((y(row) - centre) / focal);
  const feetAngle = below(feet), headAngle = below(feet - hero);
  const distance = person / (Math.tan(feetAngle) - Math.tan(headAngle));     // along the ground to the person
  const eyeHeight = distance * Math.tan(feetAngle);
  const eye = [atX, eyeHeight, atZ + distance];
  const framed = framing * 1.1 / TAN_HALF;      // Camera.frame's distance for that radius
  const zoom = 1;
  const reach = framed * zoom;
  const target = [eye[0], eye[1] - Math.sin(pitch) * reach, eye[2] - Math.cos(pitch) * reach];
  // How far a world-vertical edge at the side of the picture leans (pitch mode only).
  const halfWidth = 160 * ASPECT;               // half the picture's width, in rows
  const lean = Math.atan(halfWidth * Math.tan(pitch) / focal) * 180 / Math.PI;
  // Width of the picture at the person's distance, in scene units.
  const across = 2 * halfWidth / focal * Math.hypot(distance, eyeHeight - person / 2);
  return { mode: typeof mode === 'number' ? 'mixed' : mode, total, cropTop, pitch, focal, eyeHeight, distance, eye, target, zoom, lean, across };
}

let mode = opt('--mode', 'mixed');
const maxLean = num('--max-lean', 2);
let s = solve('pitch');
if (mode === 'mixed') {
  if (s.lean <= maxLean) mode = 'pitch';
  else {
    // the largest tilt whose side verticals lean no more than maxLean, with the rest done by shifting
    let lo = 0, hi = s.pitch, best = solve('shift');
    for (let i = 0; i < 40; i++) {
      const mid = (lo + hi) / 2, t = solve(mid);
      if (t && t.lean <= maxLean) { best = t; lo = mid; } else hi = mid;
    }
    s = best; s.mode = 'mixed';
  }
} else if (mode === 'shift') s = solve('shift');
const f = (v, d = 3) => +v.toFixed(d);
const screenPerRow = 6;                          // 1600 screen pixels across for 320 art pixels of 5x6
const size = `1600x${s.total * screenPerRow}`;
const options = ['--perspective', '--yaw', '0', '--pitch', `${f(s.pitch, 4)}`, '--zoom', `${s.zoom}`,
  '--target', s.target.map((v) => f(v)).join(','), '--pixels-high', `${s.total}`, '--pixel-aspect', '0.8333333', '--size', size];
const out = {
  mode: s.mode, options: options.join(' '),
  crop: s.total !== rows ? { top: s.cropTop, rows } : null,
  eye: s.eye.map((v) => f(v)), eyeHeight: f(s.eyeHeight), distanceToPerson: f(s.distance), pitchDegrees: f(s.pitch * 180 / Math.PI, 1),
  focalRows: f(s.focal, 1), sierraFocalRows: 200, edgeLeanDegrees: f(s.lean, 1), widthAtPerson: f(s.across, 2),
};
if (args.includes('--json')) { out.stage = `Sierra.Stage(eye: SIMD3(${out.eye.join(', ')}), pitch: ${f(s.pitch, 5)}, focalRows: ${f(s.focal, 2)}, centreRow: ${f(s.total / 2 - s.cropTop, 2)})`; console.log(JSON.stringify(out, null, 1)); process.exit(0); }
console.log(`Camera (${s.mode} mode): eye at (${out.eye.join(', ')}), ${out.eyeHeight} units up and ${out.distanceToPerson} back from the person at (${atX}, ${atZ})`);
console.log(`  pitch ${out.pitchDegrees} degrees; lens ${out.focalRows} rows (Sierra's art is about 200); the picture spans ${out.widthAtPerson} units across at the person`);
if (s.pitch > 0) console.log(`  vertical edges at the picture's sides lean ${out.edgeLeanDegrees} degrees${s.lean > 2.5 ? ' (Sierra drew them exactly vertical; consider the default mixed mode)' : ''}`);
const centreRow = s.total / 2 - s.cropTop;
out.stage = `Sierra.Stage(eye: SIMD3(${out.eye.join(', ')}), pitch: ${f(s.pitch, 5)}, focalRows: ${f(s.focal, 2)}, centreRow: ${f(centreRow, 2)})`;
console.log(`SplatViewer options (put them after --demo NAME):\n  ${out.options}`);
console.log(`For SierraKit, to place things by picture position:\n  let stage = ${out.stage}`);
if (s.total !== rows) console.log(`Then crop rows ${s.cropTop} to ${s.cropTop + rows} of the ${s.total}-row picture:\n  node sierra_frame.mjs render.png --crop ${s.cropTop} --out picture.png`);
