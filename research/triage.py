#!/usr/bin/env python3
"""First pass of the relevance review: pick which papers get read closely.

Most of the index is about applications of Gaussian splatting (SLAM, avatars,
driving, medical imaging, generation) that have nothing to offer a renderer.
This pass sets those aside by matching titles and abstracts, so that the
papers left over can each be read and judged (see relevant.jsonl).

A paper is a candidate if
  - its title or abstract uses a specific rendering term (STRONG), or
  - its title uses a broader word such as "fast" or "compression" (TITLE)
    and does not name an application domain (DOMAIN).
A paper whose only match is one STRONG topic in the abstract, under a title
that names an application domain, is set aside too: there the term is nearly
always background ("...unlike ray tracing...").

    python3 research/triage.py                 # print counts
    python3 research/triage.py --batches DIR   # also write candidate batches to DIR
    python3 research/triage.py --rejects N     # print N random set-aside titles, to check the net
"""
import argparse
import json
import os
import random
import re
import textwrap

HERE = os.path.dirname(os.path.abspath(__file__))

# Specific terms, matched in the title and the abstract.
STRONG = {
    "sort": r"\bsort|order[- ]independent|\boit\b|depth peeling|stochastic (?:transparen|splat|raster)|popping|blending order",
    "cull": r"\bcull|early[- ]termination|early[- ]stop(?:ping)? of (?:ray|blend)|visibility (?:buffer|cull|test|precomput)|occlusion cull",
    "tile": r"\btiles?\b|tile-based",
    "raster": r"rasteri[sz]",
    "hw": r"fpga|asic\b|accelerator|hardware|compute shader|webgpu|webgl|vulkan|\bmetal\b|\bcuda\b|shader|energy[- ]efficien|mobile gpu|\bsoc\b|co-?design",
    "alias": r"alias|mip[- ]?(?:map|splat|filter)|low[- ]pass|flicker|shimmer|temporal(?:ly)? stab|super[- ]?sampl|pixel footprint|sub-?pixel|dilation|multi-scale render|zoom",
    "prim": r"surfel|triangle splat|convex|polygon|\bquads?\b|kernel|primitive (?:type|shape|design)|alternative primitive|novel primitive|textured (?:gaussian|splat|surfel|primitive)|per-(?:splat|gaussian|primitive|surfel) textur|billboard|\bbeta\b|half-gaussian|non-gaussian|generali[sz]ed gaussian|student|texel|\bewa\b|surface splatting|volume splatting|point[- ]based render|point splat|hard[- ]edge|sharp (?:edge|boundar)|opaque|discontinu",
    "lod": r"level[- ]of[- ]detail|levels[- ]of[- ]detail|\blod\b|out-of-core|streaming|progressive (?:render|stream|load|transmi)|simplif|decimat|merging gaussians|budget",
    "light": r"relight|shadow|\bbrdf\b|\bpbr\b|physically[- ]based render|specular|reflecti|refract|transparen|translucen|\bglass|glossy|subsurface|global illumination|indirect (?:light|illum)|ambient occlusion|radiance transfer|inverse render|deferred (?:shad|render)|g-?buffer|ray[- ]?trac|path[- ]?trac|ray march|\bbvh\b|environment map|tone[- ]?map|\bbloom\b|\bfog\b|participating medi|volumetric (?:effect|light|scatter)|caustic|depth[- ]of[- ]field|defocus|bokeh|motion blur|shading|albedo|intrinsic decomposition",
    "mesh": r"mesh[- ](?:to|bound|bind|aligned|attached|anchored|based gaussian)|gaussians? (?:on|to|from) (?:the |a )?mesh|mesh (?:convers|rasteri)|hybrid (?:mesh|render|represent)|training[- ]free|without (?:any )?(?:training|optimi[sz]ation)|closed[- ]form|procedural|authoring|content creation|instanc(?:e|ed|ing) render|wang tile|texture synthesis|instanc|\brigged|bound to (?:the |a )?(?:mesh|triangle|surface)|attached to (?:the |a )?(?:mesh|triangle|surface)|mesh[- ]embedded",
    "style": r"styli[sz]|style transfer|artistic|non-?photorealistic|\bnpr\b|cartoon|toon|\bcel\b|anime|sketch|line drawing|outline|silhouette|painterly|brush|stroke|pixel[- ]?art|pixelat|pixeli[sz]|retro|8-bit|16-bit|sprite|palette|colou?r quanti|dither|halfton|stippl|posteri[sz]|recolou?r|isometric|ascii|voxel art",
    "camera": r"orthograph|fisheye|projection error|affine approximation|perspective[- ]correct|exact projection|camera models?|unscented|panoram|omnidirection",
}
# Broader words, matched in the title only.
TITLE = {
    "platform": r"\bmobile\b|smartphone|on-device|edge devices?|browser|\bvr\b|headset|virtual reality|game engine|\bunity\b|unreal|godot|video games?|\bgam(?:es?|ing)\b",
    "compress": r"compress|codebook|vector quanti|compact (?:represent|3d|gaussian)|storage (?:size|cost|footprint|overhead)|file format|\bspz\b|\bgltf\b|bitrate|rate-distortion",
    "prune": r"prun",
    "normal": r"normals?\b",
    "edit": r"edit",
    "anim": r"animat|skinn|rigg|skelet|articulat|physics[- ]based|physical simulation|cloth|fluid|particle (?:system|sim)|deform",
    "speedword": r"real[- ]time|\bfps\b|frames per second|rendering speed|faster render|render(?:ing)? efficien|accelerat|speed[- ]?up|lightweight|efficient|\bfast(?:er)?\b|speedy|instant\b",
}
# Application domains, matched in the title.
DOMAIN = re.compile(r"slam|avatar|\bhead|\bhuman|\bface|facial|talking|portrait|\bhand|\bbody|surg|endoscop|medical|\bct\b|tomograph|x-ray|mri|ultrasound|driving|autonomous|vehicle|street|robot|grasp|manipulat|navigat|locali[sz]ation|relocali|pose estimat|pose-free|segment|semantic|language|open-vocabulary|text-to|image-to-3d|generat|diffusion|sparse[- ]view|few-shot|single[- ]image|monocular|feed-forward|lidar|\bsar\b|satellite|remote sensing|aerial|\buav|drone|watermark|steganograph|attack|adversar|radar|wireless|channel|radio|thermal|hyperspectral|underwater|plant|crop|agricult|forest|heritage|dataset|benchmark|survey|review|quality assessment", re.I)

