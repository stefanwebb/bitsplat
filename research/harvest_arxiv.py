#!/usr/bin/env python3
"""Harvest every arXiv paper on Gaussian splatting into sources/arxiv.jsonl.

Queries arXiv's official API one month at a time (newest first) so no single
query hits the API's paging limit, and waits 3 s between requests as arXiv
asks. Re-running resumes: months already harvested are skipped.

    python3 research/harvest_arxiv.py [--from 2023] [--to 2026]
    python3 research/harvest_arxiv.py --from 1991 --to 2022 --by all   # sparse early years
    python3 research/harvest_arxiv.py --topic splatting --from 1991 --by all  # non-Gaussian splatting
    python3 research/harvest_arxiv.py --topic gaussians --from 1991 --by all  # "3D Gaussians" without "splat"
    python3 research/harvest_arxiv.py --topic loose --from 2023 --by all      # "Gaussians" + rendering words
    python3 research/harvest_arxiv.py --topic pixelart --from 1991 --by all   # pixel art / stylised rendering
"""
import argparse
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
API = "https://export.arxiv.org/api/query"
NS = {"a": "http://www.w3.org/2005/Atom", "arxiv": "http://arxiv.org/schemas/atom",
      "os": "http://a9.com/-/spec/opensearch/1.1/"}

TERMS = ['"gaussian splatting"', '"gaussian splat"', '"gaussian splats"', "3DGS", "2DGS"]
GAUSSIAN = "(" + " OR ".join(f"ti:{t} OR abs:{t}" for t in TERMS) + ")"
SPLAT = "(" + " OR ".join(f"ti:{t} OR abs:{t}" for t in ["splatting", "splats", "splat"]) + ")"
VISION = "(cat:cs.CV OR cat:cs.GR OR cat:cs.RO OR cat:cs.MM OR cat:eess.IV)"
PRIMS = " OR ".join(f"ti:{t} OR abs:{t}" for t in [
    '"3D Gaussians"', '"3D Gaussian"', '"2D Gaussians"', '"4D Gaussians"', '"Gaussian primitives"', '"Gaussian avatars"',
    '"anisotropic Gaussians"', '"Gaussian surfels"', '"Gaussian particles"', "surfels", "surfel"])
TOPICS = {
    # Gaussian splatting proper -> sources/arxiv.jsonl
    "gaussian": ("arxiv", GAUSSIAN),
    # Any other splatting: texel, EWA, surface, volume and triangle splatting,
    # including papers that mention Gaussians but never the phrase "Gaussian
    # splatting" -> sources/arxiv_splatting.jsonl
    "splatting": ("arxiv_splatting", f"({SPLAT} ANDNOT {GAUSSIAN})"),
    # Papers on Gaussian primitives that never say "splat" at all ("3D
    # Gaussians", "Gaussian primitives", surfels), in graphics and vision
    # categories only -> sources/arxiv_gaussians.jsonl
    "gaussians": ("arxiv_gaussians", f"(({PRIMS}) AND {VISION}) ANDNOT ({GAUSSIAN} OR {SPLAT})"),
    # The long tail: papers that only say "Gaussians" next to rendering words
    # ("Gaussian Light Transport"). About half are off topic (Gaussian noise,
    # Gaussian processes) -> sources/arxiv_gaussians_loose.jsonl
    "loose": ("arxiv_gaussians_loose",
              "((ti:gaussian OR abs:gaussian OR ti:gaussians OR abs:gaussians) AND (abs:rendering OR abs:rendered"
              " OR abs:avatars OR abs:avatar OR abs:primitives OR abs:\"novel view\" OR abs:\"view synthesis\""
              " OR abs:\"radiance field\" OR abs:\"radiance fields\") AND (cat:cs.GR OR cat:cs.CV)"
              f" AND submittedDate:[202307010000 TO 203001010000]) ANDNOT ({GAUSSIAN} OR {SPLAT} OR {PRIMS})"),
    # Pixel art and stylised rendering, splatting or not -> sources/arxiv_pixelart.jsonl.
    # Ambiguous words (sprites, dithering) only count in graphics/vision categories.
    "pixelart": ("arxiv_pixelart", "(" + " OR ".join(
        f"ti:{t} OR abs:{t}" for t in ['"pixel art"', '"pixel-art"', "pixelart", '"non-photorealistic"',
                                       '"stylized rendering"', '"stylised rendering"', '"cel shading"',
                                       '"cel-shading"', '"toon shading"', '"voxel art"'])
        + " OR ((ti:sprite OR ti:sprites OR abs:\"sprite sheet\" OR abs:\"game sprites\" OR abs:dithering"
          " OR abs:\"color quantization\" OR abs:\"colour quantization\" OR abs:\"palette quantization\""
          " OR abs:\"limited palette\") AND (cat:cs.GR OR cat:cs.CV)))"),
}
PAGE = 500
DELAY = 3.0


