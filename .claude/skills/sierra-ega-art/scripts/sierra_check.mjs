#!/usr/bin/env node
// Measures a 16-colour picture the way Sierra's SCI0 backgrounds were measured, and compares it with them.
//
//   node sierra_check.mjs picture.png [--grid 320x190] [--style any|flat|painterly] [--json] [--measure COLOUR]
//
// The picture can be a true-size art grid (320x190 or 320x200) or an enlarged render (e.g. bitsplat's
// 1600x1140 snapshot of a 320x190 grid): the art grid is found from the runs of equal pixels, or given
// with --grid. Every art pixel is matched to the nearest of the 16 EGA colours.
//
// Reference ranges come from 918 backgrounds of ten Sierra SCI0 games (King's Quest I and IV, Space Quest
// III, Leisure Suit Larry 2 and 3, Police Quest 2, Hero's Quest, Quest for Glory II, Codename: Iceman,
// Conquests of Camelot), measured with this same script. No dependencies beyond Node 18.

import { readFileSync, writeFileSync } from 'node:fs';
import { inflateSync, deflateSync } from 'node:zlib';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

export const EGA = [
  [0x00, 0x00, 0x00], [0x00, 0x00, 0xaa], [0x00, 0xaa, 0x00], [0x00, 0xaa, 0xaa],
  [0xaa, 0x00, 0x00], [0xaa, 0x00, 0xaa], [0xaa, 0x55, 0x00], [0xaa, 0xaa, 0xaa],
  [0x55, 0x55, 0x55], [0x55, 0x55, 0xff], [0x55, 0xff, 0x55], [0x55, 0xff, 0xff],
  [0xff, 0x55, 0x55], [0xff, 0x55, 0xff], [0xff, 0xff, 0x55], [0xff, 0xff, 0xff],
];
export const NAMES = ['black', 'blue', 'green', 'cyan', 'red', 'magenta', 'brown', 'light grey',
  'dark grey', 'light blue', 'light green', 'light cyan', 'light red', 'light magenta', 'yellow', 'white'];
const NEUTRAL = new Set([0, 7, 8, 15]);

// ---- PNG decoding (8-bit greyscale, RGB, RGBA, palette; no interlace) ------------------------------
export function decodePNG(bytes) {
  const sig = [137, 80, 78, 71, 13, 10, 26, 10];
  for (let i = 0; i < 8; i++) if (bytes[i] !== sig[i]) throw new Error('Not a PNG file');
  let pos = 8, width = 0, height = 0, depth = 0, type = 0, interlace = 0, palette = null;
  const idat = [];
  while (pos < bytes.length) {
    const len = (bytes[pos] << 24 | bytes[pos + 1] << 16 | bytes[pos + 2] << 8 | bytes[pos + 3]) >>> 0;
    const kind = String.fromCharCode(...bytes.subarray(pos + 4, pos + 8));
    const data = bytes.subarray(pos + 8, pos + 8 + len);
    if (kind === 'IHDR') {
      width = (data[0] << 24 | data[1] << 16 | data[2] << 8 | data[3]) >>> 0;
      height = (data[4] << 24 | data[5] << 16 | data[6] << 8 | data[7]) >>> 0;
      depth = data[8]; type = data[9]; interlace = data[12];
    } else if (kind === 'PLTE') palette = data;
    else if (kind === 'IDAT') idat.push(data);
    else if (kind === 'IEND') break;
    pos += 12 + len;
  }
  if (interlace) throw new Error('Interlaced PNGs are not supported');
  const channels = { 0: 1, 2: 3, 3: 1, 4: 2, 6: 4 }[type];
  if (!channels) throw new Error(`Unsupported PNG colour type ${type}`);
  if (depth !== 8 && !(type === 3 && [1, 2, 4].includes(depth))) throw new Error(`Unsupported PNG bit depth ${depth}`);
  const raw = inflateSync(Buffer.concat(idat.map((d) => Buffer.from(d))));
  const bitsPerPixel = depth * channels, stride = Math.ceil(width * bitsPerPixel / 8), bpp = Math.max(1, bitsPerPixel >> 3);
  const out = new Uint8Array(stride * height);
  for (let y = 0; y < height; y++) {
    const f = raw[y * (stride + 1)], src = y * (stride + 1) + 1, dst = y * stride;
    for (let x = 0; x < stride; x++) {
      const a = x >= bpp ? out[dst + x - bpp] : 0, b = y ? out[dst - stride + x] : 0, c = x >= bpp && y ? out[dst - stride + x - bpp] : 0;
      let v = raw[src + x];
      if (f === 1) v += a; else if (f === 2) v += b; else if (f === 3) v += (a + b) >> 1;
      else if (f === 4) { const p = a + b - c, pa = Math.abs(p - a), pb = Math.abs(p - b), pc = Math.abs(p - c); v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c; }
      out[dst + x] = v & 255;
    }
  }
  const rgb = new Uint8Array(width * height * 3);
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
    const o = (y * width + x) * 3;
    if (type === 3) {
      const bit = x * depth, byte = out[y * stride + (bit >> 3)], idx = depth === 8 ? byte : (byte >> (8 - depth - (bit & 7))) & ((1 << depth) - 1);
      rgb[o] = palette[idx * 3]; rgb[o + 1] = palette[idx * 3 + 1]; rgb[o + 2] = palette[idx * 3 + 2];
    } else if (type === 0 || type === 4) { const v = out[y * stride + x * channels]; rgb[o] = rgb[o + 1] = rgb[o + 2] = v; }
    else { const i = y * stride + x * channels; rgb[o] = out[i]; rgb[o + 1] = out[i + 1]; rgb[o + 2] = out[i + 2]; }
  }
  return { width, height, rgb };
}

