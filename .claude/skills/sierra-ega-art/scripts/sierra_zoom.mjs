#!/usr/bin/env node
// Looks closely at part of a picture: an enlarged crop with a pixel grid (for the Read tool), and a list of stray
// pixels, those that match none of their four neighbours (fringes, broken dithers, splat gaps, lone specks).
//
//   node sierra_zoom.mjs picture.png [--region C0,R0,C1,R1] [--scale 8] [--out zoom.png] [--strays]
//
// The picture can be the true-size 320x190 PNG or an enlarged render (the art grid is found as sierra_check does).
// --region takes art-pixel columns and rows (inclusive); the default is the whole picture at scale 3.

import { readFileSync, writeFileSync } from 'node:fs';
import { decodePNG, encodePNG, toArtGrid, EGA, NAMES } from './sierra_check.mjs';

const args = process.argv.slice(2);
const opt = (name, fallback) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : fallback; };
const file = args.find((a, i) => !a.startsWith('--') && !(i > 0 && ['--region', '--scale', '--out'].includes(args[i - 1])));
if (!file) { console.error('usage: node sierra_zoom.mjs picture.png [--region C0,R0,C1,R1] [--scale 8] [--out zoom.png] [--strays]'); process.exit(2); }
const g = toArtGrid(decodePNG(readFileSync(file)));
const [c0, r0, c1, r1] = (opt('--region') ?? `0,0,${g.W - 1},${g.H - 1}`).split(',').map(Number);
const scale = Number(opt('--scale', opt('--region') ? 8 : 3));
const at = (x, y) => g.idx[y * g.W + x];

// Stray pixels: unlike all four neighbours and not part of any 2x2 checkerboard (a b / b a), so a dither's own
// dots are not counted. Sierra's painterly pictures have some (texture dots); a bitsplat render should have few,
// and clusters of them along edges mean fringes, along layers fighting, or a dither on a shape too thin for it.
const inChecker = new Uint8Array(g.W * g.H);
for (let y = 0; y < g.H - 1; y++) for (let x = 0; x < g.W - 1; x++) {
  const a = at(x, y), b = at(x + 1, y);
  if (a !== b && at(x + 1, y + 1) === a && at(x, y + 1) === b) for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [1, 1]]) inChecker[(y + dy) * g.W + x + dx] = 1;
}
const strays = [];
for (let y = Math.max(1, r0); y <= Math.min(g.H - 2, r1); y++) for (let x = Math.max(1, c0); x <= Math.min(g.W - 2, c1); x++) {
  const c = at(x, y), n = [at(x - 1, y), at(x + 1, y), at(x, y - 1), at(x, y + 1)];
  if (n.includes(c) || inChecker[y * g.W + x]) continue;
  strays.push([x, y, c]);
}

if (opt('--out') || !args.includes('--strays')) {
  // Each art pixel drawn scale x (scale * 1.2) screen pixels, the CRT's shape, with a faint grid; strays ringed in red.
  const sx = scale, sy = Math.round(scale * 1.2), w = (c1 - c0 + 1) * sx, h = (r1 - r0 + 1) * sy;
  const rgb = new Uint8Array(w * h * 3);
  const strayAt = new Set(strays.map(([x, y]) => y * g.W + x));
  for (let y = r0; y <= r1; y++) for (let x = c0; x <= c1; x++) {
    const col = EGA[at(x, y)], ring = strayAt.has(y * g.W + x);
    for (let dy = 0; dy < sy; dy++) for (let dx = 0; dx < sx; dx++) {
      const o = (((y - r0) * sy + dy) * w + (x - c0) * sx + dx) * 3;
      const edge = dx === 0 || dy === 0;
      const border = ring && (dx === 0 || dy === 0 || dx === sx - 1 || dy === sy - 1);
      const v = border ? [255, 0, 0] : edge && scale >= 6 ? col.map((c) => (c > 127 ? c - 40 : c + 40)) : col;
      rgb[o] = v[0]; rgb[o + 1] = v[1]; rgb[o + 2] = v[2];
    }
  }
  const out = opt('--out', file.replace(/\.png$/i, '') + `-zoom-${c0}-${r0}.png`);
  writeFileSync(out, encodePNG(w, h, rgb));
  console.log(`Wrote ${out}: columns ${c0}-${c1}, rows ${r0}-${r1}, ${scale}x (strays ringed in red)`);
}
const byColour = {};
for (const [, , c] of strays) byColour[NAMES[c]] = (byColour[NAMES[c]] ?? 0) + 1;
console.log(`${strays.length} stray pixels${strays.length ? `: ${Object.entries(byColour).sort((a, b) => b[1] - a[1]).map(([k, v]) => `${k} ${v}`).join(', ')}` : ''}`);
if (args.includes('--strays')) for (const [x, y, c] of strays.slice(0, 200)) console.log(`  column ${x}, row ${y}: ${NAMES[c]}`);