def fetch(params, tries=6):
    url = API + "?" + urllib.parse.urlencode(params)
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "research-index-harvester/1.0"})
            with urllib.request.urlopen(req, timeout=90) as r:
                return r.read()
        except Exception as e:  # network hiccup or 429/503
            wait = DELAY * (2 ** i)
            print(f"  retry {i + 1} after {wait:.0f}s: {e}", file=sys.stderr)
            time.sleep(wait)
    raise RuntimeError("arXiv API kept failing for " + url)


def clean(s):
    return re.sub(r"\s+", " ", (s or "")).strip()


def parse(xml):
    root = ET.fromstring(xml)
    total = int(root.findtext("os:totalResults", "0", NS))
    out = []
    for e in root.findall("a:entry", NS):
        full_id = e.findtext("a:id", "", NS).rsplit("/abs/", 1)[-1]
        if not full_id:
            continue
        base_id = re.sub(r"v\d+$", "", full_id)
        out.append({
            "arxiv_id": base_id,
            "title": clean(e.findtext("a:title", "", NS)),
            "authors": [clean(a.findtext("a:name", "", NS)) for a in e.findall("a:author", NS)],
            "published": e.findtext("a:published", "", NS)[:10],
            "updated": e.findtext("a:updated", "", NS)[:10],
            "link": f"https://arxiv.org/abs/{base_id}",
            "abstract": clean(e.findtext("a:summary", "", NS)),
            "categories": [c.get("term") for c in e.findall("a:category", NS)],
            "primary_category": (e.find("arxiv:primary_category", NS).get("term")
                                 if e.find("arxiv:primary_category", NS) is not None else None),
            "doi": e.findtext("arxiv:doi", None, NS),
            "journal_ref": clean(e.findtext("arxiv:journal_ref", None, NS)) or None,
            "comment": clean(e.findtext("arxiv:comment", None, NS)) or None,
        })
    return total, out


def ranges(y0, y1, by):
    if by == "all":  # one query for the whole span: fine when matches are few (pre-2023)
        yield f"{y0}-{y1}", f"{y0}01010000", f"{y1 + 1}01010000"
        return
    for y in range(y1, y0 - 1, -1):
        for m in range(12, 0, -1):
            nm_y, nm = (y + 1, 1) if m == 12 else (y, m + 1)
            yield f"{y}-{m:02d}", f"{y}{m:02d}010000", f"{nm_y}{nm:02d}010000"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--from", dest="y0", type=int, default=2023)
    ap.add_argument("--to", dest="y1", type=int, default=2026)
    ap.add_argument("--by", choices=["month", "all"], default="month",
                    help="query month by month (default), or the whole span at once")
    ap.add_argument("--topic", choices=sorted(TOPICS), default="gaussian")
    args = ap.parse_args()
    name, topic = TOPICS[args.topic]
    out_path = os.path.join(HERE, "sources", name + ".jsonl")
    done_path = os.path.join(HERE, "sources", name + "_months_done.txt")

    done = set(open(done_path).read().split()) if os.path.exists(done_path) else set()
    seen = set()
    if os.path.exists(out_path):
        for line in open(out_path):
            seen.add(json.loads(line)["arxiv_id"])

    with open(out_path, "a") as out, open(done_path, "a") as done_f:
        for label, lo, hi in ranges(args.y0, args.y1, args.by):
            if label in done:
                continue
            q = f"{topic} AND submittedDate:[{lo} TO {hi}]"
            start, total, added = 0, None, 0
            while total is None or start < total:
                xml = fetch({"search_query": q, "start": start, "max_results": PAGE,
                             "sortBy": "submittedDate", "sortOrder": "descending"})
                total, entries = parse(xml)
                time.sleep(DELAY)
                if not entries and start < total:
                    # arXiv occasionally returns an empty page; retry once.
                    xml = fetch({"search_query": q, "start": start, "max_results": PAGE,
                                 "sortBy": "submittedDate", "sortOrder": "descending"})
                    total, entries = parse(xml)
                    time.sleep(DELAY)
                    if not entries:
                        raise RuntimeError(f"{label}: empty page at {start}/{total}")
                for rec in entries:
                    if args.topic == "pixelart" and not (rec["primary_category"] or "").startswith(("cs.", "eess.")):
                        continue  # "pixel art" / "quantization" also turn up in physics and astronomy
                    if rec["arxiv_id"] not in seen:
                        seen.add(rec["arxiv_id"])
                        out.write(json.dumps(rec, ensure_ascii=False) + "\n")
                        added += 1
                start += len(entries)
            out.flush()
            done_f.write(label + "\n")
            done_f.flush()
            print(f"{label}: {total} matches, {added} new, {len(seen)} total", flush=True)


if __name__ == "__main__":
    main()