function crc32(buf) {
  let c, crc = 0xffffffff;
  for (let n = 0; n < buf.length; n++) { c = (crc ^ buf[n]) & 0xff; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; crc = (crc >>> 8) ^ c; }
  return (crc ^ 0xffffffff) >>> 0;
}
export function encodePNG(width, height, rgb) {
  const raw = Buffer.alloc((width * 3 + 1) * height);
  for (let y = 0; y < height; y++) { raw[y * (width * 3 + 1)] = 0; Buffer.from(rgb.buffer, rgb.byteOffset + y * width * 3, width * 3).copy(raw, y * (width * 3 + 1) + 1); }
  const chunk = (kind, data) => { const b = Buffer.alloc(12 + data.length); b.writeUInt32BE(data.length, 0); b.write(kind, 4, 'latin1'); data.copy(b, 8); b.writeUInt32BE(crc32(b.subarray(4, 8 + data.length)), 8 + data.length); return b; };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(width, 0); ihdr.writeUInt32BE(height, 4); ihdr[8] = 8; ihdr[9] = 2;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}

// ---- Art grid -----------------------------------------------------------------------------------
function blockSize(img, horizontal) {
  // Runs of equal pixels inside an enlarged art grid are multiples of the art pixel's size.
  const { width, height, rgb } = img, counts = new Map();
  const lines = horizontal ? height : width, len = horizontal ? width : height;
  const step = Math.max(1, Math.floor(lines / 300));
  for (let l = 0; l < lines; l += step) {
    let run = 0, prev = -1, first = true;
    for (let i = 0; i < len; i++) {
      const o = horizontal ? (l * width + i) * 3 : (i * width + l) * 3, v = rgb[o] << 16 | rgb[o + 1] << 8 | rgb[o + 2];
      if (v === prev) run++; else { if (prev >= 0 && !first) counts.set(run, (counts.get(run) ?? 0) + 1); if (prev >= 0) first = false; run = 1; prev = v; }
    }
  }
  let best = 1;
  const total = [...counts.values()].reduce((a, b) => a + b, 0);
  for (let s = 2; s <= 16; s++) {
    let ok = 0;
    for (const [r, n] of counts) if (r % s === 0) ok += n;
    if (total && ok / total > 0.9) best = s;
  }
  return best;
}
function phase(img, horizontal, size) {
  if (size === 1) return 0;
  const { width, height, rgb } = img, votes = new Array(size).fill(0);
  const lines = horizontal ? height : width, len = horizontal ? width : height;
  for (let l = 0; l < lines; l += Math.max(1, Math.floor(lines / 200))) {
    for (let i = 1; i < len; i++) {
      const a = horizontal ? (l * width + i - 1) * 3 : ((i - 1) * width + l) * 3, b = horizontal ? (l * width + i) * 3 : (i * width + l) * 3;
      if (rgb[a] !== rgb[b] || rgb[a + 1] !== rgb[b + 1] || rgb[a + 2] !== rgb[b + 2]) votes[i % size]++;
    }
  }
  return votes.indexOf(Math.max(...votes));
}
export function toArtGrid(img, grid) {
  let bw, bh, px, py;
  if (grid) {
    bw = img.width / grid[0]; bh = img.height / grid[1]; px = 0; py = 0;
  } else {
    bw = blockSize(img, true); bh = blockSize(img, false);
    px = phase(img, true, bw); py = phase(img, false, bh);
  }
  const W = grid ? grid[0] : Math.round((img.width - px) / bw), H = grid ? grid[1] : Math.round((img.height - py) / bh);
  const idx = new Uint8Array(W * H);
  let off = 0;
  const cache = new Map();
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const sx = Math.min(img.width - 1, Math.floor(px + (x + 0.5) * bw)), sy = Math.min(img.height - 1, Math.floor(py + (y + 0.5) * bh));
    const o = (sy * img.width + sx) * 3, key = img.rgb[o] << 16 | img.rgb[o + 1] << 8 | img.rgb[o + 2];
    let c = cache.get(key);
    if (c === undefined) {
      let best = 0, bd = Infinity;
      for (let i = 0; i < 16; i++) { const d = (EGA[i][0] - img.rgb[o]) ** 2 + (EGA[i][1] - img.rgb[o + 1]) ** 2 + (EGA[i][2] - img.rgb[o + 2]) ** 2; if (d < bd) { bd = d; best = i; } }
      c = best | (bd > 300 ? 16 : 0);
      cache.set(key, c);
    }
    if (c & 16) off++;
    idx[y * W + x] = c & 15;
  }
  return { W, H, idx, offPalette: off / (W * H), block: [bw, bh], phase: [px, py] };
}

