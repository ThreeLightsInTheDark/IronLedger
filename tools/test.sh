#!/usr/bin/env bash
# Runs the offline tests (tests/test_*.lua) with LuaJIT. Pass file names to run only those.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if command -v luajit >/dev/null; then LJ=(luajit); else LJ=(flatpak-spawn --host luajit); fi
if [[ $# -gt 0 ]]; then FILES=("$@"); else FILES=(tests/test_*.lua); fi
exec "${LJ[@]}" tests/run.lua "${FILES[@]}"
