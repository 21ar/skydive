"""Test the live checker without an account, application, or real input events."""
import contextlib
import io
import json
import subprocess
import unittest
from unittest.mock import patch

import live


class LiveCheckTests(unittest.TestCase):
    def run_check(self, *, second_pid=42, busy=False, uncertain=False, miss=False):
        events = []
        self.events = events

        def send(runner, task=None):
            self.assertEqual(runner, "local")
            if task is None:
                events.append("status")
                if busy:
                    raise live.CheckError("Existing draft")
                return "Skydive is idle."
            events.append("send")
            self.assertIn("'Verify 4173'", task)
            if uncertain:
                raise live.CheckError("Unconfirmed")
            return "Skydive started the task."

        @contextlib.contextmanager
        def window(binary, stage, code):
            self.assertEqual(binary, "window")
            events.append(stage)
            yield stage, 42 if stage == "plugin" else second_pid

        def click(stage, code, seconds):
            self.assertEqual(code, "4173" if stage == "plugin" else "9362")
            if miss:
                raise live.CheckError("No observed click")
            events.append("clicked")

        with patch.object(live, "call", send), patch.object(live, "window", window), \
                patch.object(live, "verify_click", click), \
                patch("live.secrets.SystemRandom.sample", return_value=[4173, 9362]), \
                contextlib.redirect_stdout(io.StringIO()):
            live.check("window", "local")

    def test_both_legs_and_no_plugin_during_manual_use(self):
        self.run_check()
        self.assertEqual(self.events, ["status", "plugin", "send", "clicked", "status", "manual", "clicked"])

    def test_busy_app_or_draft_blocks_action(self):
        with self.assertRaises(live.CheckError):
            self.run_check(busy=True)
        self.assertEqual(self.events, ["status"])

    def test_unconfirmed_never_retried(self):
        with self.assertRaises(live.CheckError):
            self.run_check(uncertain=True)
        self.assertEqual(self.events, ["status", "plugin", "send"])

    def test_submission_alone_cannot_pass(self):
        with self.assertRaises(live.CheckError):
            self.run_check(miss=True)
        self.assertNotIn("manual", self.events)

    def test_restarted_app_fails(self):
        with self.assertRaisesRegex(live.CheckError, "restarted"):
            self.run_check(second_pid=93)

    def test_mcp_fields_and_busy_error(self):
        response = {"id": 2, "result": {"isError": True, "content": [{"type": "text", "text": "busy"}]}}
        output = '{"id":1,"result":{}}\n' + json.dumps(response)
        with patch("live.subprocess.run", return_value=subprocess.CompletedProcess([], 0, output)) as run:
            with self.assertRaisesRegex(live.CheckError, "busy"):
                live.call("local", "one request")
            requests = [json.loads(line) for line in run.call_args.kwargs["input"].splitlines()]
            self.assertEqual(requests[-1]["params"], {
                "name": "skydive_task", "arguments": {"task": "one request"},
            })

    def test_mismatched_click_rejected(self):
        with patch.object(live, "read_event", return_value="CLICKED 1001"):
            with self.assertRaises(live.CheckError):
                live.verify_click(None, "1002", 1)


if __name__ == "__main__":
    unittest.main()
