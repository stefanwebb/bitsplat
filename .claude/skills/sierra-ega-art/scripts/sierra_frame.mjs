#!/usr/bin/env node
// Turns a bitsplat snapshot into a finished Sierra-style picture: finds the art grid, optionally crops it to the
// rows a shift-mode camera asked for, and writes the true-size 320x190 picture (one pixel per art pixel, exact EGA
// colours) and a 4:3 preview at the shape it would have on a CRT.
//
//   node sierra_frame.mjs render.png [--crop TOP] [--rows 190] [--out picture.png] [--preview preview.png]
//                         [--menu-bar]
//
//   --crop TOP   keep rows TOP .. TOP+rows of the art grid (from sierra_camera.mjs in shift mode)
//   --menu-bar   add the 10 black lines above the picture that SCI0 kept for its menu bar (320x200 out)

import { readFileSync, writeFileSync } from 'node:fs';
import { decodePNG, encodePNG, toArtGrid, EGA } from './sierra_check.mjs';

const args = process.argv.slice(2);
const opt = (name) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
const input = args.find((a, i) => !a.startsWith('--') && !(i > 0 && ['--crop', '--rows', '--out', '--preview'].includes(args[i - 1])));
if (!input) { console.error('usage: node sierra_frame.mjs render.png [--crop TOP] [--rows 190] [--out picture.png] [--preview preview.png] [--menu-bar]'); process.exit(2); }
const grid = toArtGrid(decodePNG(readFileSync(input)));
const rows = Number(opt('--rows') ?? 190);
let top = opt('--crop') !== undefined ? Number(opt('--crop')) : Math.max(0, Math.floor((grid.H - rows) / 2));
if (top + rows > grid.H) { console.error(`The art grid is only ${grid.H} rows; cannot take rows ${top} to ${top + rows}`); process.exit(1); }
const W = Math.min(320, grid.W), left = Math.max(0, Math.floor((grid.W - W) / 2));
const bar = args.includes('--menu-bar') ? 10 : 0;
const H = rows + bar;
const rgb = new Uint8Array(W * H * 3);
for (let y = 0; y < rows; y++) for (let x = 0; x < W; x++) rgb.set(EGA[grid.idx[(top + y) * grid.W + left + x]], ((y + bar) * W + x) * 3);
const out = opt('--out') ?? input.replace(/\.png$/i, '') + '-320.png';
writeFileSync(out, encodePNG(W, H, rgb));
console.log(`Wrote ${out} (${W}x${H}, art grid ${grid.W}x${grid.H}, rows ${top}..${top + rows})`);
if (opt('--preview')) {
  const SX = 5, SY = 6, prgb = new Uint8Array(W * SX * H * SY * 3);
  for (let y = 0; y < H * SY; y++) for (let x = 0; x < W * SX; x++) prgb.set(rgb.subarray(((Math.floor(y / SY)) * W + Math.floor(x / SX)) * 3, ((Math.floor(y / SY)) * W + Math.floor(x / SX)) * 3 + 3), (y * W * SX + x) * 3);
  writeFileSync(opt('--preview'), encodePNG(W * SX, H * SY, prgb));
  console.log(`Wrote ${opt('--preview')} (${W * SX}x${H * SY}, the 4:3 shape of a CRT)`);
}
