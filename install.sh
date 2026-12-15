#!/bin/bash
# Run from any working directory. No sudo, global npm packages, or shell profile edits.
set -euo pipefail
root="$(cd -P -- "$(dirname -- "$0")" && pwd)"
runner="$root/plugins/skydive/run.sh"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Run this installer on the Mac where you use Skydive." >&2
  exit 1
fi
cli="$(command -v codex || true)"
if [[ -z "$cli" ]]; then
  for app in /Applications/{Codex,ChatGPT}.app "$HOME"/Applications/{Codex,ChatGPT}.app; do
    if [[ -x "$app/Contents/Resources/codex" ]]; then
      cli="$app/Contents/Resources/codex"
      break
    fi
  done
fi
if [[ -z "$cli" ]] || ! "$cli" plugin add --help >/dev/null 2>&1; then
  echo "A local Codex CLI with plugin support is required. Other MCP clients can run /bin/bash \"$runner\" directly." >&2
  exit 1
fi
/bin/bash "$runner" --version
"$cli" plugin marketplace add "$root"
"$cli" plugin add skydive@skydive-first
echo "Skydive First installed. Start a new local Codex chat to load it."
echo "Finish Skydive setup in ChatGPT once. Allow any required macOS permissions for the host running the plugin."
