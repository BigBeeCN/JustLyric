# Spike A — RESULTS (2026-11-27, macOS 26.7.2 arm64)

## Vendor

- Repo: https://github.com/ungive/mediaremote-adapter
- Tag: **v0.8.0** (tagged 2026-11-20; latest tag v0.9.0 from 2026-11-23 was <7d old, skipped)
- Commit: `65714990277cb4d0415ebaf7fff6be3229362b28`
- License: BSD-3-Clause
- Build: `cmake .. && cmake --build .` with cmake 4.5.1 (Homebrew) — builds
  `MediaRemoteAdapter.framework` + `MediaRemoteAdapterTestClient` (x86_64+arm64),
  ad-hoc signed. `./run.sh test` → exit 0 on this machine.

## Stream format (verified)

`/usr/bin/perl vendor/bin/mediaremote-adapter.pl <framework> stream` emits one
JSON object per line: `{"type":"data","diff":<bool>,"payload":{...}}`.
First payload is `diff=false` (full state); later ones are diffs — keys with
`null` values must be deleted when merging.

Field names/types observed (see logs/):
`bundleIdentifier` str, `parentApplicationBundleIdentifier` str?,
`processIdentifier` int, `title`/`artist`/`album` str, `duration` float s,
`elapsedTime` float s, `timestamp` ISO8601 UTC **whole seconds**
(e.g. `2026-11-27T07:02:56Z`), `playing` bool, `playbackRate` float (=1 for
Spotify), `artworkData` base64 str, `artworkMimeType` (`image/jpeg`),
`mediaType`, `trackNumber`, `contentItemIdentifier`, `uniqueIdentifier`, plus
capability flags (`prohibitsSkip`, `shuffleMode`, ...).
`elapsedTimeNow` only via `get --now`. Artwork observed: 122,756 B JPEG on
Spotify (arrives in a later diff, not the first payload).

Important: the stream does **not** push periodic position updates during
continuous playback — `elapsedTime`/`timestamp` anchors stay fixed for 90+s
stretches; updates fire on state changes (play/pause/seek/track). Extrapolation
is mandatory.

## Accuracy vs Spotify AppleScript `player position`

120 s bench, Spotify frontmost (first run logs/bench1.out showed AS position
frozen for ~90 s and was treated as unusable ground truth — **later corrected**:
see the --micros section below, the freeze was not a backgrounding effect and
did not reproduce).

`computedPosition = elapsedTime + (now − timestamp) × playbackRate`

| metric | extrapolated | naive `elapsedTime` |
|---|---|---|
| jitter within one anchor (std) | **1.4–1.5 ms** | — |
| per-anchor bias vs AS position | −1.02 s … +0.69 s | −108 s … −176 s, drifts −1 s/s |
| longest steady segments | seg0 N=69 mean −892.5 ms σ1.4; seg4 N=33 mean −1015.3 ms σ1.4 | — |
| AppleScript RTT | mean 27.1 ms, max 155 ms (N=119) | same |

Full summary line of run: `extrapolated mean=530.0 std=14003.5 max|d|=152560.9`
(misleading — includes one track-transition sample t=73 where AS had switched
songs 1 s before the stream; `naive mean=−86575 std=68755 max 175980`).
CSV: logs/bench2.csv, raw log: logs/bench2.out.

Interpretation: within an anchor the extrapolated position is essentially
noise-free (σ≈1.4 ms, advances at exactly rate×1.0). Each anchor refresh lands
with a constant per-anchor offset of roughly ±1 s. ~~Consistent with
`timestamp` being quantized to whole seconds~~ — **disproven by the --micros
rework below**: the timestamp is precise but does not faithfully mark when
`elapsedTime` was captured. For karaoke: extrapolate (never read elapsedTime
directly), treat each anchor's absolute offset as unreliable (calibrate or
tolerate ~±1–2 s, worse around track edges).

## --micros rework (bench3, 2026-11-27 second pass)

The adapter's `--micros` flag replaces `duration`/`elapsedTime`/`timestamp`
with `durationMicros`/`elapsedTimeMicros`/`timestampEpochMicros` (epoch µs).
Verified in `get` output. If the ~±1 s bias were caused by whole-second
ISO8601 truncation, per-anchor bias should collapse to ≈0. **It does not.**

