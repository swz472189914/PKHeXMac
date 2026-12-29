#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
HELPER="$ROOT/dist/PKHeX for Mac.app/Contents/Helpers/PKHeXMac.Bridge"
if [ ! -x "$HELPER" ]; then
    echo "Run bash scripts/build.sh first." >&2
    exit 1
fi
export TMPDIR="$ROOT/.build/"
"$HELPER" --self-test
PKHEX_BRIDGE_EXECUTABLE="$HELPER" swift test
