#!/usr/bin/env python3
"""Merge sources/*.jsonl into index.jsonl, one paper per line, newest first.

Each entry gets a citation key: first author's surname + year of first
publication, plus a/b/c... only when that key would otherwise collide
(suffixes assigned in order of publication date). Keys are remembered in
keys.json and never change once given; a paper added later takes the next
unused letter. Duplicates across sources
are merged by arXiv id, DOI, or normalised title.

    python3 research/build_index.py
"""
import glob
import json
import os
import re
import unicodedata

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "index.jsonl")
KEYS = os.path.join(HERE, "keys.json")
SUFFIXED = re.compile(r"^[a-z]{1,2}$")
PARTICLES = {"van", "von", "der", "den", "de", "del", "della", "di", "da", "du", "le", "la", "dos", "das", "ter", "ten"}


def ascii_fold(s):
    return unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode()


def surname(name):
    name = re.sub(r"\(.*?\)", "", name).strip()
    if "," in name:  # "Surname, Given"
        parts = name.split(",")[0].split()
    else:
        parts = name.split()
        # drop trailing suffixes like Jr.
        while len(parts) > 1 and parts[-1].rstrip(".").lower() in {"jr", "sr", "ii", "iii", "iv"}:
            parts.pop()
        i = len(parts) - 1
        while i > 0 and parts[i - 1].lower() in PARTICLES:
            i -= 1
        parts = parts[i:]
    s = ascii_fold("".join(parts)).lower()
    return re.sub(r"[^a-z]", "", s) or "anon"


def norm_title(t):
    return re.sub(r"[^a-z0-9]", "", ascii_fold(t).lower())


def suffix(i):
    s = ""
    i += 1
    while i:
        i, r = divmod(i - 1, 26)
        s = chr(97 + r) + s
    return s


def main():
    records, by_id = [], {}
    # arXiv first so its records are the canonical copy when a paper appears twice.
    paths = sorted(glob.glob(os.path.join(HERE, "sources", "*.jsonl")), key=lambda p: (not p.endswith("arxiv.jsonl"), p))
    for path in paths:
        src = os.path.splitext(os.path.basename(path))[0]
        for line in open(path):
            r = json.loads(line)
            ids = [k for k in (r.get("arxiv_id") and "arxiv:" + r["arxiv_id"],
                               r.get("doi") and "doi:" + r["doi"].lower(),
                               r.get("title") and "title:" + norm_title(r["title"])) if k]
            hit = next((by_id[k] for k in ids if k in by_id), None)
            if hit is not None:
                for k, v in r.items():  # fill gaps only
                    if v and not hit.get(k):
                        hit[k] = v
                hit["sources"] = sorted(set(hit["sources"]) | {src})
            else:
                r["sources"] = [src]
                records.append(r)
                hit = r
            for k in ids:
                by_id[k] = hit
            hit.setdefault("_ids", [])
            hit["_ids"] += [k for k in ids if k not in hit["_ids"]]

    for r in records:
        # arXiv's first-posted date wins over a later journal year, so keys stay
        # stable when OpenAlex picks up the published version.
        first = r.get("published") if "arxiv" in r["sources"] else None
        r["year"] = int(first[:4] if first else (r.get("year") or r["published"][:4]))
        r["_base"] = surname(r["authors"][0]) + str(r["year"]) if r.get("authors") else "anon" + str(r["year"])

    # A key, once given, is kept: keys.json remembers which paper has which, so
    # adding papers never renames one that notes or citations already refer to.
    known = json.load(open(KEYS)) if os.path.exists(KEYS) else {}
    taken = set()
    for r in records:
        k = next((known[i] for i in r["_ids"] if i in known), None)
        if k and k not in taken:
            r["key"] = k
            taken.add(k)
    reserved = taken | set(known.values())

    groups = {}
    for r in sorted(records, key=lambda r: (r.get("published") or str(r["year"]), r.get("arxiv_id") or r["title"])):
        if "key" not in r:
            groups.setdefault(r["_base"], []).append(r)
    for base, rs in groups.items():
        # A new paper takes the bare key if it is alone and nobody has the base
        # yet; otherwise the next unused letter (the bare key counts as "a").
        if len(rs) == 1 and not any(k == base or SUFFIXED.match(k[len(base):]) for k in reserved if k.startswith(base)):
            rs[0]["key"] = base
            reserved.add(base)
            continue
        i = 1 if base in reserved else 0
        for r in rs:
            while base + suffix(i) in reserved:
                i += 1
            r["key"] = base + suffix(i)
            reserved.add(r["key"])

    for r in records:
        for i in r["_ids"]:
            known[i] = r["key"]
    tmp = KEYS + ".tmp"
    with open(tmp, "w") as f:
        json.dump(known, f, ensure_ascii=False, indent=0, sort_keys=True)
    os.replace(tmp, KEYS)

    fields = ["key", "title", "authors", "year", "published", "link", "abstract", "arxiv_id", "doi",
              "venue", "journal_ref", "comment", "primary_category", "categories", "sources"]
    records.sort(key=lambda r: (r.get("published") or str(r["year"]), r["key"]), reverse=True)
    tmp = OUT + ".tmp"
    with open(tmp, "w") as f:
        for r in records:
            f.write(json.dumps({k: r[k] for k in fields if r.get(k) not in (None, "", [])}, ensure_ascii=False) + "\n")
    os.replace(tmp, OUT)  # swapped in whole, so a reader never sees half a file
    years = {}
    for r in records:
        years[r["year"]] = years.get(r["year"], 0) + 1
    print(f"{len(records)} papers -> {OUT}")
    for y in sorted(years, reverse=True):
        print(f"  {y}: {years[y]}")


if __name__ == "__main__":
    main()
