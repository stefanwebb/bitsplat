#!/bin/bash
# Renders a SplatViewer scene as a retro PC screen: a fixed number of art
# pixels in an EGA or VGA palette. Run from the repository's root.
#
#   render.sh [--mode MODE] [--palette hercules|hercules-amber|cga|ega|ega64|vga] [--crt] [--out FILE.png] -- VIEWER ARGUMENTS
#
# VIEWER ARGUMENTS say what to draw (a model file, --demo NAME or --show NAME)
# and may add any SplatViewer option; they come last, so they override the
# preset. MODE is 320x200 (default), 160x200, 640x350, 640x480, 320x240 or 720x348.
set -euo pipefail
mode=320x200 palette=ega crt=0 out=retro.png
while [ $# -gt 0 ]; do
    case "$1" in
        --mode) mode=$2; shift 2 ;;
        --palette) palette=$2; shift 2 ;;
        --crt) crt=1; shift ;;
        --out) out=$2; shift 2 ;;
        --) shift; break ;;
        *) echo "render.sh: unknown option $1 (viewer arguments go after --)" >&2; exit 2 ;;
    esac
done
[ $# -gt 0 ] || { echo "render.sh: nothing to draw: give a model file, --demo NAME or --show NAME after --" >&2; exit 2; }

# Per mode: lines, output size with square screen pixels, pixel aspect;
# then the same for the 4:3 shape those screens had on a monitor.
case "$mode" in
    320x200) high=200; size=1280x800;  aspect=1;      crtSize=1600x1200; crtAspect=0.8333333 ;;
    160x200) high=200; size=1280x800;  aspect=2;      crtSize=1600x1200; crtAspect=1.6666667 ;;
    640x350) high=350; size=1280x700;  aspect=1;      crtSize=1400x1050; crtAspect=0.7291667 ;;
    640x480) high=480; size=1280x960;  aspect=1;      crtSize=1280x960;  crtAspect=1 ;;
    720x348) high=348; size=1440x696;  aspect=1;      crtSize=1392x1044; crtAspect=0.6444444 ;;
    320x240) high=240; size=1280x960;  aspect=1;      crtSize=1280x960;  crtAspect=1 ;;
    *) echo "render.sh: --mode expects 320x200, 160x200, 640x350, 640x480, 320x240 or 720x348" >&2; exit 2 ;;
esac
if [ "$crt" = 1 ]; then size=$crtSize; aspect=$crtAspect; fi

# Per palette: how colours are matched and mixed. Sixteen colours are too far
# apart for nearest-colour matching to keep hues, so they are matched by hue
# and mixed in a checkerboard; the larger palettes match by eye, with less
# dither the more colours there are.
case "$palette" in
    # Two colours can only show tone, so everything is in the dither.
    hercules|hercules-amber) look=(--palette "$palette" --dither 1) ;;
    cga)   look=(--palette cga --dither 1 --dither-pattern checker) ;;
    ega)   look=(--palette ega --palette-match hue --dither 1 --dither-pattern checker) ;;
    ega64) look=(--palette ega64 --dither 0.6) ;;
    vga)   look=(--palette vga --dither 0.3) ;;
    *) echo "render.sh: --palette expects hercules, hercules-amber, cga, ega, ega64 or vga" >&2; exit 2 ;;
esac

# --demo NAME and --show NAME go first. A demo applies the pixel-art preset and
# its scene's defaults when it is read, and a show stands for its whole set of
# options, so anything given before them is reset; after them, the look below
# replaces what they set, and the caller's own options, last, still win.
scene=() rest=()
while [ $# -gt 0 ]; do
    case "$1" in
        --demo|--show) [ $# -ge 2 ] || { echo "render.sh: $1 needs a name" >&2; exit 2; }; scene+=("$1" "$2"); shift 2 ;;
        *) rest+=("$1"); shift ;;
    esac
done

viewer=.build/release/SplatViewer
[ -x "$viewer" ] || swift build -c release >&2
"$viewer" ${scene[@]+"${scene[@]}"} --pixel-art --top-k 0 --supersample "${look[@]}" --pixels-high "$high" --pixel-aspect "$aspect" \
    --size "$size" --snapshot "$out" ${rest[@]+"${rest[@]}"}
