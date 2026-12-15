"""Attended live test. No account credentials, screenshots or desktop recordings."""
import json
import secrets
import select
import subprocess
import sys
import time
from contextlib import contextmanager


class CheckError(Exception):
    pass


def call(runner, task=None):
    """One short-lived MCP connection. Wait for process exit before returning."""
    name = "skydive_status" if task is None else "skydive_task"
    messages = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-11-25", "capabilities": {},
            "clientInfo": {"name": "skydive-live-check", "version": "1"},
        }},
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {
            "name": name, "arguments": {} if task is None else {"task": task},
        }},
    ]
    proc = subprocess.run(
        ["/bin/bash", runner], input="".join(json.dumps(m) + "\n" for m in messages),
        text=True, stdout=subprocess.PIPE, timeout=30, check=True,
    )
    replies = [json.loads(line) for line in proc.stdout.splitlines()]
    if [r.get("id") for r in replies] != [1, 2] or "error" in replies[0]:
        raise CheckError("Unexpected MCP response. Check Skydive before retrying.")
    result = replies[1].get("result", {})
    blocks = result.get("content", [])
    if not blocks or blocks[0].get("type") != "text":
        raise CheckError("No tool result. Check Skydive before retrying.")
    text = blocks[0]["text"]
    if result.get("isError"):
        raise CheckError(text)
    return text


def read_event(proc, seconds):
    if not select.select([proc.stdout], [], [], seconds)[0]:
        raise CheckError("No matching action in time. Skydive may still be working.")
    line = proc.stdout.readline().decode("utf-8").strip()
    if not line:
        raise CheckError("The test window closed before the check completed.")
    return line


@contextmanager
def window(binary, stage, code):
    proc = subprocess.Popen([binary, stage, code], stdout=subprocess.PIPE, bufsize=0)
    try:
        ready = read_event(proc, 10).split()
        if len(ready) != 2 or ready[0] != "READY" or not ready[1].isdigit():
            raise CheckError("The check window did not initialize.")
        yield proc, int(ready[1])
    finally:
        # The child is the disposable check window, never the Skydive app.
        if proc.poll() is None:
            proc.terminate()
        try:
            proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        proc.stdout.close()


def verify_click(proc, code, seconds):
    if read_event(proc, seconds) != "CLICKED " + code or proc.wait(timeout=3) != 0:
        raise CheckError("The expected test button was not activated.")


def wait_for_idle(runner):
    deadline = time.monotonic() + 45
    while True:
        try:
            call(runner)
            return
        except CheckError as error:
            if not str(error).startswith("Skydive is busy") or time.monotonic() >= deadline:
                raise
            time.sleep(0.5)


def check(binary, runner):
    print("Keep the test window visible. Do not press the buttons yourself.", flush=True)
    call(runner)  # Require an already open, idle instance. Never take over a draft.
    first, second = map(str, secrets.SystemRandom().sample(range(1000, 10000), 2))
    with window(binary, "plugin", first) as (target, original_pid):
        message = call(runner, "In the visible Skydive Check window click only the button "
                       "labeled 'Verify " + first + "' once, then stop. Do nothing else.")
        if not message.startswith("Skydive started"):
            raise CheckError("Skydive did not acknowledge the task. No retry attempted.")
        verify_click(target, first, 60)
    wait_for_idle(runner)
    print("PASS 1/2. Plugin handoff, matching button and return to idle.", flush=True)
    # All test MCP processes have now exited. No plugin calls in the manual leg.
    with window(binary, "manual", second) as (target, pid):
        if pid != original_pid:
            raise CheckError("Skydive restarted between checks.")
        print("Ask Skydive directly by voice or text to click Verify " + second +
              " in Skydive Check once, then stop.", flush=True)
        verify_click(target, second, 120)
    print("PASS 2/2. Ordinary Skydive activity and matching button in the same app session.")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("Use ./test-live.sh from the project root.")
    try:
        check(*sys.argv[1:])
    except (CheckError, subprocess.SubprocessError, ValueError, OSError, KeyboardInterrupt) as error:
        sys.exit("Live check incomplete. " + str(error) +
                 "\nInspect Skydive before retrying. Use Stop Skydive if it is still working.")
