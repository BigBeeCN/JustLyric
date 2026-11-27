# Spike B — lyricsctl: are the 4 lyric sources alive today?

SwiftPM executable probing **QQ Music (QRC), NetEase Cloud (eapi, LRC/YRC),
Kugou (KRC), LRCLIB** on macOS 26.7. Protocol code ported from attempt 2
(`/Users/bigbee/Projects/Test/2/Sources/LyricifyCore`) — READ-ONLY source,
see its `docs/TESTING-REPORT.md` for the bugs already fixed and re-verified here.

## Build / run

```
cd spikes/lyricsctl
swift build

# probe: search -> top candidate -> fetch -> parse, one row per source
.build/debug/lyricsctl probe --title "Shape of You" --artist "Ed Sheeran" --duration-ms 234000
# search: top-5 candidates per source (no fetch)
.build/debug/lyricsctl search --title "晴天" --artist "周杰伦"
# fetch: dump raw decrypted lyric text
.build/debug/lyricsctl fetch --source qq --id 204331870 --raw
```

`--duration-ms` filters search candidates to those within ±15 s (±20 s for
Kugou); always pass it when known — see RESULTS for the wrong-duration misses.

## Source notes (verified 2026-11-27)

- **QQ**: search `u6.y.qq.com/cgi-bin/musicu.fcg` (`req_1.method=DoSearchForQQMusicDesktop`,
  result in `body.item_song`); lyric via `lyric_download.fcg` → hex → custom
  3DES variant (NOT CommonCrypto, `QQDes.swift`) → optional zlib inflate.
  QRC gives per-syllable `(start,dur)` tags + `[trans:...]` translation.
- **NetEase**: `music.163.com/api/cloudsearch/pc` search; eapi
  `lyric/v1` fetch — params uppercase-hex AES-128-ECB, `eapi=1&eapiPKey=...`
  signed with `-36cd479b6b5-` magic + `params=` header JSON + matching cookie.
  Returns `lrc`/`tlyric`/`romalrc`/`yrc`/`ytlrc`; we prefer **yrc** (syllable)
  and merge ytlrc translation.
- **Kugou**: `lyrics.kugou.com/search?fmt=krc` (4.1 search API needs signing —
  skipped); `download?id=&accesskey=&fmt=krc` → base64 → strip 4-byte header →
  XOR with fixed 16-byte key → zlib. KRC 3-tuple `<start,dur,0>` + language
  payload zip.
- **LRCLIB**: `api.lrclib.net/api/search` + `/api/get/{id}` — plain HTTPS JSON,
  `syncedLyrics` (line-level LRC) + `plainLyrics`. Good duration metadata.

See RESULTS.md for the 6×4 probe table.