// ---- Measurements -------------------------------------------------------------------------------
const quant = (arr, p) => { const s = [...arr].filter(Number.isFinite).sort((a, b) => a - b); return s.length ? s[Math.min(s.length - 1, Math.floor(p * s.length))] : NaN; };

export function measure({ W, H, idx }) {
  const at = (x, y) => idx[y * W + x], n = W * H;
  // Dither: a pixel belongs to a 50% checkerboard if any 2x2 block it is in reads a b / b a with a != b.
  const pair = new Int16Array(n).fill(-1);
  for (let y = 0; y < H - 1; y++) for (let x = 0; x < W - 1; x++) {
    const a = at(x, y), b = at(x + 1, y);
    if (a !== b && at(x + 1, y + 1) === a && at(x, y + 1) === b) {
      const id = 16 + Math.min(a, b) * 16 + Math.max(a, b);
      for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [1, 1]]) pair[(y + dy) * W + x + dx] = id;
    }
  }
  const unit = new Int16Array(n);
  let dithered = 0;
  for (let i = 0; i < n; i++) { unit[i] = pair[i] >= 0 ? pair[i] : idx[i]; if (pair[i] >= 0) dithered++; }
  // Colour shares.
  const hist = new Array(16).fill(0);
  for (let i = 0; i < n; i++) hist[idx[i]]++;
  const share = hist.map((v) => v / n);
  const colours = share.filter((s) => s >= 0.002).length;
  const neutral = [...NEUTRAL].reduce((a, c) => a + share[c], 0);
  // Units: solid colours and checkerboard pairs, by area.
  const units = new Map();
  for (let i = 0; i < n; i++) units.set(unit[i], (units.get(unit[i]) ?? 0) + 1);
  const unitList = [...units].sort((a, b) => b[1] - a[1]);
  const unitsUsed = unitList.filter(([, c]) => c / n >= 0.002).length;
  const ditherPairs = unitList.filter(([u, c]) => u >= 16 && c / n >= 0.002).length;
  const unitName = (u) => (u < 16 ? NAMES[u] : `${NAMES[(u - 16) >> 4]}/${NAMES[(u - 16) & 15]}`);
  // Detail: changes between units, by row band and column.
  const edgeRow = new Array(H).fill(0), edgeCol = new Array(W).fill(0);
  for (let y = 0; y < H - 1; y++) for (let x = 0; x < W - 1; x++) {
    const u = unit[y * W + x];
    if (u !== unit[y * W + x + 1] || u !== unit[(y + 1) * W + x]) { edgeRow[y]++; edgeCol[x]++; }
  }
  const meanRow = edgeRow.slice(0, H - 1).reduce((a, b) => a + b, 0) / (H - 1) || 1;
  const band = (from, to) => { let s = 0, k = 0; for (let y = Math.floor(from * H); y < Math.floor(to * H) && y < H - 1; y++) { s += edgeRow[y]; k++; } return k ? s / k / meanRow : 0; };
  const detailTop = band(0, 0.16), detailMiddle = band(0.26, 0.58), detailBottom = band(0.84, 1);
  let sx = 0, st = 0, sy = 0;
  edgeCol.forEach((v, i) => { sx += v * i; st += v; });
  edgeRow.forEach((v, i) => { sy += v * i; });
  const detailX = st ? sx / st / W : NaN, detailY = st ? sy / st / H : NaN;
  const detailDensity = st / n;
  // Thin lines: a solid pixel whose two opposite neighbours match each other and not it.
  let thin = 0, thinDark = 0;
  const darker = (c, around) => c === 0 || (c < 8 && around === c + 8) || (c === 8 && (around === 7 || around === 15)) || (c === 7 && around === 15);
  for (let y = 1; y < H - 1; y++) for (let x = 1; x < W - 1; x++) {
    const i = y * W + x; if (pair[i] >= 0) continue;
    const c = idx[i];
    const l = unit[i - 1], r = unit[i + 1], u = unit[i - W], d = unit[i + W];
    let around = -1;
    if (l === r && l !== c && l < 16) around = l; else if (u === d && u !== c && u < 16) around = u;
    if (around >= 0) { thin++; if (darker(c, around)) thinDark++; }
  }
  // Light: where a colour meets its own bright sibling, which side is the bright one on?
  let brightLeft = 0, brightRight = 0, brightUp = 0, brightDown = 0;
  for (let y = 0; y < H - 1; y++) for (let x = 0; x < W - 1; x++) {
    const i = y * W + x;
    if (pair[i] >= 0) continue;                        // checkerboards mix both ways; only solid regions say where the light is
    const c = at(x, y), r = at(x + 1, y), d = at(x, y + 1);
    if (pair[i + 1] < 0) { if (c < 8 && c > 0 && r === c + 8) brightRight++; else if (r < 8 && r > 0 && c === r + 8) brightLeft++; }
    if (pair[i + W] < 0) { if (c < 8 && c > 0 && d === c + 8) brightDown++; else if (d < 8 && d > 0 && c === d + 8) brightUp++; }
  }
  // Verticals: long edge chains that run within 14 degrees of vertical, and how many of them do not lean at all.
  const isEdge = (x, y) => x >= 0 && x < W - 1 && unit[y * W + x] !== unit[y * W + x + 1];
  const used = new Uint8Array(W * H);
  let chains = 0, straight = 0;
  for (let y0 = 0; y0 < H; y0++) for (let x0 = 0; x0 < W - 1; x0++) {
    if (!isEdge(x0, y0) || used[y0 * W + x0]) continue;
    let x = x0, y = y0, len = 0;
    const xs = [];
    while (y < H && isEdge(x, y)) {
      used[y * W + x] = 1; xs.push(x); len++; y++;
      if (y >= H) break;
      if (isEdge(x, y)) continue;
      if (isEdge(x - 1, y) && !used[y * W + x - 1]) x--; else if (isEdge(x + 1, y) && !used[y * W + x + 1]) x++; else break;
    }
    if (len >= 24) {
      const shift = Math.abs(xs[xs.length - 1] - xs[0]);
      if (shift / len <= 0.25) { chains++; if (shift === 0) straight++; }
    }
  }
  // Sky: rows from the top whose most common unit is a sky colour (blues, cyans, white, or black at night).
  // Day skies are blues, cyans and white; sunsets add reds, magentas and yellows (and their pairs with each other).
  const skyColours = [1, 9, 3, 11, 15, 4, 12, 5, 13, 14];
  const skyUnits = new Set(skyColours);
  for (const a of skyColours) for (const b of skyColours) if (a < b) skyUnits.add(16 + a * 16 + b);
  const rowMode = (y) => { const m = new Map(); for (let x = 0; x < W; x++) { const u = unit[y * W + x]; m.set(u, (m.get(u) ?? 0) + 1); } return [...m].sort((a, b) => b[1] - a[1])[0][0]; };
  let skyRows = 0;
  while (skyRows < H && skyUnits.has(rowMode(skyRows))) skyRows++;
  if (skyRows === 0) skyRows = NaN;                    // no sky at the top: an interior, a canopy or a night void
  return {
    size: [W, H], colours, unitsUsed, ditherPairs,
    black: share[0], neutral, dithered: dithered / n,
    detailDensity, detailTop, detailMiddle, detailBottom, detailX, detailY,
    thinLines: thin / n, thinDarkShare: thin ? thinDark / thin : NaN,
    lightFromLeft: brightLeft + brightRight ? brightLeft / (brightLeft + brightRight) : NaN,
    lightFromAbove: brightUp + brightDown ? brightUp / (brightUp + brightDown) : NaN,
    verticalChains: chains, verticalsStraight: chains ? straight / chains : NaN,
    skyRows: skyRows / H,
    shares: Object.fromEntries(share.map((s, i) => [NAMES[i], +s.toFixed(4)]).filter(([, s]) => s > 0)),
    topUnits: unitList.slice(0, 8).map(([u, c]) => [unitName(u), +(c / n).toFixed(3)]),
  };
}

