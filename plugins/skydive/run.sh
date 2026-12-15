#!/bin/bash
# Compile once per source revision. Keep stdout reserved for MCP messages.
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Skydive First requires a local Mac." >&2
  exit 1
fi
cd -P -- "$(dirname -- "$0")"
cache="$HOME/Library/Caches/io.github.21ar.skydive"
if [[ ! -e "$cache" && ! -L "$cache" ]]; then
  mkdir -p -m 700 "$cache"
fi
if [[ -L "$cache" || ! -d "$cache" || ! -O "$cache" || "$(stat -f %Lp "$cache")" != 700 ]]; then
  echo "Skydive requires a private cache directory owned by you with permissions 0700." >&2
  exit 1
fi
key="$(/usr/bin/shasum -a 256 src/main.swift src/Composer.swift src/Desktop.swift run.sh | /usr/bin/shasum -a 256 | cut -d ' ' -f 1)"
binary="$cache/skydive-$(uname -m)-$key"
if [[ ! -x "$binary" || -L "$binary" ]]; then
  if ! xcrun --find swiftc >/dev/null 2>&1; then
    echo "Install Apple's Command Line Tools with xcode-select --install, then try again." >&2
    exit 1
  fi
  build="$(mktemp -d "$cache/build.XXXXXXXX")"
  trap 'rm -rf -- "$build"' EXIT
  xcrun swiftc -swift-version 5 -O -whole-module-optimization src/main.swift src/Composer.swift src/Desktop.swift -o "$build/skydive" >&2
  mv -f "$build/skydive" "$binary"
  rmdir "$build"
  trap - EXIT
fi
exec "$binary" "$@"
