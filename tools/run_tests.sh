#!/usr/bin/env bash
set -euo pipefail
APP="$(cd "$(dirname "$0")/.." && pwd)"
G="${GODOT:-godot}"
"$G" --headless --path "$APP/game" --import >/dev/null 2>&1 || true
"$G" --headless --path "$APP/game" --script res://tests/smoke_check.gd
