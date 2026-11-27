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

---

## 验收歌单实测（12 首，含 #13 两首同名）

复现：
```
swift build
.build/debug/lyricsctl probe --title T --artist A [--duration-ms N] --dump logs/playlist_raw
python3 tools/quality.py logs/playlist_raw    # 逐字质量：假等差网格 / 制作人员行 / 段落标记 / 夹译文行
python3 tools/offsets.py logs/playlist_raw    # 各源与 QQ 的行起点差（按文本配对）
```
时长取自 iTunes Search API（nuts、花,太阳,彩虹,你 查不到，未加时长过滤）。原始输出 `logs/probe_playlist.out`。

### 覆盖（取每源第一个候选）

| # | 歌 | QQ | 网易 | 酷狗 | LRCLIB | 翻译 | 选错候选 |
|-|-|-|-|-|-|-|-|
| 1 | 愛錯 王力宏 | 逐字 | 行级 | 无结果¹ | 行级 | — | **网易配到 Live 版**（+2.4s） |
| 2 | 哪里都是你 队长 | 逐字 | 行级 | 逐字 | 行级 | — | **酷狗配到“降调版-泽啧子”**；**LRCLIB 是英文译词** |
| 4 | 花,太阳,彩虹,你 | 逐字 | 行级 | 无结果¹ | 行级 | — | — |
| 5 | Shape of You | 逐字 | 行级 | 无结果 | 行级 | QQ/网易 | — |
| 6 | Patient Zero (Taylor Swift) | 逐字 | 行级 | 无结果 | 行级 | QQ/网易 | **LRCLIB 是 235s 的另一版本**（差 5.1s 且不稳） |
| 7 | Self Aware (Temper City) | 逐字² | 行级 | 无结果 | 行级 | QQ/网易 | — |
| 8 | nuts Lil Peep | 逐字 | 逐字 | 无结果 | 行级 | QQ/网易 | **QQ 配到 lil skil 版（歌词不同，已确认错配；目标为 rainy bear 版）**，同名同艺人同时长 |
| 9 | 群青 YOASOBI | 逐字 | 行级 | 逐字 | 行级 | 三源都有 | — |
| 10 | IF YOU BIGBANG | 逐字 | 行级 | 无结果 | 行级 | QQ/网易 | **LRCLIB 是日文版** |
| 11 | exile | 逐字 | 行级 | 无结果 | 行级 | QQ/网易 | — |
| 13a | Hold On Justin Bieber | 逐字 | 逐字 | 无结果 | 行级 | QQ/网易 | — |
| 13b | Hold On Fadi | 逐字 | 逐字 | 无结果 | 行级 | QQ/网易 | — |

- **12/12 有逐字来源**（QQ 全中），和 LM 登记的“逐字”一致；LM 标“有翻译”的 6 首我们都拿到了翻译。
- 酷狗对英文/韩文全部无结果；¹ 繁体“愛錯”和带逗号的歌名搜不到，换简体“爱错”能搜到 → 检索前要繁转简、去标点重试。
- 6 次“第一个候选不对”：Live 版、翻唱/降调版、同名不同版、外语版、译词上传。仅靠“时长 ±15s”过滤不够。

### 逐字质量（`tools/quality.py`）

- 假等差网格（≥6 词、起点间隔变异系数 < 8%）只占 0–8%，且多为真的匀速唱段（“I will be there for you”、“Oh I oh I”）→
  阈值判定要谨慎，宁可只对整首比例高的源降级，不要逐行误杀。Patient Zero 的 QQ 轴已不再是尝试 1 时的一词一顿匀速。
- ² Self Aware 的 QQ 词是“krc转qrc工具”生成：**50 行中文译文夹在正文里**（时长被压到 19–60ms），另有 8 个 `[Verse]` 段落标记 → 必须拆出译文、丢弃段落行。
- 制作人员行：exile 的 QQ 有 11 行（含 “All Rights Reserved”、“Mastered by”），位置超过前 10 行 → 按内容识别，不按位置。
- 网易 YRC 制作人员行是 JSON 行（`{"t":..,"c":[..]}`），不能当歌词行。

### 跨源时间差（行起点，其它源 − QQ，中位数）

| 歌 | 网易 | 酷狗 | LRCLIB |
|-|-|-|-|
| Hold On (Fadi) | −102 | | −112 |
| Hold On (JB) | −228 | | −266 |
| IF YOU | −469 | | (日文版) |
| Patient Zero | −34 | | (错版本) |
| Self Aware | −173 | | −172 |
| Shape of You | −402 | | −129 |
| exile | −29 | | −129 |
| 哪里都是你 | −466 | +340 | (译词) |
| 愛錯 | (Live 版) | | (繁简不同，未配对) |
| 群青 | −400 | −335 | −421 |
| 花,太阳,彩虹,你 | −178 | | −109 |

- 同一首歌不同源的行起点普遍差 **0–470ms**，网易/LRCLIB 多数比 QQ 早。没有“天然准”的源：哪个源对得上耳朵，
  要在 P1/P4 和 LM 并排听才能定；单曲偏移与“按源偏移”都要能存。
- 跨源时间差 > 1s 或配对率 < 50% 是“配错版本/语言”的可靠信号，可作为候选打分的一项（P2）。
