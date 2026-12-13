#!/usr/bin/env bash
# Compiles the platform-independent chess + speech-parsing code with the tests
# and runs them. Works on macOS (Xcode toolchain) and Linux (swift.org toolchain).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${TMPDIR:-/tmp}/blindchess_tests"
SWIFTC="${SWIFTC:-swiftc}"
"$SWIFTC" -O -o "$OUT" \
  "$ROOT/Chess/ChessMoveValidator.swift" \
  "$ROOT/Chess/MoveResolver.swift" \
  "$ROOT/Speech/ChessMoveParser.swift" \
  "$ROOT/Tests/TestSupport.swift" \
  "$ROOT"/Tests/Cases*.swift \
  "$ROOT/Tests/main.swift" 2>&1 | grep -v "warning:" || true
"$OUT" "$@"
