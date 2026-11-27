#!/usr/bin/env python3
"""Cross-source timing check: match lines by normalized text against the QQ dump,
report median / spread of start-time deltas (other − QQ) in ms.
Usage: offsets.py logs/playlist_raw"""
import os, re, sys, statistics as st
from collections import defaultdict
sys.path.insert(0, os.path.dirname(__file__))
from quality import parse

def norm(t): return re.sub(r'[\W_]+', '', t.lower())

def lines_of(path):
    out = []
    has_tags = False
    for raw in open(path, encoding='utf-8'):
        for mm, ss, text in [(m[1], m[2], m[3]) for m in [re.match(r'^\[(\d+):(\d+(?:\.\d+)?)\](.*)$', raw.strip())] if m]:
            has_tags = True
            out.append((int(mm) * 60000 + float(ss) * 1000, norm(text)))
    if not has_tags:
        out = [(ls, norm(t)) for ls, t, _ in parse(path)]
    return [(t, n) for t, n in out if len(n) >= 4]

d = sys.argv[1]
songs = defaultdict(dict)
for f in os.listdir(d):
    song, src = f.rsplit('_', 1)
    songs[song][src[:-4]] = lines_of(os.path.join(d, f))
for song in sorted(songs):
    ref = songs[song].get('qqMusic')
    if not ref: continue
    refmap = defaultdict(list)
    for t, n in ref: refmap[n].append(t)
    row = []
    for src in ('netease', 'kugou', 'lrclib'):
        ls = songs[song].get(src)
        if not ls: continue
        deltas, used = [], defaultdict(int)
        for t, n in ls:
            if n in refmap and used[n] < len(refmap[n]):
                deltas.append(t - refmap[n][used[n]]); used[n] += 1
        if len(deltas) < 3: row.append(f"{src}: matched {len(deltas)}/{len(ls)}"); continue
        med = st.median(deltas)
        spread = st.median([abs(x - med) for x in deltas])
        row.append(f"{src}: med {med:+.0f}ms ±{spread:.0f} ({len(deltas)}/{len(ls)})")
    print(f"{song[:34]:34} " + " | ".join(row))