120 s bench (`mrstream bench --seconds 120 --csv logs/bench3.csv`, Spotify
frontmost, anchors forced at ~40 s pause+resume, ~67 s seek→60, ~102 s next
track, ~116 s previous track). Transition samples where AS and the stream
disagree about *which track* is playing are excluded (|dE|>10 s).

| anchor | context | N | bias mean | σ | notes |
|---|---|---|---|---|---|
| …425141850 | initial "Bad Habits" | 39 | **−1369.0 ms** | 1.2 | constant |
| …60151792 | pause emit | 1 | +377.7 | — | transient |
| …61247465 | resume emit | 1 | **−8.3** | — | near-perfect, age 273 ms |
| …62038097 | post-resume | 23 | **−798.8** | 1.6 | constant |
| …591265828 | post-seek(60) | 26 | −1705 → −1960 | — | **drifts −9.4 ms/s**, AS position ran ~1 % fast for ~28 s |
| …620847011 | post-next-track | 13 | **−1173.6** | 0.7 | constant |

Overall steady-state (|dE|<10 s, age≥1.5 s): N=101, mean −1325.8 ms, σ 384 ms,
max|d| 1960 ms. AppleScript RTT mean 23.9 ms, max 130.4 ms (N=120).
CSV: logs/bench3.csv, log: logs/bench3.out.

**Corrected interpretation.** The per-anchor bias is *not* timestamp
quantization — precise epoch-µs timestamps show the same −0.8…−2.0 s offsets.
The `(elapsedTime, timestamp)` pair is internally mis-aligned by a per-anchor
amount, i.e. `timestamp` does not reliably mark the instant `elapsedTime` was
captured. Direct evidence: after `previous track`, the stream serves
`elapsedTimeMicros: 0` **pinned to the stale previous anchor's timestamp**
(`timestampEpochMicros` identical to the pre-change anchor) while AS reports
position 14.1 s — extrapolation from the stale timestamp produced a constant
**+14 s** error during the poll run (logs/background.out). No new diff was
emitted at all for a same-track restart (unchanged dict → no diff).

So per-anchor bias ranges from −8 ms (best, post-resume) to +14 s (worst,
stale-pair after track edge). Within an anchor, jitter is still σ≈1–2 ms —
the stream is *self-consistent* but not *absolutely aligned*. A karaōke app
should extrapolate for smoothness but treat the absolute position as
approximate, especially across track boundaries; anchor-side sanity checks
(elapsed=0 + unchanged timestamp ⇒ ignore timestamp, treat as fresh anchor)
are cheap to add.

**Post-seek anomaly**: after `set player position to 60`, AS `player position`
advanced ~+9.4 ms/s faster than wall clock for ~28 s (extrap uses rate=1.0,
so the drift is on the AS/Spotify side). One-off observation — flag for P4.

## Anchor rule eval (bench4, --micros --no-diff, 2026-11-27 third pass)

Raw payload log `logs/bench4_payloads.log` (recv ISO time, elapsed µs, ts µs,
rate, playing, title), bench `logs/bench4.csv`. Full payloads every emit — no
diff-merge ambiguity.

