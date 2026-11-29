#!/usr/bin/env node
// Renders a bitsplat demo as a finished Sierra SCI0-style picture in one go: works out the camera
// (sierra_camera.mjs), runs SplatViewer with the Sierra look AFTER --demo (a demo resets options given before
// it), crops a shift-mode render, writes the true-size 320x190 picture and a 4:3 preview, and checks it
// against the Sierra corpus (sierra_check.mjs). Run from the bitsplat repository's root.
//
//   node .claude/skills/sierra-ega-art/scripts/sierra_render.mjs --demo NAME --horizon 50 --hero 40 --feet 165
//        [--at X,Z] [--mode mixed|pitch|shift] [--max-lean DEGREES] [--match perceptual|hue]
//        [--style any|flat|painterly] [--out renders/NAME] [--no-build] [-- MORE SPLATVIEWER OPTIONS]
//
// Pass exactly the camera options the scene's Sierra.Stage line was made with; the script warns if they differ.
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
if (!demo || opt('--horizon') === undefined) {
  console.error('usage: sierra_render.mjs --demo NAME --horizon ROW --hero ROWS --feet ROW [--at X,Z] [--mode mixed|pitch|shift] [--max-lean DEGREES] [--match perceptual|hue] [--style any|flat|painterly] [--out PATH] [--no-build] [-- options]');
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

const camArgs = ['--horizon', opt('--horizon'), '--hero', opt('--hero', '40'), '--feet', opt('--feet', '165'), '--json'];
for (const name of ['--at', '--mode', '--max-lean', '--person', '--framing']) if (opt(name) !== undefined) camArgs.push(name, opt(name));
const cam = spawnSync('node', [join(here, 'sierra_camera.mjs'), ...camArgs], { encoding: 'utf8' });
if (cam.status !== 0) { console.error(cam.stderr); process.exit(1); }
const camera = JSON.parse(cam.stdout);
console.log(`camera: ${camera.mode} mode, eye ${camera.eye.join(', ')}, pitch ${camera.pitchDegrees} degrees, lens ${camera.focalRows} rows`);
console.log(`  ${camera.stage}`);

// Two things the scene's source can get wrong that the picture would not show plainly: --supersample in its
// SceneDefaults (applied when --demo is read, and no later option removes it), and a Stage line made for a
// different camera (everything drawn in picture space would land in the wrong place).
function swiftFiles(dir) {
  let out = [];
  for (const name of readdirSync(dir)) { const p = join(dir, name); if (statSync(p).isDirectory()) out = out.concat(swiftFiles(p)); else if (name.endsWith('.swift')) out.push(p); }
  return out;
}
try {
  const files = swiftFiles('Sources/SplatViewer');
  const sources = Object.fromEntries(files.map((f) => [f, readFileSync(f, 'utf8')]));
  const demos = sources['Sources/SplatViewer/Demos.swift'] ?? '';
  const key = demos.match(new RegExp(`"${demo}":\\s*SceneDefaults\\.(\\w+)`))?.[1];
  if (key) for (const text of Object.values(sources)) {
    const line = text.match(new RegExp(`static let ${key}\\s*=\\s*"([^"]*)"`))?.[1];
    if (line?.includes('--supersample')) console.warn(`warning: SceneDefaults.${key} contains --supersample, which invents colours along edges; take it out (no option given after --demo removes it)`);
  }
  const home = Object.entries(sources).find(([, t]) => t.includes(`DemoModel(name: "${demo}"`));
  const stages = home ? [...home[1].matchAll(/Sierra\.Stage\(eye: SIMD3\(([^)]*)\), pitch: ([-\d.e]+), focalRows: ([-\d.e]+), centreRow: ([-\d.e]+)\)/g)] : [];
  const want = camera.stage.match(/eye: SIMD3\(([^)]*)\), pitch: ([-\d.e]+), focalRows: ([-\d.e]+), centreRow: ([-\d.e]+)/);
  const nums = (m) => [...m[1].split(',').map(Number), +m[2], +m[3], +m[4]];
  for (const m of stages) {
    const a = nums(m), b = nums(want);
    if (a.some((v, i) => Math.abs(v - b[i]) > 0.02 * Math.max(1, Math.abs(b[i])))) {
      console.warn(`warning: ${home[0]} has a Stage made for another camera:\n  ${m[0]}\nbut these options give:\n  ${camera.stage}\nrender with the camera options the Stage was made for, or paste the new line`);
    }
  }
} catch { /* not in a bitsplat checkout: skip the checks */ }

const match = opt('--match', 'perceptual');
// No --supersample: it averages every pixel two shapes share and the palette then turns the average into a third
// colour. --no-lod keeps each piece at the density it was built with, so single pixels stay single.
const look = ['--perspective', '--top-k', '0', '--no-lit', '--palette', 'ega', '--palette-match', match, '--dither', '1', '--dither-pattern', 'checker', '--filter', '0.05', '--no-lod'];
const raw = `${out}-render.png`;
const run = spawnSync(viewer, ['--demo', demo, ...look, ...camera.options.split(' '), ...extra, '--snapshot', raw], { encoding: 'utf8' });
const said = `${run.stdout}${run.stderr}`.split('\n').filter((l) => l && !l.startsWith('palette:'));
if (run.status !== 0) { console.error(said.join('\n')); process.exit(1); }
console.log(said.join('\n'));

const frame = ['--out', `${out}.png`, '--preview', `${out}-crt.png`];
if (camera.crop) frame.push('--crop', `${camera.crop.top}`);
const f = spawnSync('node', [join(here, 'sierra_frame.mjs'), raw, ...frame], { encoding: 'utf8' });
if (f.status !== 0) { console.error(f.stderr); process.exit(1); }
process.stdout.write(f.stdout);
const c = spawnSync('node', [join(here, 'sierra_check.mjs'), `${out}.png`, '--style', opt('--style', 'any')], { encoding: 'utf8' });
process.stdout.write(c.stdout || c.stderr);
console.log(`\nLook at ${out}-crt.png before you report on it.`);
