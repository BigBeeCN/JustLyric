#!/usr/bin/env python3
"""Quality audit of dumped word-level lyrics (QRC / YRC / KRC).
Usage: quality.py logs/playlist_raw
Per file: lyric lines, words, even-grid lines (fake word timing), credit/section/interleaved-translation lines."""
import os, re, sys, statistics as st

CJK = re.compile(r'[\u4e00-\u9fff]')
CREDIT = re.compile(r'(词|曲|编曲|制作|混音|和声|吉他|贝斯|鼓|监制|录音|母带|出品|发行|OP|SP|by\s*[:：]|Lyrics by|Composed|Produced|Written by|TME|未经)', re.I)
SECTION = re.compile(r'^\s*\[?\s*(verse|chorus|pre-chorus|bridge|intro|outro|hook|refrain)\b.*\]?\s*$', re.I)

def parse(path):
    lines = []
    for raw in open(path, encoding='utf-8'):
        raw = raw.rstrip('\n')
        m = re.match(r'^\[(\d+),(\d+)\](.*)$', raw)
        if not m: continue
        ls, body = int(m[1]), m[3]
        words = []
        if re.search(r'<\d+,\d+,\d+>', body):          # KRC, relative
            for s, d, t in re.findall(r'<(\d+),(\d+),\d+>([^<]*)', body):
                words.append((ls + int(s), int(d), t))
        elif re.match(r'^\(\d+,\d+,\d+\)', body):        # YRC, absolute, tag before text
            for s, d, t in re.findall(r'\((\d+),(\d+),\d+\)([^(]*)', body):
                words.append((int(s), int(d), t))
        else:                                             # QRC, absolute, tag after text
            for t, s, d in re.findall(r'(.*?)\((\d+),(\d+)\)', body):
                words.append((int(s), int(d), t))
        text = ''.join(w[2] for w in words)
        words = [w for w in words if w[2].strip()]
        lines.append((ls, text.strip(), words))
    return lines

def even_grid(words):
    if len(words) < 6: return False
    diffs = [b[0] - a[0] for a, b in zip(words, words[1:])]
    m = st.mean(diffs)
    return m > 0 and st.pstdev(diffs) / m < 0.08

def audit(path):
    lines = parse(path)
    if not lines: return None
    english_song = sum(1 for _, t, _ in lines if CJK.search(t)) < len(lines) * 0.6
    r = dict(lines=0, words=0, even=0, credit=0, section=0, interleaved=0, ex_even=[])
    for i, (ls, text, words) in enumerate(lines):
        if not text: continue
        if i < 2 and ' - ' in text or CREDIT.search(text) and i < 12: r['credit'] += 1; continue
        if SECTION.match(text): r['section'] += 1; continue
        if english_song and CJK.search(text) and not re.search(r'[A-Za-z]{3}', text): r['interleaved'] += 1; continue
        r['lines'] += 1; r['words'] += len(words)
        if even_grid(words):
            r['even'] += 1
            if len(r['ex_even']) < 2: r['ex_even'].append(f"{ls/1000:.1f}s {text[:40]}")
    return r

def main():
  d = sys.argv[1]
  print(f"{'file':52} {'lines':>5} {'words':>5} {'even':>5} {'cred':>4} {'sect':>4} {'intl':>4}")
  for f in sorted(os.listdir(d)):
      if 'lrclib' in f: continue
      r = audit(os.path.join(d, f))
      if r is None: print(f"{f[:52]:52}  (no word-level lines)"); continue
      pct = f"{100*r['even']/max(r['lines'],1):.0f}%"
      print(f"{f[:52]:52} {r['lines']:5} {r['words']:5} {pct:>5} {r['credit']:4} {r['section']:4} {r['interleaved']:4}  {' | '.join(r['ex_even'])}")

if __name__ == '__main__': main()
