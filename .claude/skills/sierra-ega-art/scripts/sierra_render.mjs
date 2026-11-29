#!/usr/bin/env node
// Renders a bitsplat demo as a finished Sierra SCI0-style picture in one go: works out the camera
// (sierra_camera.mjs), runs SplatViewer with the Sierra look AFTER --demo (a demo resets options given before
// it), writes the true-size 320x190 picture and a 4:3 preview, and checks it against the Sierra corpus
// (sierra_check.mjs). Run from the bitsplat repository's root.
//
//   node .claude/skills/sierra-ega-art/scripts/sierra_render.mjs --demo NAME --horizon 50 --hero 40 --feet 165
//        [--lens ROWS] [--mode shift|mixed|pitch] [--max-lean DEGREES] [--at X,Z] [--match pairs|perceptual|hue]
//        [--style any|flat|painterly] [--out renders/NAME] [--no-build] [-- MORE SPLATVIEWER OPTIONS]
//
//   node .claude/skills/sierra-ega-art/scripts/sierra_render.mjs --demo ega-study [--style ...] [--out ...]
//        without --horizon: render the demo with its own SceneDefaults (look and camera), as `--demo NAME` does
//
// Pass exactly the camera options the scene's Sierra.Stage line was made with; the script warns if the Stage,
// the scene's `Sierra.Match` or its SceneDefaults disagree with what it renders.
//
// Writes OUT.png (true size), OUT-crt.png (the 4:3 preview to look at) and OUT-render.png (the raw snapshot).

import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const argv = process.argv.slice(2);
const split = argv.indexOf('--');
const args = split >= 0 ? argv.slice(0, split) : argv, extra = split >= 0 ? argv.slice(split + 1) : [];
const opt = (name, fallback) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : fallback; };
const demo = opt('--demo');
if (!demo) {
  console.error('usage: sierra_render.mjs --demo NAME [--horizon ROW --hero ROWS --feet ROW [--lens ROWS] [--mode shift|mixed|pitch] [--max-lean DEGREES] [--at X,Z] [--match pairs|perceptual|hue]] [--style any|flat|painterly] [--out PATH] [--no-build] [-- options]');
  process.exit(2);
}
const out = opt('--out', join('renders', demo));
mkdirSync(dirname(out) || '.', { recursive: true });
const viewer = '.build/release/SplatViewer';
if (!args.includes('--no-build')) {
  const b = spawnSync('swift', ['build', '-c', 'release'], { stdio: ['ignore', 'pipe', 'pipe'], encoding: 'utf8' });
  if (b.status !== 0) { console.error(b.stdout.split('\n').filter((l) => /error|warning: unre/.test(l)).join('\n') || b.stderr); process.exit(1); }
}
if (!existsSync(viewer)) { console.error(`${viewer} not found: run from the bitsplat repository root (and build it)`); process.exit(1); }

// The scene's source: its SceneDefaults line, its Stage line(s) and its Sierra.Match, for the checks below.
function swiftFiles(dir) {
  let found = [];
  for (const name of readdirSync(dir)) { const p = join(dir, name); if (statSync(p).isDirectory()) found = found.concat(swiftFiles(p)); else if (name.endsWith('.swift')) found.push(p); }
  return found;
}
let defaults = null, home = null;
try {
  const sources = Object.fromEntries(swiftFiles('Sources/SplatViewer').map((f) => [f, readFileSync(f, 'utf8')]));
  const key = (sources['Sources/SplatViewer/Demos.swift'] ?? '').match(new RegExp(`"${demo}":\\s*SceneDefaults\\.(\\w+)`))?.[1];
  if (key) for (const text of Object.values(sources)) defaults ??= text.match(new RegExp(`static let ${key}\\s*=\\s*"([^"]*)"`))?.[1] ?? null;
  home = Object.entries(sources).find(([, t]) => t.includes(`DemoModel(name: "${demo}"`)) ?? null;
} catch { /* not in a bitsplat checkout: skip the checks */ }
if (!home) console.warn(`warning: no scene file makes DemoModel(name: "${demo}"); is it registered in Demos.swift?`);

// The camera and look: from sierra_camera.mjs when --horizon is given, else the demo's own SceneDefaults.
let camera = null, viewerArgs;
if (opt('--horizon') !== undefined) {
  const camArgs = ['--horizon', opt('--horizon'), '--hero', opt('--hero', '40'), '--feet', opt('--feet', '165'), '--json'];
  for (const name of ['--lens', '--mode', '--max-lean', '--at', '--match', '--person', '--framing']) if (opt(name) !== undefined) camArgs.push(name, opt(name));
  const cam = spawnSync('node', [join(here, 'sierra_camera.mjs'), ...camArgs], { encoding: 'utf8' });
  if (cam.status !== 0) { console.error(cam.stderr); process.exit(1); }
  camera = JSON.parse(cam.stdout);
  console.log(`camera: ${camera.mode} mode, eye ${camera.eye.join(', ')} (${camera.personHeights} person-heights up), lens ${camera.focalRows} rows, pitch ${camera.pitchDegrees} degrees, lens shift ${camera.lensShift}`);
  console.log(`  ${camera.stage}`);
  viewerArgs = ['--demo', demo, ...camera.defaults.split(' '), ...extra];
} else {
  if (!defaults) { console.error(`--demo ${demo} has no SceneDefaults line to render from; give --horizon, --hero and --feet`); process.exit(2); }
  if (!/--fov|--lens-shift|--pitch/.test(defaults)) console.warn(`warning: SceneDefaults for ${demo} has no camera; give --horizon, --hero and --feet, or paste sierra_camera.mjs's SceneDefaults line into the scene`);
  console.log(`rendering ${demo} with its SceneDefaults:\n  ${defaults}`);
  viewerArgs = ['--demo', demo, ...extra];
}

