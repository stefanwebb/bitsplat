#!/usr/bin/env python3
"""Print the title and abstract of papers in the index, by citation key.

    python3 research/show.py kerbl2023 ebert2026
"""
import json
import os
import sys
import textwrap

want = set(sys.argv[1:])
for line in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "index.jsonl")):
    r = json.loads(line)
    if r["key"] in want:
        print(f"=== {r['key']} | {r['year']} | {r['link']}\nTITLE: {r['title']}")
        print(textwrap.fill("ABSTRACT: " + (r.get("abstract") or "(none recorded)"), 170) + "\n")
