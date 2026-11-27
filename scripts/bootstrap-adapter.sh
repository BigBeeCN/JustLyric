#!/bin/zsh
# Bootstrap ungive/mediaremote-adapter v0.8.0 into Vendor/mediaremote-adapter/.
# Idempotent: skips clone if the commit is already checked out, reuses build.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VENDOR="$ROOT/Vendor/mediaremote-adapter"
SRC="$VENDOR/src"
BUILD="$VENDOR/build"
COMMIT="65714990277cb4d0415ebaf7fff6be3229362b28"   # v0.8.0

if ! command -v cmake >/dev/null 2>&1; then
    echo "error: cmake not found — brew install cmake" >&2
    exit 1
fi

if [ ! -d "$SRC/.git" ]; then
    mkdir -p "$VENDOR"
    git clone https://github.com/ungive/mediaremote-adapter "$SRC"
fi
cd "$SRC"
git fetch --quiet origin "$COMMIT" 2>/dev/null || true
git checkout --quiet "$COMMIT"

if [ ! -f "$BUILD/MediaRemoteAdapter.framework/MediaRemoteAdapter" ]; then
    cmake -S "$SRC" -B "$BUILD"
    cmake --build "$BUILD"
fi

echo "adapter ready: $BUILD/MediaRemoteAdapter.framework"
