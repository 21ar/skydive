"""Check tool and skill discovery from outside the repository, without a model call."""
import json
import os
import signal
import subprocess
import sys
from pathlib import Path


def send(server, message):
    server.stdin.write(json.dumps(message) + "\n")
    server.stdin.flush()


def request(server, number, method, params):
    send(server, {"id": number, "method": method, "params": params})
    for line in server.stdout:
        message = json.loads(line)
        if message.get("id") == number and "method" not in message:
            if "error" in message:
                raise RuntimeError(message["error"])
            return message["result"]
    raise RuntimeError("Codex stopped before replying to " + method)


def timeout(*_):
    raise TimeoutError("Codex discovery timed out")


def main():
    client_dir = Path(sys.argv[1]).resolve()
    client_dir.mkdir(exist_ok=True)
    signal.signal(signal.SIGALRM, timeout)
    signal.alarm(60)
    with subprocess.Popen(
        ["codex", "app-server"], cwd=client_dir, text=True,
        stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        env={**os.environ, "RUST_LOG": "error"},
    ) as server:
        try:
            request(server, 1, "initialize", {
                "clientInfo": {"name": "skydive_test", "version": "1.0"},
                "capabilities": {"experimentalApi": True},
            })
            send(server, {"method": "initialized", "params": {}})
            servers = request(server, 2, "mcpServerStatus/list", {})["data"]
            desktop = [s for s in servers if "skydive" in s["name"]]
            assert len(desktop) == 1, [s["name"] for s in servers]
            entry = desktop[0]
            assert entry.get("toolsError") is None, entry["toolsError"]
            assert set(entry["tools"]) == {"skydive_task", "skydive_status"}, entry["tools"]
            print("Codex discovered both tools through the installed stdio server.")
            entries = request(server, 3, "skills/list", {
                "cwds": [str(client_dir)], "forceReload": True,
            })["data"]
            names = [s["name"] for e in entries for s in e["skills"] if s["enabled"]]
            assert any(s.split(":")[-1] == "skydive-first" for s in names), names
            print("Codex discovered the enabled desktop skill in an unrelated directory.")
        finally:
            server.terminate()
            try:
                server.wait(timeout=5)
            except subprocess.TimeoutExpired:
                server.kill()
            signal.alarm(0)


if __name__ == "__main__":
    main()
