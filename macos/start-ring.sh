#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$SCRIPT_DIR/ring.swift"
BIN="$SCRIPT_DIR/agy-ring"

if [[ ! -x "$BIN" || "$SRC" -nt "$BIN" ]]; then
    if ! command -v swiftc >/dev/null 2>&1; then
        echo "swiftc not found. Run: xcode-select --install" >&2
        exit 1
    fi
    echo "Compiling $SRC -> $BIN ..."
    swiftc -O -framework Cocoa -framework Carbon "$SRC" -o "$BIN"
fi

nohup "$BIN" >/dev/null 2>&1 &
disown
echo "Started agy-ring (PID $!)"