// The Stage the camera implies, worked out from SplatViewer options (the same arithmetic as sierra_camera.mjs).
function stageFrom(options) {
  const words = options.split(/\s+/), val = (n) => { const i = words.lastIndexOf(n); return i >= 0 ? words[i + 1] : undefined; };
  const fov = Number(val('--fov') ?? 0.7 * 180 / Math.PI), pitch = Number(val('--pitch') ?? 0), zoom = Number(val('--zoom') ?? 1);
  const rows = Number(val('--pixels-high') ?? 190), shift = Number((val('--lens-shift') ?? '0,0').split(',')[1]);
  const target = (val('--target') ?? '0,0,0').split(',').map(Number), reach = zoom * 10 * 1.1 / Math.tan(fov * Math.PI / 360);
  return { eye: [target[0], target[1] + Math.sin(pitch) * reach, target[2] + Math.cos(pitch) * reach], pitch,
    focalRows: rows / 2 / Math.tan(fov * Math.PI / 360), centreRow: rows / 2 + shift * rows, rows };
}
const rendered = camera ? camera.defaults : defaults ?? '';
const used = stageFrom([defaults ?? '', ...(camera ? [camera.defaults] : []), ...extra].join(' '));

// What the source can get wrong that the picture would not show plainly.
if (home) {
  const text = home[1];
  for (const m of text.matchAll(/Sierra\.Stage\(eye: SIMD3\(([^)]*)\), pitch: ([-\d.e]+), focalRows: ([-\d.e]+), centreRow: ([-\d.e]+)\)/g)) {
    const a = [...m[1].split(',').map(Number), +m[2], +m[3], +m[4]], b = [...used.eye, used.pitch, used.focalRows, used.centreRow];
    if (a.some((v, i) => Math.abs(v - b[i]) > 0.02 * Math.max(1, Math.abs(b[i])))) {
      const f = (v) => +v.toFixed(3);
      console.warn(`warning: ${home[0]} has a Stage made for another camera:\n  ${m[0]}\nbut this render's camera gives:\n  Sierra.Stage(eye: SIMD3(${used.eye.map(f).join(', ')}), pitch: ${f(used.pitch)}, focalRows: ${f(used.focalRows)}, centreRow: ${f(used.centreRow)})\nrender with the camera options the Stage was made for, or paste the new line`);
    }
  }
  const sceneMatch = text.match(/let match: Sierra\.Match = \.(\w+)/)?.[1];
  const words = (rendered + ' ' + extra.join(' ')).split(/\s+/);
  const pairsOn = words.lastIndexOf('--dither-pairs') > words.lastIndexOf('--no-dither-pairs');
  const matchOn = words[words.lastIndexOf('--palette-match') + 1];
  const renderedMatch = pairsOn ? 'pairs' : matchOn ?? 'perceptual';
  if (sceneMatch && sceneMatch !== renderedMatch) console.warn(`warning: ${home[0]} authors its dithers for Sierra.Match .${sceneMatch} but this render uses ${renderedMatch === 'pairs' ? '--dither-pairs' : `--palette-match ${renderedMatch} without --dither-pairs`}: its checkerboards will come out as other pairs. Render with --match ${sceneMatch}, or change the scene's match`);
}
if (defaults && /--supersample/.test(defaults)) console.warn('warning: the SceneDefaults line contains --supersample, which averages the pixels two shapes share into a third colour; this render turns it off again with --no-supersample, but --demo NAME alone would not. Take it out');
if (defaults && camera && /--fov|--lens-shift/.test(defaults)) {
  const own = stageFrom(defaults), near = (a, b) => Math.abs(a - b) <= 0.01 * Math.max(1, Math.abs(b));
  const same = [...own.eye, own.pitch, own.focalRows, own.centreRow].every((v, i) => near(v, [...used.eye, used.pitch, used.focalRows, used.centreRow][i]));
  if (!same) console.warn('warning: the SceneDefaults line has a different camera; this render replaces it with the one from --horizon/--hero/--feet, but --demo NAME alone would use its own. Paste the SceneDefaults line printed at the end');
}

const raw = `${out}-render.png`;
const run = spawnSync(viewer, [...viewerArgs, ...(camera ? [] : ['--no-supersample']), '--snapshot', raw], { encoding: 'utf8' });
const said = `${run.stdout}${run.stderr}`.split('\n').filter((l) => l && !l.startsWith('palette:'));
if (run.status !== 0) { console.error(said.join('\n')); process.exit(1); }
console.log(said.join('\n'));

const frame = ['--out', `${out}.png`, '--preview', `${out}-crt.png`];
const fr = spawnSync('node', [join(here, 'sierra_frame.mjs'), raw, ...frame], { encoding: 'utf8' });
if (fr.status !== 0) { console.error(fr.stderr); process.exit(1); }
process.stdout.write(fr.stdout);
const c = spawnSync('node', [join(here, 'sierra_check.mjs'), `${out}.png`, '--style', opt('--style', 'any')], { encoding: 'utf8' });
process.stdout.write(c.stdout || c.stderr);
if (camera) console.log(`\nTo make --demo ${demo} render this picture by itself, set its SceneDefaults to:\n  "${camera.defaults}"`);
console.log(`\nLook at ${out}-crt.png before you report on it.`);
