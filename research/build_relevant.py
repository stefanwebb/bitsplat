#!/usr/bin/env python3
"""Merge the readers' judgments into relevant.jsonl and relevant.md.

judgments/*.jsonl hold one line per paper a reader graded, under the criteria
in relevance_brief.md. This joins the papers graded low or better to the index
and writes them out twice: relevant.jsonl for tools (one paper per line, best
first) and relevant.md for reading (grouped by topic, then by grade).

    python3 research/build_relevant.py
"""
import glob
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
GRADES = ["high", "medium", "low"]
TOPICS = [
    ("rasteriser", "Rasteriser speed", "Projection, culling, sorting, tiling, blending, GPU design, and measurements on Apple, mobile and web GPUs."),
    ("ordering", "Ordering and transparency", "Popping, per-pixel sorting, order-independent and stochastic transparency, sort-free blending."),
    ("antialiasing", "Anti-aliasing and stability", "Aliasing, filtering, behaviour across zoom levels, shimmer, flicker, supersampling."),
    ("primitives", "Primitives and kernels", "Kernel shapes, surfels, triangles, convex shapes, textured, hard-edged and opaque splats."),
    ("lod", "Level of detail", "Hierarchies, merging and simplification, budgets, visibility, streaming of large scenes."),
    ("compression", "Compact records and formats", "Quantised attributes, compact splat records and file formats that bear on render-time memory or loading."),
    ("lighting", "Lighting and effects", "Normals, shadows, relighting, materials, global illumination, reflections, ray tracing, transparency, fog, water, depth of field."),
    ("mesh-authoring", "Meshes and authored content", "Mesh-to-splat conversion, splats built without training, mesh-bound splats, hybrid mesh and splat rendering, instancing."),
    ("animation", "Animation", "Deforming, skinning and rigging splats, physics, moving splats at render time."),
    ("stylisation", "Stylisation and pixel art", "Non-photorealistic rendering, pixel art, palettes, quantisation, dithering, outlines, style consistency."),
    ("camera", "Camera models", "Orthographic, exact and perspective-correct projection, wide-angle cameras."),
    ("engine", "Engines and tools", "Game-engine and VR integration, compositing, editing tools."),
    ("survey", "Surveys and benchmarks", "Surveys and benchmarks covering the rendering side."),
]


def main():
    index = {}
    for line in open(os.path.join(HERE, "index.jsonl")):
        r = json.loads(line)
        index[r["key"]] = r

    judged, flagged, unknown = {}, {}, []
    for path in sorted(glob.glob(os.path.join(HERE, "judgments", "*.jsonl"))):
        for line in open(path):
            if not line.strip():
                continue
            j = json.loads(line)
            k = j["key"]
            if k not in index:
                unknown.append(k)
                continue
            # A paper two readers graded keeps the higher grade.
            rank = (GRADES + ["none"]).index(j["relevance"])
            if k in judged and judged[k] <= rank:
                continue
            judged[k] = rank
            if j["relevance"] != "none":
                flagged[k] = j
            else:
                flagged.pop(k, None)
    if unknown:
        print(f"warning: {len(unknown)} judgments name keys not in the index: {' '.join(unknown[:8])}")

    rows = []
    for k, j in flagged.items():
        r = index[k]
        rows.append({"key": k, "relevance": j["relevance"], "topics": j["topics"], "note": j["note"].strip(),
                     "title": r["title"], "year": r["year"], "link": r["link"],
                     **({"venue": r["venue"]} if r.get("venue") else {}),
                     **({} if r.get("abstract") else {"title_only": True})})
    rows.sort(key=lambda x: (GRADES.index(x["relevance"]), -x["year"], x["key"]))
    with open(os.path.join(HERE, "relevant.jsonl"), "w") as f:
        for x in rows:
            f.write(json.dumps(x, ensure_ascii=False) + "\n")

    n = {g: sum(1 for x in rows if x["relevance"] == g) for g in GRADES}
    read = sum(1 for k in judged)
    out = ["# Papers relevant to the renderer", "",
           f"Of the {len(index):,} papers in `index.jsonl`, {len(rows):,} are flagged here as possibly useful to this project: "
           f"**{n['high']} high**, **{n['medium']} medium** and **{n['low']} low**. Each has a note on why.", "",
           "How this was made:", "",
           f"- A keyword pass (`triage.py`) set aside the papers that are plainly about applications such as SLAM, avatars, driving and medical imaging. "
           f"The {read:,} papers recorded in `judgments/` were then graded one by one from the title and abstract, against the criteria in `relevance_brief.md`. "
           "The titles of the set-aside papers were skimmed as well, and any that looked promising were graded the same way.",
           "- The grades come from abstracts only. Nobody has read the papers, so a note says what the abstract claims, not what the paper delivers.",
           "- **High** means a technique we could implement or measure against directly. **Medium** means a related idea that needs adapting. **Low** means tangential but worth knowing about.",
           "- A paper is listed once, under its main topic; its other topics follow its key. `relevant.jsonl` has the same entries one per line, for tools.", "",
           "| Topic | High | Medium | Low |", "|---|---|---|---|"]
    by_topic = {t: [x for x in rows if x["topics"][0] == t] for t, _, _ in TOPICS}
    for t, name, _ in TOPICS:
        c = [sum(1 for x in by_topic[t] if x["relevance"] == g) for g in GRADES]
        out.append(f"| [{name}](#{name.lower().replace(' ', '-').replace(',', '')}) | {c[0]} | {c[1]} | {c[2]} |")
    out.append("")
    for t, name, blurb in TOPICS:
        if not by_topic[t]:
            continue
        out += [f"## {name}", "", blurb, ""]
        for g in GRADES:
            xs = [x for x in by_topic[t] if x["relevance"] == g]
            if not xs:
                continue
            out += [f"### {g.capitalize()} ({len(xs)})", ""]
            for x in xs:
                also = ", ".join(x["topics"][1:])
                title = x["title"].replace("[", "(").replace("]", ")").replace("|", "/")
                out.append(f"- **[{title}]({x['link']})** · `{x['key']}` · {x['year']}" + (f" · also {also}" if also else ""))
                out.append(f"  {x['note']}")
            out.append("")
    with open(os.path.join(HERE, "relevant.md"), "w") as f:
        f.write("\n".join(out))
    print(f"{read} papers graded; {len(rows)} flagged: {n}")
    for t, name, _ in TOPICS:
        print(f"  {name:30} {len(by_topic[t])}")


if __name__ == "__main__":
    main()