// ---- Reference --------------------------------------------------------------------------------
const METRICS = {
  colours: { label: 'EGA colours used (each >= 0.2% of the picture)', fmt: (v) => v.toFixed(0) },
  black: { label: 'Black share', fmt: (v) => `${(100 * v).toFixed(0)}%` },
  neutral: { label: 'Neutral share (black, greys, white)', fmt: (v) => `${(100 * v).toFixed(0)}%` },
  dithered: { label: 'Dithered share (50% checkerboards)', fmt: (v) => `${(100 * v).toFixed(0)}%` },
  ditherPairs: { label: 'Distinct dither pairs (each >= 0.2%)', fmt: (v) => v.toFixed(0) },
  detailDensity: { label: 'Detail (colour-region edges per pixel)', fmt: (v) => v.toFixed(3) },
  detailTop: { label: 'Detail in the top 16% vs average', fmt: (v) => v.toFixed(2) },
  detailMiddle: { label: 'Detail in rows 26-58% vs average', fmt: (v) => v.toFixed(2) },
  detailBottom: { label: 'Detail in the bottom 16% vs average', fmt: (v) => v.toFixed(2) },
  detailX: { label: 'Horizontal centre of detail (0 left, 1 right)', fmt: (v) => v.toFixed(2) },
  thinLines: { label: 'One-pixel line pixels', fmt: (v) => `${(100 * v).toFixed(1)}%` },
  verticalsStraight: { label: 'Long near-vertical edges that are exactly vertical', fmt: (v) => `${(100 * v).toFixed(0)}%` },
  skyRows: { label: 'Rows of sky at the top', fmt: (v) => `${(100 * v).toFixed(0)}%` },
};

