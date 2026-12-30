#!/usr/bin/env bash
# Records the README demo. Needs Docker.
set -euo pipefail
cd "$(dirname "$0")"
repo="$(cd .. && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
docker build -t futae-nvim-vhs .
docker run --rm -v "$repo:/repo:ro" -v "$out:/out" \
    -e FUTAE_DEMO_MARKER=/out/complete futae-nvim-vhs /repo/vhs/demo.tape
cp "$out/demo.gif" demo.gif
# VHS can exit successfully after a failed wait; init.lua writes this after its last check.
grep -Fx 'demo complete' "$out/complete"
