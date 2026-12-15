#!/bin/bash
# Explicit, interactive check. Never invoked by the installer or normal chat.
set -euo pipefail
cd -P -- "$(dirname -- "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Run this check on a Mac with Skydive open." >&2
  exit 1
fi
if [[ -n "${CI:-}" ]]; then
  echo "The live check needs an attended Mac. CI uses simulated controls." >&2
  exit 1
fi
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
bash plugins/skydive/run.sh --version
xcrun swiftc -swift-version 5 tests/LiveWindow.swift -o "$tmp/SkydiveCheck"
/usr/bin/python3 tests/live.py "$tmp/SkydiveCheck" "$PWD/plugins/skydive/run.sh"
