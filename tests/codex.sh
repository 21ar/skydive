#!/bin/bash
# Integration test on a clean runner. No account, model calls or desktop access.
set -euo pipefail
cd -P -- "$(dirname -- "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
export HOME="$work/home"
export CODEX_HOME="$HOME/.codex"
mkdir -p "$CODEX_HOME" "$work/bin"
case "$(uname -m)" in
  arm64) target=aarch64-apple-darwin; digest=3e43ec65bf306ff632639c68dda3be8569abae488898e5ac32fd33ddaf0338f1 ;;
  x86_64) target=x86_64-apple-darwin; digest=9e1e400b020b294c79b3b4ea9a29a7c55a87c7ad6a8d242cbda2ecb9a51a139d ;;
  *) exit 1 ;;
esac
(
  cd "$work/bin"
  curl -fsSL --retry 2 -o codex.tar.gz "https://github.com/openai/codex/releases/download/rust-v0.177.4/codex-$target.tar.gz"
  printf '%s  codex.tar.gz\n' "$digest" | shasum -a 256 -c -
  tar -xzf codex.tar.gz
  mv "codex-$target" codex
)
export PATH="$work/bin:$PATH"
codex --version
bash install.sh
codex plugin list --marketplace skydive-first --json > "$work/list.json"
python3 - "$work/list.json" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    installed = json.load(f)["installed"]
assert len(installed) == 1, installed
item = installed[0]
assert item["name"] == "skydive" and item["enabled"], item
print("Codex lists Skydive as installed and enabled.")
PY
python3 tests/discovery.py "$work/ordinary-chat"
codex plugin remove skydive@skydive-first
codex plugin marketplace remove skydive-first
