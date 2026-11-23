#!/usr/bin/env python3
"""Generates a small pixel-art-friendly Gaussian splat model (a toadstool on a
grass disc) and writes it as .ply, .splat and .spz so every loader has a file.

Pixel-art-friendly here means: a compact object with bold shapes, a small flat
palette, banded (cel) shading baked into the colours, and opaque surface-aligned
disc splats rather than a fuzzy photographic scan.

    python3 tools/make_sample.py [output_dir]      (default: Samples)

The model is authored +y up. PLY and .splat use the 3DGS convention (+y down,
+z forward), so those are written rotated 180 degrees about x; SPZ is +y up.
"""
import gzip
import math
import os
import random
import struct
import sys

SH_C0 = 0.28209479177387814
LIGHT = (-0.55, 0.70, 0.45)
random.seed(7)


def rgb(h):
    return ((h >> 16) / 255, (h >> 8 & 255) / 255, (h & 255) / 255)


# Each ramp runs dark -> light; shading picks one band, never blends.
CAP = [rgb(0x7A1F2B), rgb(0xB8323A), rgb(0xE0503F), rgb(0xF58A5C)]
SPOT = [rgb(0xB9A9A0), rgb(0xE6DACB), rgb(0xFBF5E6), rgb(0xFFFFFF)]
GILL = [rgb(0x6B4A3E), rgb(0x9C7558), rgb(0xC9A27A), rgb(0xE3C79E)]
STEM = [rgb(0x8E7B6B), rgb(0xC9B79C), rgb(0xEFE3C8), rgb(0xFFF8E4)]
GRASS = [rgb(0x1F4D3A), rgb(0x2F7A45), rgb(0x58A84A), rgb(0x9CD25A)]
SOIL = [rgb(0x2B1D1A), rgb(0x47302A), rgb(0x654536), rgb(0x8A6246)]
STONE = [rgb(0x3B4252), rgb(0x5E6A7D), rgb(0x8C9AAB), rgb(0xBFCAD4)]

splats = []  # (position, normal, radius, colour)


def normalize(v):
    n = math.sqrt(sum(c * c for c in v)) or 1.0
    return tuple(c / n for c in v)


def shade(ramp, normal):
    lit = sum(a * b for a, b in zip(normal, normalize(LIGHT)))
    band = min(len(ramp) - 1, max(0, int((lit * 0.5 + 0.5) * len(ramp))))
    return ramp[band]


def add(position, normal, radius, ramp):
    normal = normalize(normal)
    splats.append((position, normal, radius, shade(ramp, normal)))


def fibonacci(n):
    """n roughly uniform points on the unit sphere."""
    golden = math.pi * (3 - math.sqrt(5))
    for i in range(n):
        y = 1 - 2 * (i + 0.5) / n
        r = math.sqrt(1 - y * y)
        yield (r * math.cos(golden * i), y, r * math.sin(golden * i))


def ellipsoid(center, radii, n, ramp, keep=lambda p: True, pick=None):
    spacing = math.sqrt(4 * math.pi * (sum(radii) / 3) ** 2 / n)
    for d in fibonacci(n):
        if not keep(d):
            continue
        p = tuple(c + r * k for c, r, k in zip(center, radii, d))
        normal = tuple(k / r for r, k in zip(radii, d))
        add(p, normal, spacing * 0.75, pick(d) if pick else ramp)


def disc(center, radius, n, ramp, normal=(0, 1, 0), jitter=0.0):
    spacing = math.sqrt(math.pi * radius * radius / n)
    golden = math.pi * (3 - math.sqrt(5))
    for i in range(n):
        r = radius * math.sqrt((i + 0.5) / n)
        p = (center[0] + r * math.cos(golden * i), center[1], center[2] + r * math.sin(golden * i))
        wobble = (normal[0] + random.uniform(-jitter, jitter), normal[1],
                  normal[2] + random.uniform(-jitter, jitter))
        add(p, wobble, spacing * 0.75, ramp)


def tube(base_y, top_y, radius_at, rings, ramp):
    height = top_y - base_y
    for j in range(rings):
        t = (j + 0.5) / rings
        r = radius_at(t)
        around = max(8, int(2 * math.pi * r / (height / rings)))
        for i in range(around):
            a = 2 * math.pi * (i + 0.5 * (j % 2)) / around
            p = (r * math.cos(a), base_y + t * height, r * math.sin(a))
            add(p, (math.cos(a), 0, math.sin(a)), height / rings * 0.75, ramp)


# --- Island: grass top, soil underside ---
disc((0, 0, 0), 1.25, 5000, GRASS, jitter=0.5)
ellipsoid((0, 0, 0), (1.25, 0.55, 1.25), 7000, SOIL, keep=lambda d: d[1] < -0.02)

# --- Toadstool ---
tube(0.0, 0.95, lambda t: 0.26 - 0.10 * t + 0.05 * (1 - t) ** 4, 44, STEM)
disc((0, 0.93, 0), 0.80, 3000, GILL, normal=(0, -1, 0))

spots = [normalize((random.uniform(-1, 1), random.uniform(0.15, 1), random.uniform(-1, 1))) for _ in range(11)]


def cap_ramp(d):
    return SPOT if any(sum(a * b for a, b in zip(d, s)) > 0.972 for s in spots) else CAP


