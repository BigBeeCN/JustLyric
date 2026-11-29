#!/bin/zsh
# Build any git ref (tag/commit/branch) into dist/JustLyric-<ref>.app without
# touching the working tree: temporary worktree + its own DerivedData.
# Usage: scripts/build-version.sh p3a [Debug|Release]   (default Release; list tags: git tag -n1)
set -euo pipefail
REF="${1:?usage: scripts/build-version.sh <tag|commit> [Debug|Release]}"
CONFIG="${2:-Release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WT="$(mktemp -d /tmp/jl-build-XXXXXX)"
NAME="${REF//\//-}"
cleanup() { git -C "$ROOT" worktree remove --force "$WT" >/dev/null 2>&1 || true; rm -rf "$WT"; }
trap cleanup EXIT

git -C "$ROOT" worktree add --detach "$WT" "$REF" >/dev/null
# The adapter is gitignored — reuse the main checkout's build (bootstrap once).
[ -d "$ROOT/Vendor/mediaremote-adapter/build" ] || "$ROOT/scripts/bootstrap-adapter.sh"
mkdir -p "$WT/Vendor"
ln -s "$ROOT/Vendor/mediaremote-adapter" "$WT/Vendor/mediaremote-adapter"

cd "$WT"
xcodegen generate >/dev/null
xcodebuild -project JustLyric.xcodeproj -scheme JustLyric -configuration "$CONFIG" \
  -derivedDataPath "$WT/.dd" build | grep -E "error:|BUILD" || true
APP="$WT/.dd/Build/Products/$CONFIG/JustLyric.app"
[ -d "$APP" ] || { echo "build failed for $REF" >&2; exit 1; }
mkdir -p "$ROOT/dist"
rm -rf "$ROOT/dist/JustLyric-$NAME.app"
ditto "$APP" "$ROOT/dist/JustLyric-$NAME.app"
echo "built: dist/JustLyric-$NAME.app ($(git -C "$ROOT" rev-parse --short "$REF^{commit}"))"
