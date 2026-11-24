#!/usr/bin/env python3
"""Generates a large synthetic scene for stress-testing the viewer: a spiral
galaxy of small round splats, written as a .splat file (32 bytes per splat).

    python3 tools/make_stress.py [count] [output]

Defaults: 3,000,000 splats to Samples/stress/galaxy.splat (about 96 MB; the
Samples/stress directory is ignored by git).
"""
import math
import os
import random
import struct
import sys

count = int(sys.argv[1]) if len(sys.argv) > 1 else 3_000_000
output = sys.argv[2] if len(sys.argv) > 2 else "Samples/stress/galaxy.splat"
random.seed(11)

ARMS = 2
CORE = (255, 236, 190)      # warm centre
RIM = (90, 140, 255)        # blue rim
DUST = (230, 90, 140)       # pink flecks along the arms
ROTATION = bytes([255, 128, 128, 128])   # identity quaternion (w, x, y, z)


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


os.makedirs(os.path.dirname(output) or ".", exist_ok=True)
record = struct.Struct("<6f4B")
with open(output, "wb") as file:
    chunk = bytearray()
    for i in range(count):
        if random.random() < 0.15:
            # Central bulge: a slightly flattened ball.
            r = abs(random.gauss(0, 0.18))
            theta = random.uniform(0, math.tau)
            height = random.gauss(0, 0.10)
            color = CORE
        else:
            # Disc: stars bunch up along logarithmic spiral arms.
            r = 0.1 + random.random() ** 0.7 * 1.6
            arm = random.randrange(ARMS) * math.tau / ARMS
            theta = arm + 3.5 * math.log(r + 0.2) + random.gauss(0, 0.12)
            height = random.gauss(0, 0.025 + 0.02 / (r + 0.3))
            color = mix(CORE, RIM, min(r / 1.5, 1))
            if random.random() < 0.08:
                color = DUST
        shade = random.uniform(0.6, 1.0)
        size = random.uniform(0.0015, 0.004)
        # .splat is +y down, so the disc's up axis is written negated.
        chunk += record.pack(r * math.cos(theta), -height, r * math.sin(theta),
                             size, size, size,
                             int(color[0] * shade), int(color[1] * shade), int(color[2] * shade),
                             random.randrange(120, 256))
        chunk += ROTATION
        if len(chunk) >= 1 << 22:
            file.write(chunk)
            chunk.clear()
    file.write(chunk)
print(f"Wrote {output}: {count:,} splats, {os.path.getsize(output) / 1e6:.0f} MB")