ellipsoid((0, 0.93, 0), (0.85, 0.62, 0.85), 22000, CAP, keep=lambda d: d[1] > 0, pick=cap_ramp)

# --- Pebbles and a baby toadstool ---
for x, z, r in [(0.75, 0.45, 0.14), (-0.62, 0.66, 0.10), (-0.85, -0.30, 0.17), (0.35, -0.85, 0.09)]:
    ellipsoid((x, r * 0.5, z), (r, r * 0.7, r), 500, STONE, keep=lambda d: d[1] > -0.6)

BABY = (0.62, -0.35)
start = len(splats)
tube(0.0, 0.30, lambda t: 0.07 - 0.02 * t, 14, STEM)
ellipsoid((0, 0.29, 0), (0.24, 0.19, 0.24), 2500, CAP, keep=lambda d: d[1] > 0)
disc((0, 0.29, 0), 0.22, 300, GILL, normal=(0, -1, 0))
for i in range(start, len(splats)):
    (x, y, z), n, r, c = splats[i]
    splats[i] = ((x + BABY[0], y, z + BABY[1]), n, r, c)

# --- Grass tufts: thin upright blades ---
for _ in range(260):
    a, r = random.uniform(0, 2 * math.pi), 1.15 * math.sqrt(random.uniform(0.06, 1))
    x, z = r * math.cos(a), r * math.sin(a)
    lean = (random.uniform(-0.3, 0.3), random.uniform(-0.3, 0.3))
    height = random.uniform(0.08, 0.2)
    for k in range(4):
        t = (k + 0.5) / 4
        facing = (math.cos(a * 7), 0.35, math.sin(a * 7))
        add((x + lean[0] * height * t, height * t, z + lean[1] * height * t), facing,
            0.03 * (1 - 0.6 * t), GRASS[1:] + [GRASS[3]])


# --- Encode ---
def quat_from_normal(n):
    """Rotation (w, x, y, z) taking local +z onto n."""
    w = 1 + n[2]
    if w < 1e-6:
        return (0.0, 0.0, 1.0, 0.0)
    return normalize((w, -n[1], n[0], 0.0))


def flip(v):
    """180 degrees about x: +y up <-> +y down."""
    return (v[0], -v[1], -v[2])


THICKNESS = 0.2   # disc splats: flat along the normal
OPACITY = 0.97
records = []      # y-up: position, linear scale, quaternion wxyz, rgb
for p, n, r, c in splats:
    records.append((p, (r, r, r * THICKNESS), quat_from_normal(n), c))


def write_ply(path):
    names = ["x", "y", "z", "nx", "ny", "nz", "f_dc_0", "f_dc_1", "f_dc_2", "opacity",
             "scale_0", "scale_1", "scale_2", "rot_0", "rot_1", "rot_2", "rot_3"]
    header = "ply\nformat binary_little_endian 1.0\nelement vertex %d\n" % len(records)
    header += "".join("property float %s\n" % n for n in names) + "end_header\n"
    logit = math.log(OPACITY / (1 - OPACITY))
    with open(path, "wb") as f:
        f.write(header.encode("ascii"))
        for p, s, q, c in records:
            w, x, y, z = q
            f.write(struct.pack("<17f", *flip(p), 0, 0, 0, *[(v - 0.5) / SH_C0 for v in c], logit,
                                *[math.log(v) for v in s], w, x, -y, -z))


def write_splat(path):
    with open(path, "wb") as f:
        for p, s, q, c in records:
            w, x, y, z = q
            f.write(struct.pack("<6f", *flip(p), *s))
            f.write(bytes([round(v * 255) for v in c] + [round(OPACITY * 255)]))
            f.write(bytes(max(0, min(255, round(v * 128 + 128))) for v in (w, x, -y, -z)))


def write_spz(path):
    """SPZ version 2: gzip of header + column-wise quantised attributes."""
    fractional_bits = 12
    out = bytearray(struct.pack("<IIIBBBB", 0x5053474E, 2, len(records), 0, fractional_bits, 0, 0))
    for p, _, _, _ in records:
        for v in p:
            out += struct.pack("<i", round(v * (1 << fractional_bits)))[:3]
    out += bytes([round(OPACITY * 255)] * len(records))
    for _, _, _, c in records:
        out += bytes(max(0, min(255, round(((v - 0.5) / SH_C0 * 0.15 + 0.5) * 255))) for v in c)
    for _, s, _, _ in records:
        out += bytes(max(0, min(255, round((math.log(v) + 10) * 16))) for v in s)
    for _, _, q, _ in records:
        w, x, y, z = q if q[0] >= 0 else tuple(-v for v in q)
        out += bytes(max(0, min(255, round(v * 127.5 + 127.5))) for v in (x, y, z))
    with gzip.open(path, "wb") as f:
        f.write(bytes(out))


out_dir = sys.argv[1] if len(sys.argv) > 1 else "Samples"
os.makedirs(out_dir, exist_ok=True)
write_ply(os.path.join(out_dir, "toadstool.ply"))
write_splat(os.path.join(out_dir, "toadstool.splat"))
write_spz(os.path.join(out_dir, "toadstool.spz"))
print("Wrote %d splats to %s/toadstool.{ply,splat,spz}" % (len(records), out_dir))
