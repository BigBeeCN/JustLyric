#!/bin/zsh
# Spike A: mediaremote-adapter runner.
# Usage:
#   ./run.sh stream [--no-artwork] [extra args...]   raw JSONL stream to stdout
#   ./run.sh get     [--no-artwork] [extra args...]  one-shot now playing JSON
#   ./run.sh test                                    adapter self-test
#   ./run.sh observe [args...]                       1s ticker view (swift run)
set -e
cd "$(dirname "$0")"

VENDOR_DIR="$(pwd)/vendor"
FRAMEWORK="$(realpath "$VENDOR_DIR/build/MediaRemoteAdapter.framework")"
TESTCLIENT="$(realpath "$VENDOR_DIR/build/MediaRemoteAdapterTestClient")"
SCRIPT="$VENDOR_DIR/bin/mediaremote-adapter.pl"

cmd="${1:-}"
shift || true

case "$cmd" in
  stream|get)
    exec /usr/bin/perl "$SCRIPT" "$FRAMEWORK" "$TESTCLIENT" "$cmd" "$@"
    ;;
  test)
    exec /usr/bin/perl "$SCRIPT" "$FRAMEWORK" "$TESTCLIENT" test
    ;;
  observe)
    exec swift run mrstream "$@"
    ;;
  *)
    echo "usage: $0 {stream|get|test|observe} [args]" >&2
    exit 2
    ;;
esac