function loadReference() {
  const here = dirname(fileURLToPath(import.meta.url));
  try { return JSON.parse(readFileSync(join(here, 'sierra_reference.json'), 'utf8')); } catch { return null; }
}

export function compare(m, ref, style = 'any') {
  const r = ref?.[style] ?? ref?.any;
  const rows = [];
  for (const [key, def] of Object.entries(METRICS)) {
    const v = m[key];
    if (!Number.isFinite(v)) continue;
    const q = r?.[key];
    let verdict = '';
    if (q) verdict = v < q.p10 ? 'low' : v > q.p90 ? 'high' : 'ok';
    rows.push({ key, label: def.label, value: v, shown: def.fmt(v), range: q ? `${def.fmt(q.p10)} .. ${def.fmt(q.p90)} (median ${def.fmt(q.p50)})` : '', verdict });
  }
  return rows;
}

// ---- Command line ------------------------------------------------------------------------------
if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const args = process.argv.slice(2);
  const opt = (name) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : undefined; };
  const files = args.filter((a, i) => !a.startsWith('--') && !(i > 0 && ['--grid', '--style', '--true-size', '--measure'].includes(args[i - 1])));
  if (!files.length) { console.error('usage: node sierra_check.mjs picture.png [--grid 320x190] [--style any|flat|painterly] [--json] [--true-size out.png] [--measure COLOUR]'); process.exit(2); }
  const grid = opt('--grid')?.split('x').map(Number);
  const style = opt('--style') ?? 'any';
  const ref = loadReference();
  const results = [];
  for (const f of files) {
    const g = toArtGrid(decodePNG(readFileSync(f)), grid);
    const m = measure(g);
    if (opt('--true-size')) {
      const rgb = new Uint8Array(g.W * g.H * 3);
      for (let i = 0; i < g.W * g.H; i++) rgb.set(EGA[g.idx[i]], i * 3);
      writeFileSync(opt('--true-size'), encodePNG(g.W, g.H, rgb));
    }
    if (opt('--measure')) {
      // Where one colour is in the picture: for sizing a stand-in figure painted in it.
      const want = NAMES.findIndex((n) => n.replace(' ', '').toLowerCase() === opt('--measure').replace(/[ _-]/g, '').toLowerCase());
      if (want < 0) { console.error(`--measure expects a colour name: ${NAMES.join(', ')}`); process.exit(2); }
      // The largest connected region of that colour, so other things painted in it do not get in the way.
      const seen = new Uint8Array(g.W * g.H); let best = null, regions = 0;
      for (let s0 = 0; s0 < g.W * g.H; s0++) {
        if (g.idx[s0] !== want || seen[s0]) continue;
        regions++;
        let x0 = Infinity, x1 = -1, y0 = Infinity, y1 = -1, n = 0; const stack = [s0]; seen[s0] = 1;
        while (stack.length) {
          const p = stack.pop(), x = p % g.W, y = Math.floor(p / g.W); n++;
          x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
          for (const q of [x > 0 ? p - 1 : -1, x < g.W - 1 ? p + 1 : -1, y > 0 ? p - g.W : -1, y < g.H - 1 ? p + g.W : -1]) if (q >= 0 && !seen[q] && g.idx[q] === want) { seen[q] = 1; stack.push(q); }
        }
        if (!best || n > best.pixels) best = { pixels: n, columns: [x0, x1], rows: [y0, y1], height: y1 - y0 + 1, width: x1 - x0 + 1 };
      }
      m.measured = best ? { colour: NAMES[want], regions, ...best } : null;
    }
    results.push({ file: f, grid: [g.W, g.H], block: g.block, offPalette: g.offPalette, metrics: m, compare: compare(m, ref, style) });
  }
  if (args.includes('--json')) { console.log(JSON.stringify(results.length === 1 ? results[0] : results, null, 1)); process.exit(0); }
  for (const r of results) {
    console.log(`${r.file}: art grid ${r.grid[0]}x${r.grid[1]} (art pixel ${r.block[0]}x${r.block[1]} screen pixels)${r.offPalette > 0.001 ? `, ${(100 * r.offPalette).toFixed(1)}% of pixels are not EGA colours` : ''}`);
    if (r.grid[0] !== 320 || ![190, 200].includes(r.grid[1])) console.log('  note: Sierra SCI0 pictures are 320x190 art pixels (a 320x200 screen less a 10-line menu bar)');
    const w = Math.max(...r.compare.map((c) => c.label.length));
    for (const c of r.compare) console.log(`  ${c.verdict === 'ok' ? '  ' : c.verdict === '' ? '  ' : '! '}${c.label.padEnd(w)}  ${c.shown.padStart(6)}   ${c.range}${c.verdict && c.verdict !== 'ok' ? `  <- ${c.verdict}` : ''}`);
    if (r.metrics.measured !== undefined) console.log(r.metrics.measured ? `  ${r.metrics.measured.colour}, largest region: rows ${r.metrics.measured.rows.join('-')} (${r.metrics.measured.height} tall, its lowest pixel row ${r.metrics.measured.rows[1]}), columns ${r.metrics.measured.columns.join('-')}${r.metrics.measured.regions > 1 ? `; ${r.metrics.measured.regions - 1} other region(s) of that colour: give the figure a colour the picture does not use` : ''}` : '  that colour is not in the picture');
    console.log(`  Most used: ${r.metrics.topUnits.map(([u, s]) => `${u} ${(100 * s).toFixed(0)}%`).join(', ')}`);
    if (Number.isFinite(r.metrics.lightFromLeft)) console.log(`  Bright sibling on the left of its dark sibling: ${(100 * r.metrics.lightFromLeft).toFixed(0)}%, above it: ${(100 * r.metrics.lightFromAbove).toFixed(0)}%`);
  }
}
