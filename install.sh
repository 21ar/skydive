#!/bin/bash
# Run from any working directory. No sudo, global npm packages, or shell profile edits.
set -euo pipefail
root="$(cd -P -- "$(dirname -- "$0")" && pwd)"
runner="$root/plugins/skydive/run.sh"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Run this installer on the Mac where you use Skydive." >&2
  exit 1
fi
if ! command -v codex >/dev/null || ! codex plugin add --help >/dev/null 2>&1; then
  echo "A local Codex CLI with plugin support is required. Other MCP clients can run /bin/bash \"$runner\" directly." >&2
  exit 1
fi
/bin/bash "$runner" --version
codex plugin marketplace add "$root"
codex plugin add skydive@skydive-first
echo "Skydive First installed. Start a new local Codex chat to load it."
echo "Open Skydive in ChatGPT on this Mac. Approve any required macOS permissions in the actual host."