STRONG = {k: re.compile(v, re.I) for k, v in STRONG.items()}
TITLE = {k: re.compile(v, re.I) for k, v in TITLE.items()}


def triage(r):
    """Return (is_candidate, matched topics)."""
    title = r["title"]
    text = title + ". " + r.get("abstract", "")
    strong = [k for k, p in STRONG.items() if p.search(text)]
    in_title = any(STRONG[k].search(title) for k in strong)
    weak = [k for k, p in TITLE.items() if p.search(title)]
    domain = bool(DOMAIN.search(title))
    if strong:
        if len(strong) == 1 and not in_title and domain and not r.get("sources") == ["arxiv_pixelart"]:
            return False, strong
        return True, strong + weak
    if weak and not domain:
        return True, weak
    # Pixel-art search results need not mention splatting or rendering at all.
    if "arxiv_pixelart" in r.get("sources", []):
        return True, ["style"]
    return False, weak


def load():
    return [json.loads(l) for l in open(os.path.join(HERE, "index.jsonl"))]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--batches", help="directory to write candidate batches into")
    ap.add_argument("--batch-chars", type=int, default=350_000, help="characters of text per batch")
    ap.add_argument("--title-files", type=int, default=2, help="files to split the set-aside titles across")
    ap.add_argument("--rejects", type=int, default=0, help="print this many random set-aside titles")
    ap.add_argument("--skip", help="a relevant.jsonl whose keys have been judged already and are left out of the batches")
    args = ap.parse_args()

    rs = load()
    cand, rejects, counts = [], [], {}
    for r in rs:
        ok, t = triage(r)
        (cand if ok else rejects).append((r, t))
        if ok:
            for k in t:
                counts[k] = counts.get(k, 0) + 1
    print(f"{len(rs)} papers: {len(cand)} candidates, {len(rejects)} set aside")
    print("  " + ", ".join(f"{k} {n}" for k, n in sorted(counts.items(), key=lambda kv: -kv[1])))
    print("  candidate text:", sum(len(r.get("abstract", "")) + len(r["title"]) for r, _ in cand), "characters;",
          sum(1 for r, _ in cand if not r.get("abstract")), "have no abstract")

    if args.rejects:
        random.seed(11)
        for r, _ in random.sample(rejects, min(args.rejects, len(rejects))):
            print("  -", r["key"], "|", r["title"][:110])

    if args.batches:
        done = set()
        if args.skip and os.path.exists(args.skip):
            done = {json.loads(l)["key"] for l in open(args.skip)}
        os.makedirs(args.batches, exist_ok=True)
        batch, size, n = [], 0, 0

        def flush():
            nonlocal batch, size, n
            if batch:
                n += 1
                with open(os.path.join(args.batches, f"batch_{n:02d}.txt"), "w") as f:
                    f.write("\n".join(batch) + "\n")
                batch, size = [], 0

        for r, t in cand:
            if r["key"] in done:
                continue
            body = textwrap.fill("ABSTRACT: " + (r.get("abstract") or "(none recorded)"), 170)
            entry = f"=== {r['key']} | {r['year']}\nTITLE: {r['title']}\n{body}\n"
            batch.append(entry)
            size += len(entry)
            if size >= args.batch_chars:
                flush()
        flush()
        print(f"wrote {n} candidate batches to {args.batches}")

        # The set-aside papers, as titles only, for a second reader to skim.
        rest = [r for r, _ in rejects if r["key"] not in done]
        per = -(-len(rest) // args.title_files)
        for i in range(args.title_files):
            with open(os.path.join(args.batches, f"titles_{i + 1:02d}.txt"), "w") as f:
                for r in rest[i * per:(i + 1) * per]:
                    f.write(f"{r['key']} | {r['title'][:180]}\n")
        print(f"wrote {len(rest)} set-aside titles to {args.title_files} files")


if __name__ == "__main__":
    main()
