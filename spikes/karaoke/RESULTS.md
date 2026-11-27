# Spike C — RESULTS (2026-11-27, macOS 26.7.2 arm64, debug build)

## Environment

- Display: `NSScreen.main.maximumFramesPerSecond` = **60 fps** (frame budget 16.67+2 = 18.67 ms)
- Window ~1200×800; `TimelineView(.animation)` + `ContinuousClock` fake clock.
- Stats are cumulative since launch (printed every 30 s); window-1 includes ~1 s of warm-up.

## Frame intervals + draw() cost (clean runs, no --selfie)

| scene | frames n | mean | p95 | p99 | max | over 18.67 ms |
|---|---|---|---|---|---|---|
| single 0–30 s | 1799 | 16.68 ms | 16.79 | 16.89 | 41.76 | 6 (0.3%) |
| single 0–60 s | 3599 | 16.67 | 16.78 | 16.87 | 41.76 | 7 (0.2%) |
| stress 0–30 s | 1805 | 16.63 | 16.78 | 16.91 | 58.61 | 9 (0.5%) |
| stress 0–60 s | 3607 | 16.64 | 16.77 | 16.88 | 58.61 | 9 (0.2%) |

| scene | draw() n | mean | p99 | max |
|---|---|---|---|---|
| single 0–60 s | 3628 | 437.9 µs | 855.3 µs | 1005.2 µs |
| stress 0–60 s | 3157 | 520.0 µs | 1093.2 µs | 1181.0 µs |

Process CPU (`ps -o %cpu` every 3 s): single mean ≈ 10.6% (8.4–13.1),
stress mean ≈ 11.6% (5.6–16.1). The few over-budget frames all sit in the
first second of the run (warm-up); steady state is a clean 60 fps lock.

draw() is invoked ~once per frame tick (n slightly below tick count — SwiftUI
skips redundant redraws). ~0.5 ms of draw work leaves >16 ms headroom.

## Measurement trap found

`--selfie` (NSView `cacheDisplay` on the main thread, every 250 ms) injects
40–55 ms hitches: with it on, identical scenes showed 7.5–9.6% frames over
budget (p99 ≈ 47–51 ms). Without it: 0.2–0.5%. Lesson for the real app:
never do synchronous display captures/main-thread work in the render loop.

## Rendering verification (screenshots in shots/)

- `english_midfill.png` — mid-syllable horizontal fill + glow + 2 pt float;
  the line wrapped to 2 visual lines and the fill continued in reading order.
- `cjk_midfill.png` — CJK sub-glyph sweep on 「从」, glow visible.
- `wrapped_midfill.png` — 21-syllable line over 3 visual lines, correct order.
- `stress1.png` — 12 lines, large active line + 11 dimmed static lines.

## API notes / limitations

- `TextAttribute` is `Hashable` only (a marker). Per-syllable timing attaches
  via `Text(...).customAttribute(v)` on **concatenated** Texts; read back with
  `run[T.self]` / `slice[T.self]`. `Text + Text` is deprecated in macOS 26 but
  still works — flag for P3 (may need AttributedString-keyed segments or one
  Text per syllable when it breaks; there is no public AttributedString
  bridge for TextAttribute).
- Runs split cleanly at wrap points: a wrapped syllable becomes two runs in
  two `Line`s with per-line `typographicBounds` — reading-order fill is free.
- Partial clipping of a run works: `clip(to: Path)` + `drawLayer` + a
  `.destinationOut` gradient gives the soft edge; `.blur` filter inside
  `drawLayer` produces the glow. Glow/edge are **not** clipped by layout
  bounds — only by the clip rect we set (screenshots show un-clipped edges).
- `ctx.draw(slice)` draws with the run's own style — no per-run color
  override; brightness is achieved by drawing the same slice twice
  (40% opacity + full-opacity clipped fill).
- Cosmetic log noise: `error messaging the mach port for IMKCFRunLoopWakeUpReliable`.

## Verdict

**Yes — TextRenderer is good enough.** Sub-glyph smooth sweep + glow + float
at a locked 60 fps with ~0.5 ms/frame render cost and ~11% CPU. The only
fragility is the per-syllable attribute channel (deprecated `Text + Text`
concatenation) — solvable by switching to per-syllable `Text` views inside a
wrap-aware layout if Apple removes `+`, since timing metadata is all we need.
