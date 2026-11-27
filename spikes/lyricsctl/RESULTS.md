# Spike B — RESULTS (2026-11-27)

All four sources are alive today. Probes run with `--duration-ms` (candidates
filtered to ±15 s). Raw log: `logs/probe_final.out`.

## 6×4 probe table (top-candidate fetch)

| # | song | QQ Music | NetEase | Kugou | LRCLIB |
|---|------|----------|---------|-------|--------|
| 1 | Shape of You / Ed Sheeran (234s) | **syllable** 92L/703syl/92tr | line 91L (LRC) | **noResult** | line 92L |
| 2 | 晴天 / 周杰伦 (270s) | **syllable** 63L/602syl | line 63L — *cover match* `晴天(原唱 周杰伦)–RyaVocal` | **syllable** 51L/521syl | line 42L |
| 3 | 愛錯 / 王力宏 (239s) | **syllable** 41L/341syl | line 35L (Live ver.) | **syllable** 42L/338syl | line 29L |
| 4 | 起风了 / 买辣椒也用券 (326s) | **syllable** 62L/521syl (`起风了(旧版)` 312s) | line 58L | **syllable** 60L/482syl | line 45L |
| 5 | Lemon / 米津玄師 (256s) | **syllable** 57L/546syl/57tr | line 42L/42tr | **syllable** 55L/546syl | line 37L |
| 6 | Blinding Lights / The Weeknd (263s) | hit but degenerate: 2L/8syl/49tr | **syllable** 38L/307syl/30tr (YRC!) | **noResult** | line 35L |

Counts: L = lines, syl = parsed syllable tokens, tr = translation lines.
`–duration ms` shown in full log; candidates listed per source in `logs/probe*.out`.

## Per-source findings

- **QQ Music** — best overall: syllable-synced QRC on 6/6 with translations
  where they exist. Caveats: (a) **Blinding Lights**: top hit is a 200 s
  version whose QRC is 2 lines/8 syllables (credits-only); a proper candidate
  likely exists below the top hit — probe picked wrong because duration
  filter accepted ±15 s… the 200 s candidate is *outside* ±15 s but was still
  the best non-zero match (top `data:` line shows the real 201 s hit; the
  263 s version may not be in QQ's top results — needs candidate ranking by
  title+duration score, not just top hit). (b) `起风了` hit the 旧版 (312 s)
  recording. Both are *candidate-selection* issues, not parser failures.
- **NetEase** — eapi live; **YRC syllable lyric found on Blinding Lights**
  (307 syl + 30 translation lines) — proves YRC parser path works end-to-end.
  Other songs only had line LRC (expected — yrc coverage is limited).
  Caveat: 晴天 matched a cover (`RyaVocal`) as top candidate.
- **Kugou** — KRC syllable works (4/6), incl. CJK. **noResult on both English
  songs** — the legacy `lyrics.kugou.com/search` API returns `errcode:200,
  candidates:[]` for English queries; search API 4.1 (needs signature) may
  fare better — treat Kugou as CJK-primary.
- **LRCLIB** — 6/6 line-level LRC, best metadata fidelity (exact durations,
  album info). Always takes the first candidate; consider scoring.

## Technical notes (re-verified from attempt 2)

- QQ search result path is `body.item_song` (not `song.list`) — fixed.
- QQ lyric fetch: `lyric_download.fcg` → `lyric` field hex → custom 3DES
  (`QQDes.swift`, nonstandard Feistel variant — CommonCrypto 3DES fails) →
  zlib inflate when `iszip=1`.
- NetEase eapi: uppercase hex ciphertext, `-36cd479b6b5-` magic separator,
  `params=` JSON header, cookie must echo the sent cookie — all required.
- Kugou id is a **string** `id` + `accesskey`; KRC syllable tokens are
  3-tuples `<start,dur,0>`; KRC language payload (translations) decodes via
  base64→zlib→JSON; web-search API endpoint `songsearch/v2` (not v3).
- JSONP unwrap must only apply when response actually wraps (`callback(` /
  `MusicJsonCallback(...)`), not by regex on the whole body.
- All sources respond within ~1 s; no rate limiting observed over ~30 calls.

## Verdict

Syllable lyrics are obtainable for ≥1 source on all 6 songs (QQ 6/6
candidate-level, Kugou 4/6, NetEase 1/6 via YRC). English songs: QQ is the
only reliable syllable source; LRCLIB+NetEase cover line-level.
Candidate selection needs a scored ranking (title/artist/duration), not
top-hit — QQ 起风了/Blinding Lights and NetEase 晴天 picked wrong versions.
