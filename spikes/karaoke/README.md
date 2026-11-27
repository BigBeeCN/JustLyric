# Spike C — SwiftUI TextRenderer karaoke prototype + perf

Decides whether macOS 15 `TextRenderer` is good enough for Apple-Music-style
word-by-word lyrics. Fake monotonic clock loops hardcoded syllable timings
(`Sources/karaoke/Model.swift`); `TimelineView(.animation)` drives the view.

## Run

```
swift build -c release        # (debug numbers were used for RESULTS; release is faster)
.build/debug/karaoke --scene single --seconds 30 [--selfie /tmp/selfie.png]
.build/debug/karaoke --scene stress --seconds 30 [--selfie /tmp/selfie.png]
```

- `single`: cycles 3 lines — English, CJK, long wrapped — one active line at 44pt.
- `stress`: 12 lines, active line 34pt karaoke, others static/dimmed.
- Prints `=== STATS ===` every `--seconds` (cumulative since launch):
  frame-interval mean/p95/p99/max + % over `1/refresh + 2ms`,
  and mean/p99/max time inside `draw(layout:in:)`.
- Prints `WINDOWID=` and `REFRESH=` at launch.
- `--selfie PATH` self-captures the window every 250 ms (needed because
  `screencapture` requires Screen Recording permission the terminal may lack).
  **Do not measure with --selfie on** — `cacheDisplay` on the main thread causes
  40–50 ms frame hitches every 250 ms (verified: disappears without it).

## How timing reaches the renderer

`TextAttribute` is only `Hashable` — a marker. Per-syllable timing rides via
`Text(verbatim: syl).customAttribute(KaraokeAttribute(...))` concatenated with
`+` (deprecated in macOS 26 but functional); each segment's value is readable
in the renderer via `run[KaraokeAttribute.self]` / `slice[...]`. There is no
public AttributedString bridge for TextAttribute, so concatenation is required.

## Screenshots

`shots/` — taken via `--selfie` self-capture:
`english_midfill.png` (mid-syllable fill + glow + wrap boundary),
`cjk_midfill.png`, `wrapped_midfill.png` (3 visual lines, reading-order fill),
`stress1.png` (12-line scene).
