#!/usr/bin/env node
// Rebuilds sierra_reference.json, the ranges sierra_check.mjs compares against, from a folder of game folders of
// 320x190 (or 320x200) background PNGs, such as SCI Companion's `extract pic --screen visual` output.
//
//   node build_reference.mjs PICS_FOLDER [--out sierra_reference.json] [--flat-below 0.3]
//
// Each subfolder is a game. Pictures that are mostly white (overlays drawn over another picture) or nearly empty
// are left out. A game whose median picture is dithered less than --flat-below counts as flat, the rest painterly.

import { readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { decodePNG, toArtGrid, measure } from './sierra_check.mjs';

const args = process.argv.slice(2);
const opt = (name, fallback) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : fallback; };
const root = args.find((a, i) => !a.startsWith('--') && !(i > 0 && ['--out', '--flat-below'].includes(args[i - 1])));
if (!root) { console.error('usage: node build_reference.mjs PICS_FOLDER [--out sierra_reference.json] [--flat-below 0.3]'); process.exit(2); }
const out = opt('--out', join(dirname(fileURLToPath(import.meta.url)), 'sierra_reference.json'));
const flatBelow = Number(opt('--flat-below', 0.3));

const keys = ['colours', 'unitsUsed', 'ditherPairs', 'black', 'neutral', 'dithered', 'detailDensity', 'detailTop', 'detailMiddle', 'detailBottom',
  'detailX', 'detailY', 'thinLines', 'thinDarkShare', 'lightFromLeft', 'lightFromAbove', 'verticalsStraight', 'skyRows'];
const rows = [];
for (const game of readdirSync(root).sort()) {
  const dir = join(root, game);
  if (!statSync(dir).isDirectory()) continue;
  for (const f of readdirSync(dir).filter((n) => /visual\.png$|^pic.*\.png$/i.test(n) && !/priority|control/i.test(n)).sort()) {
    let g;
    try { g = toArtGrid(decodePNG(readFileSync(join(dir, f))), undefined); } catch { continue; }
    if (g.W !== 320 || ![190, 200].includes(g.H)) continue;
    const m = measure(g);
    if ((m.shares.white ?? 0) > 0.4 || m.detailDensity < 0.01) continue;
    rows.push({ game, file: f, ...m });
  }
}
if (!rows.length) { console.error('No 320x190 pictures found'); process.exit(1); }
const q = (a, p) => { const s = a.filter(Number.isFinite).sort((x, y) => x - y); return s.length ? +s[Math.min(s.length - 1, Math.floor(p * s.length))].toFixed(4) : null; };
const dist = (subset) => Object.fromEntries(keys.map((k) => { const a = subset.map((r) => r[k]); return [k, { p10: q(a, 0.1), p25: q(a, 0.25), p50: q(a, 0.5), p75: q(a, 0.75), p90: q(a, 0.9), n: a.filter(Number.isFinite).length }]; }));
const games = {};
for (const g of [...new Set(rows.map((r) => r.game))]) games[g] = Object.fromEntries(keys.map((k) => [k, q(rows.filter((r) => r.game === g).map((r) => r[k]), 0.5)]));
const flat = new Set(Object.entries(games).filter(([, m]) => m.dithered < flatBelow).map(([g]) => g));
const ref = { source: `${root}, ${Object.keys(games).length} games`, pics: rows.length, any: dist(rows), flat: dist(rows.filter((r) => flat.has(r.game))),
  painterly: dist(rows.filter((r) => !flat.has(r.game))), games };
writeFileSync(out, JSON.stringify(ref, null, 1));
console.log(`Wrote ${out}: ${rows.length} pictures from ${Object.keys(games).length} games (flat: ${[...flat].join(', ') || 'none'})`);
