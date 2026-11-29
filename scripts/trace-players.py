#!/usr/bin/env python3
"""Player-arbitration trace: records, with wall-clock ms timestamps,
  mr    every MediaRemote now-playing emit (full payloads, --no-diff)
  as    Spotify desktop AppleScript state/position/track, 1 Hz (only while running)
  sp_mr Spotify desktop's own MR entry (get --bundle-id), every 2 s
Usage: scripts/trace-players.py SECONDS OUT.jsonl   (needs scripts/bootstrap-adapter.sh)"""
import json, os, subprocess, sys, threading, time

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
v = os.path.join(root, "Vendor/mediaremote-adapter")
pl, fw = os.path.join(v, "src/bin/mediaremote-adapter.pl"), os.path.join(v, "build/MediaRemoteAdapter.framework")
seconds, out = float(sys.argv[1]), open(sys.argv[2], "w", buffering=1)
lock = threading.Lock()
KEYS = ["bundleIdentifier", "parentApplicationBundleIdentifier", "title", "artist", "playing",
        "playbackRate", "elapsedTimeMicros", "timestampEpochMicros", "durationMicros"]

def emit(kind, data):
    with lock:
        out.write(json.dumps({"t": round(time.time(), 3), "kind": kind, **data}, ensure_ascii=False) + "\n")

def slim(p): return {k: p.get(k) for k in KEYS}

def stream():
    proc = subprocess.Popen(["/usr/bin/perl", pl, fw, "stream", "--micros", "--no-artwork", "--no-diff"],
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    for line in proc.stdout:
        try: emit("mr", slim(json.loads(line).get("payload") or {}))
        except ValueError: emit("mr_raw", {"line": line.strip()[:300]})
    return proc

JXA = ('var s=Application("Spotify"); if(!s.running()){"notRunning"} else {var t=s.currentTrack;'
       'JSON.stringify({state:s.playerState(),pos:s.playerPosition(),name:t.name(),artist:t.artist(),id:t.id()})}')

def spotify_running():
    return subprocess.run(["pgrep", "-x", "Spotify"], stdout=subprocess.DEVNULL).returncode == 0

threading.Thread(target=stream, daemon=True).start()
t_end, n = time.time() + seconds, 0
while time.time() < t_end:
    if spotify_running():
        r = subprocess.run(["/usr/bin/osascript", "-l", "JavaScript", "-e", JXA], capture_output=True, text=True)
        try: emit("as", json.loads(r.stdout))
        except ValueError: emit("as", {"raw": (r.stdout or r.stderr).strip()[:200]})
        if n % 2 == 0:
            r = subprocess.run(["/usr/bin/perl", pl, fw, "get", "--micros", "--no-artwork",
                                "--bundle-id=com.spotify.client"], capture_output=True, text=True)
            try: emit("sp_mr", {"entries": [slim(e) for e in json.loads(r.stdout)]})
            except ValueError: emit("sp_mr", {"raw": r.stdout.strip()[:200]})
    else:
        emit("as", {"state": "notRunning"})
    n += 1
    time.sleep(1)
subprocess.run(["pkill", "-f", "mediaremote-adapter.pl.*stream --micros --no-artwork --no-diff"])
