# Spike A — MediaRemote adapter (ungive/mediaremote-adapter)

Proves now-playing info (incl. timestamp/playbackRate/artwork) is readable on
macOS 26.7 for arbitrary players, and measures extrapolated-position accuracy
vs Spotify's AppleScript `player position`.

## Vendor (gitignored, not committed)

```
git clone https://github.com/ungive/mediaremote-adapter vendor
cd vendor && git checkout v0.8.0          # tag >=7 days old at clone time
mkdir build && cd build && cmake .. && cmake --build .
```

License: BSD-3-Clause (vendor/LICENSE). Requires `cmake` (`brew install cmake`).

## Commands

```
./run.sh test                       # adapter self-test (exit 0 = functional)
./run.sh stream [--no-artwork] [--micros]   # raw JSONL stream to stdout
./run.sh get [--no-artwork] [--micros]      # one-shot now-playing JSON
swift build
swift run mrstream observe          # 1/s summary: title artist bid playing rate
                                    # elapsed ts duration artBytes computedPos
                                    # (stream runs with --micros by default;
                                    #  --no-micros = legacy whole-second keys)
swift run mrstream events           # every stream update w/ wall+mono timestamps
swift run mrstream bench --seconds 120 --csv logs/bench.csv
                                    # 1/s samples vs Spotify AS player position,
                                    # per-anchor bias + steady-state stats
swift run mrstream bench --seconds 120 --csv logs/b.csv --no-diff \
    --payload-log logs/p.log        # full payloads (rules out diff-merging) +
                                    # per-emit log: recvTime elapsed ts rate play
swift run mrstream bench --seconds 120 --no-micros   # legacy timestamp path
swift run mrstream poll --seconds 20                 # 1/s AS pos vs micros-extrap
                                    # (backgrounded-player test)
```

`mrstream` must be run from this directory (it resolves `vendor/` relative to
cwd). AppleScript calls run on a single serial DispatchQueue (NSAppleScript is
not thread-safe — see AGENTS.md §5).

## Gotcha found

`FileHandle.read(upToCount: N)` blocks until N bytes or EOF on macOS 26 — use
`fh.availableData` in a loop for line streaming.
