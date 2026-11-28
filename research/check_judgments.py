#!/usr/bin/env python3
"""Check a reader's judgments file against the batch it was written for.

    python3 research/check_judgments.py BATCH.txt JUDGMENTS.jsonl   # every paper judged once
    python3 research/check_judgments.py --titles TITLES.txt JUDGMENTS.jsonl   # only keys from the list, none twice
"""
import json
import sys

TIERS = {"high", "medium", "low", "none"}
TOPICS = {"rasteriser", "ordering", "antialiasing", "primitives", "lod", "compression", "lighting", "mesh-authoring",
          "animation", "stylisation", "camera", "engine", "survey"}


def main():
    args = sys.argv[1:]
    titles = args[0] == "--titles"
    if titles:
        args = args[1:]
    batch, out = args
    if titles:
        keys = [l.split(" | ", 1)[0] for l in open(batch) if " | " in l]
    else:
        keys = [l[4:].split(" | ")[0] for l in open(batch) if l.startswith("=== ")]
    want, seen, bad = set(keys), {}, []
    for n, line in enumerate(open(out), 1):
        if not line.strip():
            continue
        try:
            j = json.loads(line)
        except ValueError as e:
            bad.append(f"line {n}: not valid JSON ({e})")
            continue
        k = j.get("key")
        if k not in want:
            bad.append(f"line {n}: key {k!r} is not in this batch")
            continue
        if k in seen:
            bad.append(f"line {n}: key {k} judged twice (first on line {seen[k]})")
        seen[k] = n
        tier = j.get("relevance")
        if tier not in TIERS:
            bad.append(f"line {n}: relevance {tier!r} is not one of {sorted(TIERS)}")
        elif tier != "none":
            if not j.get("note") or len(j["note"].split()) > 60:
                bad.append(f"line {n}: {k} needs a note of at most 60 words")
            t = j.get("topics")
            if not t or not set(t) <= TOPICS:
                bad.append(f"line {n}: {k} topics {t!r} must be a non-empty list drawn from {sorted(TOPICS)}")
    missing = [] if titles else [k for k in keys if k not in seen]
    for b in bad[:40]:
        print(b)
    if missing:
        print(f"{len(missing)} papers not judged yet, starting with: {' '.join(missing[:8])}")
    tiers = {}
    for line in open(out):
        try:
            tiers[json.loads(line).get("relevance")] = tiers.get(json.loads(line).get("relevance"), 0) + 1
        except ValueError:
            pass
    print("OK" if not bad and not missing else "NOT DONE", "-", len(seen), "of", len(keys), "judged;", tiers)


if __name__ == "__main__":
    main()