**Does a payload carry unchanged elapsedTimeMicros with a later timestamp?**
- Pause→resume chain: **YES, once** — emit #2 `elapsed=85020000` re-stamps the
  same elapsed at ts +1.23 s later, *while playing=false* (pause emit rebadge).
  The post-resume emit (#4) instead has elapsed **changed** (+255 ms) with ts
  +1.17 s — a fresh mis-paired anchor, not a rebadge (its bias is −543 ms).
- Initial-track anchor: **no rebadge** (single emit).
- Post-next-track: **no rebadge**; elapsed=0 arrived with a **fresh** ts this
  time (contrast bench3's stale-pinned ts, where *no emit at all* arrived).
- bench3 resume chain (reconstructed from CSV naive col): **YES, while
  playing** — `elapsed=225.776` unchanged across `…61247465`→`…62038097`, ts
  +790.6 ms → measured bias jump −8.3 → −800 ms. The lead's hypothesis is
  confirmed for that case.

**Rule eval** (keep current anchor when a payload repeats elapsed ±1 ms with
a later ts while playing&rate>0; accept on elapsed change or paused→playing):

| data | steady N | mean | σ | max\|d\| |
|---|---|---|---|---|
| bench3 without rule | 101 | −1325.8 ms | 382.5 | 1959.7 |
| bench3 **with rule** | 101 | **−1145.7 ms** | 667.8 | 1959.7 |
| bench4 without rule | 105 | −1027.8 | 1024.9 | 2163.6 |
| bench4 with rule | 105 | identical — rule rejected **no** payload | | |

Per-anchor under the rule (bench3): rebadge segment …62038097 merges into
anchor …61247465 → bias **−8.1 ms σ1.6** (was −798.8). Remaining anchors the
rule cannot touch: initial −1342.9, post-seek −1842.4 (drifting −9.4 ms/s),
post-next-track −1173.6. Cross-anchor σ rises precisely *because* the fixed
segment now sits far from the other misaligned anchors — within-anchor σ
stays ~1–2 ms.

bench4 per-anchor (unchanged by the rule): initial **−2122**, post-resume
**−543**, post-seek **+201** (steady this time — bench3's −9.4 ms/s drift did
not repeat), next-track **−2110 drifting −8 ms/s**, late correction emit
(+9.4 s after track change) **−125**, prev-track **+194**.

**What remains after the rule:**
- Rebadges are only one mis-pairing mode. Post-resume (elapsed changed −543 ms)
  and post-seek (+201 ms steady in bench4, −9.4 ms/s drift in bench3 — varies
  run to run) each carry their own bias; the elapsed=0-stale-ts case can leave
  the merged dict with no new anchor at all (bench3's +14 s).
- Best-aligned anchors observed: bench3 resume emit (−8 ms), bench4's late
  post-track-change emit (−125 ms). Spotify appears to write a *better*
  (elapsed, ts) pair ~9 s after a track change than at the boundary.
- Residual per-anchor bias −2.1 s…+0.2 s is unobservable from the stream
  alone → P1 needs calibration (e.g. AS poll while available, or lyric-level
  sanity) and must tolerate ±2 s around track edges. Cheap guards worth
  keeping: the rebadge rule; `elapsed=0` + unchanged/older ts ⇒ use recv
  time as ts.

**"AS position freezes when backgrounded" — corrected.** Re-test
(`mrstream poll --seconds 20`, Finder frontmost, Spotify playing,
logs/background.out): `player position` advanced normally at ~1.0 s/s for all
20 s with RTT ~24 ms. The bench1 freeze was **not reproduced** — likely an
artifact of that run (transient AS failure or actual pause), not a background
restriction. Spotify does NOT need to be frontmost for AS position queries.

Also observed during poll: `playing` diffs arrive ~1 s late (poll t=0 still
showed `playing=false` mid-transition); `elapsedTimeNow` field exists in the
API surface (`elapsedTimeNowMicros`) but was never emitted by Spotify here.

## Update latency (events mode, logs/events1.log)

| action | command issued → stream update |
|---|---|
| pause | ~0.93 s |
| resume | ~1.06 s |
| seek to 60 s | ~0.01–0.04 s (arrived 07:02:56.308, echo at 56.3) |
| track change | ≤1 s (bench: new track visible by next 1 s sample) |
| artwork | arrives in later diff, ~1–2 s after track change |

Each state-change update is followed ~1.2 s later by a second diff carrying
`playbackRate`+`timestamp`. `contentItemIdentifier` changes on every diff for
Spotify — do not use it as a stable track key.

## Players verified

- **Spotify (com.spotify.client): YES** — full metadata, artwork, seek/pause/
  resume/track-change events all delivered.
- **NetEase Music (com.netease.163music): needs user** — installed but not
  running; `get --bundle-id=…` returns `[]`.
- **Browser (Google Chrome): needs user** — running but nothing playing;
  `get --bundle-id=com.google.Chrome` returns `[]`.
