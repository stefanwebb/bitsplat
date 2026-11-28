#!/usr/bin/env python3
"""Harvest Gaussian splatting papers from OpenAlex into sources/openalex.jsonl.

OpenAlex covers conference and journal papers that never went to arXiv. Works
it links to an arXiv preprint carry that arXiv id, so build_index.py merges
them with the arXiv records instead of listing them twice.

    python3 research/harvest_openalex.py [--from 2023] [--to 2026]
    python3 research/harvest_openalex.py --from 1950 --to 2022 --out research/sources/openalex_pre2023.jsonl
"""
import argparse
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "sources", "openalex.jsonl")
API = "https://api.openalex.org/works"
QUERY = '"gaussian splatting" OR "gaussian splat" OR "gaussian splats" OR 3DGS OR 2DGS'
SELECT = ("id,doi,title,display_name,publication_date,publication_year,type,authorships,"
          "abstract_inverted_index,primary_location,locations,ids")
ARXIV_RE = re.compile(r"arxiv\.org/(?:abs|pdf)/(\d{4}\.\d{4,5})|10\.48550/arxiv\.(\d{4}\.\d{4,5})", re.I)


# OpenAlex's text search also turns up dataset/code deposits and papers where
# "3DGS" or "Gaussian" means something else (3D graphene sheets, distributed
# generators). Keep papers only, and when we can read the abstract, require it
# to actually be about splatting.
KEEP_TYPES = {"article", "conference-paper", "preprint", "book-chapter", "dissertation", "review",
              "proceedings-article", "report", None}
SPLAT = re.compile(r"splat|高斯", re.I)
HINT = re.compile(r"gaussian|[A-Za-z0-9-]*GS\b|\bGS[A-Z0-9-]")  # 3DGS, DPDGS, GSDreamer (case-sensitive)
CONTEXT = re.compile(r"render|radiance|view synthesis|novel view|reconstruct|scene|avatar|slam|nerf|"
                     r"rasteri|3d gaussian|point cloud|real-time", re.I)


def relevant(r):
    if r["type"] not in KEEP_TYPES:
        return False
    if not r["abstract"]:
        return True  # OpenAlex matched on text it does not return to us
    t = r["title"] + " " + r["abstract"]
    return bool(SPLAT.search(t) or (HINT.search(t) and CONTEXT.search(t)))


def fetch(params, tries=6):
    url = API + "?" + urllib.parse.urlencode(params)
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "research-index-harvester/1.0"})
            with urllib.request.urlopen(req, timeout=90) as r:
                return json.load(r)
        except Exception as e:
            wait = 2 ** (i + 1)
            print(f"  retry {i + 1} after {wait}s: {e}", file=sys.stderr)
            time.sleep(wait)
    raise RuntimeError("OpenAlex kept failing for " + url)


def abstract(inv):
    if not inv:
        return None
    pos = [(p, w) for w, ps in inv.items() for p in ps]
    return re.sub(r"\s+", " ", " ".join(w for _, w in sorted(pos))).strip() or None


def arxiv_id(w):
    blobs = [w.get("doi") or ""] + [json.dumps(l) for l in w.get("locations") or []]
    for b in blobs:
        m = ARXIV_RE.search(b)
        if m:
            return m.group(1) or m.group(2)
    return None


def record(w):
    doi = (w.get("doi") or "").replace("https://doi.org/", "") or None
    ax = arxiv_id(w)
    if doi and doi.lower().startswith("10.48550/arxiv"):
        doi = None  # arXiv's own DOI; the arxiv id already identifies it
    pl = w.get("primary_location") or {}
    src = pl.get("source") or {}
    landing = pl.get("landing_page_url")
    link = f"https://arxiv.org/abs/{ax}" if ax else (f"https://doi.org/{doi}" if doi else landing or w["id"])
    return {
        "title": re.sub(r"\s+", " ", w.get("display_name") or w.get("title") or "").strip(),
        "authors": [a["author"]["display_name"] for a in w.get("authorships") or [] if a.get("author")],
        "published": w.get("publication_date"),
        "year": w.get("publication_year"),
        "link": link,
        "abstract": abstract(w.get("abstract_inverted_index")),
        "arxiv_id": ax,
        "doi": doi,
        "venue": src.get("display_name"),
        "type": w.get("type"),
        "openalex_id": w["id"].rsplit("/", 1)[-1],
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--from", dest="y0", type=int, default=2023)
    ap.add_argument("--to", dest="y1", type=int, default=2026)
    ap.add_argument("--out", default=OUT, help="output file (overwritten), default sources/openalex.jsonl")
    args = ap.parse_args()

    n = 0
    with open(args.out, "w") as out:
        for year in range(args.y1, args.y0 - 1, -1):
            # Page numbers rather than cursor= : cursor paging needs an API key,
            # while page= reaches the first 10,000 results without one.
            page, got = 1, 0
            while page:
                d = fetch({"filter": f"title_and_abstract.search:{QUERY},publication_year:{year}",
                           "select": SELECT, "per-page": 200, "page": page})
                for w in d["results"]:
                    r = record(w)
                    if r["title"] and relevant(r):
                        out.write(json.dumps(r, ensure_ascii=False) + "\n")
                        got += 1
                page = page + 1 if d["results"] and page * 200 < min(d["meta"]["count"], 10000) else None
                time.sleep(0.2)
            n += got
            print(f"{year}: {got} works ({d['meta']['count']} reported), {n} total", flush=True)


if __name__ == "__main__":
    main()
