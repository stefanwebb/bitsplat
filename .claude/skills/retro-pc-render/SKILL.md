---
name: retro-pc-render
description: Render any SplatViewer model, demo or show as a retro PC screen - 320x200, 160x200 double-wide, 640x350, 640x480, 320x240 or Hercules 720x348 art pixels in the Hercules monochrome, CGA 4-colour, EGA 16-colour, EGA 64-colour or VGA 256-colour palette. Use this whenever the user asks to convert, render or show a scene in Hercules, CGA, EGA, VGA, monochrome-monitor, DOS-era, "16-colour adventure game" or "mode 13h" style, names one of those resolutions, or wants a low-resolution fixed-palette version of a scene in this repo, even if they don't name the palette.
---

# Retro PC render

Turns a scene in this repo into a picture with a fixed number of art pixels and a period palette. The work is done by SplatViewer options; `scripts/render.sh` picks the right combination so the choices below don't have to be rebuilt each time.

## Render

Run from the repository root. Whatever follows `--` goes to SplatViewer: what to draw (a model file, `--demo NAME` or `--show NAME`), a camera (`--yaw`, `--pitch`, `--zoom`, `--target`, `--time`), and any option that should override the preset. The script puts `--demo NAME` or `--show NAME` first wherever it is given, since either resets options read before it; everything else after `--` comes last and wins.

```sh
.claude/skills/retro-pc-render/scripts/render.sh --mode 320x200 --palette vga --out out.png -- --show shrine
```

| `--mode` | Screen it stands for | Output size |
| --- | --- | --- |
| `320x200` (default) | EGA and VGA low resolution, mode 13h | 1280x800 |
| `160x200` | double-wide pixels, the earliest 16-colour adventure games | 1280x800 |
| `640x350` | EGA high resolution | 1280x700 |
| `640x480` | VGA high resolution | 1280x960 |
| `320x240` | VGA "mode X", square pixels | 1280x960 |
| `720x348` | Hercules monochrome graphics | 1440x696 |

| `--palette` | Colours | Matching and dither the script sets |
| --- | --- | --- |
| `hercules`, `hercules-amber` | black and a green or amber phosphor | by lightness, full ordered dither |
| `cga` | black, cyan, magenta and white | by eye, mixed in a full checkerboard |
| `ega` (default) | the 16 of the EGA and CGA | by hue, mixed in a full checkerboard |
| `ega64` | all 64 an EGA card can show | by eye (OKLab), ordered dither 0.6 |
| `vga` | the 244 distinct colours of VGA's default palette | by eye, ordered dither 0.3 |

`--crt` gives the picture the 4:3 shape those screens had on a monitor, where 320x200 pixels were taller than wide: output becomes 1600x1200 for the 200-line modes, 1400x1050 for 640x350 and 1392x1044 for 720x348. Leave it off for the square-pixel look of emulator screenshots. With `--crt`, 640x350 has columns of uneven width, because its pixel shape is not a whole number of screen pixels.

Then look at the PNG with Read before reporting: a palette conversion can fail in ways the command's exit code does not show.

## Getting a good picture

**64 and 256 colours** work on any scene as it is. If gradients band too much, raise `--dither`; if the picture looks grainy, lower it.

**Two and four colours** carry tone only through dither, so they suit the high-resolution and brighter scenes best; the brightening below helps them too.

**16 colours need a brighter, more saturated scene.** The palette has a bright and a dark version of each hue and nothing between, so a normally lit scene's shadows fall below the dark version and turn dark grey. Scenes that carry shadows and a low ambient level (most of the shows) come out mostly grey unless the light is flattened first:

```sh
render.sh --palette ega -- --show shrine --ambient 0.65 --ao 0 --contact-shadows 0 --saturation 1.5 --exposure 0.4
```

Put these after the scene, since a scene's own defaults are applied when `--demo` or `--show` is read and would otherwise win. Tune from there: more `--ambient` for flatter fills, less for more two-tone shading.

**For flat fills instead of dithered ones** in 16 colours, add `--dither 0`, and usually `--outlines`, since without dither neighbouring forms often land on the same colour. Don't combine `--outlines` with the checkerboard dither: the lines come out dotted.

**Scenes built for 16 colours** shade cleanly with no tuning: `--show mill` (160x200, flat) and `--show stones` (320x200, dithered) already carry their settings, so run them directly rather than through the script. To build a new one, read the README paragraph on `Scenes/Sixteen.swift`: every surface is an exact palette colour, and the light moves it between a colour and its dark sibling.

## Other outputs

- **A window instead of a file:** run SplatViewer with the same options the script would pass, minus `--snapshot` and `--size`. `--pixels-high N` keeps the picture N lines high at any window size, in whole screen pixels.
- **A video:** replace `--snapshot FILE --size WxH` with `--record FILE.mp4 --size WxH` (needs ffmpeg). Add `--step-fps 10` for animation at a period frame rate.
- **A true-size image** (320x200 actual pixels): add `--size 320x200` after the scene (or the mode's own size; for `160x200` also use 320x200, where each art pixel is two across). Don't scale a large render down instead: resampling blends neighbouring pixels and the palette is lost.

## Options behind the script

`--pixels-high N` sets the number of lines, `--pixel-aspect A` makes art pixels A times as wide as tall, `--palette`, `--palette-match` and `--dither` choose and apply the colours, and `--pixel-art --top-k 0 --supersample` give hard-edged splats with one surface per pixel and edges voted by palette colour. The README's "Pixel-art look" table describes each.
