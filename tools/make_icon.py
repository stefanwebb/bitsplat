#!/usr/bin/env python3
"""Writes the bitsplat icon and logo from the pixel masters below.

The icon is a tilted splat in the four colours of the CGA's 320 x 200 mode
(black, cyan, magenta and white), shaded by a checkerboard between tones, on
a 16 x 16 grid. Every size is that one grid enlarged by a whole number, so
edit the master here and run this again; do not touch the outputs.

    python3 tools/make_icon.py

Outputs, all under docs/:
    favicon.svg         the icon, for browser tabs
    logo/icon.svg       the icon alone
    logo/light.svg      icon and wordmark, for light backgrounds
    logo/dark.svg       icon and wordmark, for dark backgrounds
    logo/icon-N.png     the icon at 32, 64, 256 and 512 pixels
"""
import struct
import zlib
from pathlib import Path

# K black, C cyan, M magenta, W white, . nothing.
ICON = """
................
................
........KKKK....
.....KKKWWCWKK..
....KWWWWCWCWCK.
...KWWWWCWCCCCK.
..KWWWWCWCCCCMK.
..KWWWCWCCCCMMK.
.KWWWCWCCCCMMK..
.KWWCWCCCCMMMK..
.KWCWCCCCMMMK...
.KCWCCCCMMMK....
..KKCCCMKKK.....
....KKKK........
................
................
""".split()

COLORS = {"K": "#000000", "C": "#55FFFF", "M": "#FF55FF", "W": "#FFFFFF"}

# The wordmark's letters, nine rows each: two above the x-height for
# ascenders, five of x-height, two below for descenders.
GLYPHS = {
    "b": ["#...", "#...", "###.", "#..#", "#..#", "#..#", "###.", "....", "...."],
    "i": ["#", ".", "#", "#", "#", "#", "#", ".", "."],
    "t": [".#.", ".#.", "###", ".#.", ".#.", ".#.", ".##", "...", "..."],
    "s": ["....", "....", ".###", "#...", ".##.", "...#", "###.", "....", "...."],
    "p": ["....", "....", "###.", "#..#", "#..#", "#..#", "###.", "#...", "#..."],
    "l": ["#", "#", "#", "#", "#", "#", "#", ".", "."],
    "a": ["....", "....", ".##.", "...#", ".###", "#..#", ".###", "....", "...."],
}
WORD = "bitsplat"

# The logo is 14 rows high so that a 28-pixel navigation bar shows it at
# exactly twice its size: the icon without its top and bottom rows, a gap,
# and the wordmark with its x-height level with the icon's middle.
LOGO_ROWS = 14
ICON_TOP = 1          # the icon's row that becomes the logo's row 0
WORD_LEFT = 16 + 2
WORD_TOP = 3


def runs(cells):
    """Horizontal runs of equal colour, as (x, y, length, colour)."""
    for (y, row) in cells:
        x = 0
        while x < len(row):
            color = row[x]
            start = x
            while x < len(row) and row[x] == color:
                x += 1
            if color:
                yield start, y, x - start, color


def svg(width, height, rects, title):
    body = "".join(f'<rect x="{x}" y="{y}" width="{w}" height="1" fill="{c}"/>' for x, y, w, c in rects)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width * 16}" height="{height * 16}" '
            f'shape-rendering="crispEdges"><title>{title}</title>{body}</svg>\n')


def icon_cells(first=0, last=16):
    return [(y - first, [COLORS.get(c) for c in ICON[y]]) for y in range(first, last)]


def word_cells(color):
    rows = [[] for _ in range(9)]
    for index, letter in enumerate(WORD):
        glyph = GLYPHS[letter]
        for y in range(9):
            rows[y] += [color if c == "#" else None for c in glyph[y]]
            if index < len(WORD) - 1:
                rows[y].append(None)
    return rows


def logo(ink):
    word = word_cells(ink)
    width = WORD_LEFT + len(word[0])
    cells = []
    for y, row in icon_cells(ICON_TOP, ICON_TOP + LOGO_ROWS):
        row = row + [None] * (width - len(row))
        if WORD_TOP <= y < WORD_TOP + 9:
            row[WORD_LEFT:] = word[y - WORD_TOP]
        cells.append((y, row))
    return svg(width, LOGO_ROWS, runs(cells), "bitsplat")


def png(scale):
    """The icon enlarged `scale` times, as the bytes of an RGBA PNG."""
    def pixel(c):
        if c not in COLORS:
            return b"\0\0\0\0"
        value = COLORS[c]
        return bytes(int(value[i:i + 2], 16) for i in (1, 3, 5)) + b"\xff"
    raw = b""
    for row in ICON:
        line = b"\0" + b"".join(pixel(c) * scale for c in row)
        raw += line * scale
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    side = 16 * scale
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", side, side, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    assert len(ICON) == 16 and all(len(row) == 16 for row in ICON), "the icon must be 16 x 16"
    assert all(len(g) == 9 and len({len(r) for r in g}) == 1 for g in GLYPHS.values()), "glyphs must be 9 even rows"
    docs = Path(__file__).resolve().parent.parent / "docs"
    (docs / "logo").mkdir(exist_ok=True)
    icon = svg(16, 16, runs(icon_cells()), "bitsplat")
    (docs / "favicon.svg").write_text(icon)
    (docs / "logo" / "icon.svg").write_text(icon)
    (docs / "logo" / "light.svg").write_text(logo("#000000"))
    (docs / "logo" / "dark.svg").write_text(logo("#FFFFFF"))
    for size in (32, 64, 256, 512):
        (docs / "logo" / f"icon-{size}.png").write_bytes(png(size // 16))
    print("wrote docs/favicon.svg and docs/logo/{icon,light,dark}.svg, icon-{32,64,256,512}.png")


if __name__ == "__main__":
    main()
