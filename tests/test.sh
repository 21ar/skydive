#!/bin/bash
set -euo pipefail
cd -P -- "$(dirname -- "$0")/.."
plugin=plugins/skydive
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
for script in install.sh test-live.sh "$plugin/run.sh" tests/test.sh; do /bin/bash -n "$script"; done
for file in .agents/plugins/marketplace.json "$plugin"/{plugin.json,mcp.json,.mcp.json,.codex-plugin/plugin.json}; do
  /usr/bin/python3 -m json.tool "$file" >/dev/null
done
xcrun swiftc -swift-version 5 -D TESTING "$plugin/src/main.swift" "$plugin/src/Composer.swift" \
  "$plugin/src/Desktop.swift" tests/Tests.swift tests/ComposerTests.swift -o "$tmp/tests"
"$tmp/tests"
# Build the attended check but test its orchestration only with inert fixtures.
xcrun swiftc -swift-version 5 tests/LiveWindow.swift -o "$tmp/SkydiveCheck"
/usr/bin/python3 -B tests/test_live.py
# Exercise the real binary and both launches without invoking its desktop tools.
export HOME="$tmp/test home"
mkdir -p "$HOME" "$tmp/bin"
cat > "$tmp/bin/codex" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >> "$HOME/cli.log"
FAKE
chmod +x "$tmp/bin/codex"
export PATH="$tmp/bin:$PATH"
bash install.sh
bash install.sh
test "$(grep -Fxc 'plugin add skydive@skydive-first' "$HOME/cli.log")" = 2
test "$(grep -Fxc "plugin marketplace add $PWD" "$HOME/cli.log")" = 2
test "$(find "$HOME/Library/Caches/io.github.21ar.skydive" -type f -name 'skydive-*' | wc -l | tr -d ' ')" = 1
bash "$plugin/run.sh" <<'JSON' > "$tmp/output"
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}
{"jsonrpc":"2.0","method":"notifications/initialized"}
{"jsonrpc":"2.0","id":2,"method":"tools/list"}
{"jsonrpc":"2.0","id":3,"method":"ping"}
JSON
test "$(wc -l < "$tmp/output" | tr -d ' ')" = 3
grep -q 'skydive_task' "$tmp/output"
grep -q 'skydive_status' "$tmp/output"
echo "macOS build, installer, warm start and stdio checks passed."
