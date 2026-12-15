# Skydive First

[![macOS tests](https://github.com/21ar/skydive/actions/workflows/test.yml/badge.svg)](https://github.com/21ar/skydive/actions/workflows/test.yml)

Give Astra or another local agent a direct way to hand Mac desktop tasks to [OpenAI Skydive](https://openai.com/index/meet-skydive/). Ask normally, for example **“Open Calculator and check 246 + 137.”** The plugin tells the agent to prefer Skydive whenever it would use Computer Use. Normal conversation, API calls and coding stay on their usual paths.

## Install once

**Paste this into your local coding agent**

> Install https://github.com/21ar/skydive on this Mac. Follow AGENTS.md and run the installer once. Use Skydive by default for GUI tasks. Tell me if macOS needs my approval.

**Or run this in Terminal** from a directory where you want to keep the project.

```bash
git clone --depth 1 https://github.com/21ar/skydive.git && ./skydive/install.sh
```

The installer builds the native tool once, registers the checkout as a local Codex marketplace and enables the plugin. Keep the folder. Complete Skydive’s first-run setup in ChatGPT on this Mac, then start a **new local Codex chat**. If Skydive is closed, a desktop task opens it when macOS can locate the app. Status checks never launch it.

You need a Mac with access to Skydive, Apple's Command Line Tools (`xcode-select --install`) and a current [Codex CLI](https://developers.openai.com/codex/cli/) with plugin support. The integration uses English Skydive control labels. Allow **Accessibility** for the host running the plugin in System Settings → Privacy & Security. Returning a window image also requires **Screen Recording**. Skydive has its own setup and permissions.

## What happens on each request

| Request | What the agent does |
| --- | --- |
| “Open Notes on my Mac.” | Calls `skydive_task` once. Returns as soon as Skydive shows **Working**. |
| “Use Calculator to check 246 + 137.” | Calls the same tool with `capture_bundle_id` set to `com.apple.calculator`. The agent checks the returned window for **383**. |
| “Is Skydive ready?” | Calls `skydive_status`. This only checks readiness. |
| “Explain this code.” | No desktop call. |

The local MCP process stays warm. A task needs no preliminary status tool, cloud relay, extra model call by this plugin, clipboard or full-screen screenshot. The Mac code checks readiness inside the action. A handoff confirms that work **started**. For a visible result, the same call waits up to 42 seconds after starting and returns one app window for inspection.

**Scope.** This is a tool preference for chats that load this local plugin. The chat host and model still choose tools. It cannot intercept built-in calls globally or give a web or mobile ChatGPT session access to your Mac. The plugin uses the Skydive app's Accessibility interface, which can change across releases. It is an independent project.

## Check both ways of using Skydive

On a signed-in Mac, open Skydive and leave it idle with no draft. Hide sensitive windows. From this checkout run the optional live test.

```bash
./test-live.sh
```

1. Keep the temporary **Skydive Check** window visible. The test sends a single request through the plugin to click a numbered button. The test requires a matching click and a return to idle.
2. The test connection closes. Ask Skydive directly by voice or text to click the new numbered button, using the words shown in the window. This step checks the same Skydive process for its **Working** indicator and a matching click. Leave both buttons to Skydive.

Look for **PASS 1/2** and **PASS 2/2** in Terminal. Close the window to cancel. If an action is still running, use **Stop Skydive** before trying again. No automatic retry occurs. This check uses the bridge from your checkout and the permissions of the host that runs it. The normal installer and chats never run this check. It requests no screenshots and makes no changes to Skydive settings.

## Other local agents

For an MCP client with local stdio support, clone this repo and add the following server once. Replace the example path with the absolute path to your checkout. Skip this if you installed the Codex plugin.

```json
{
  "mcpServers": {
    "skydive": {
      "command": "/bin/bash",
      "args": ["/absolute/path/to/skydive/plugins/skydive/run.sh"]
    }
  }
}
```

The launcher compiles on first use. To prebuild before a client with a short startup timeout, run `bash plugins/skydive/run.sh --version`. For clients that ignore plugin skills, use this instruction in their normal preferences.

> For GUI computer use on my Mac, call skydive_task directly. Include capture_bundle_id only when a visible result is needed. If Skydive is unavailable, tell me before switching tools.

## Privacy and recovery

- Skydive can see and control the desktop. The bundle ID limits **the image returned to chat**. It does not restrict what Skydive itself can do. Hide sensitive content, supervise consequential tasks and keep secrets out of prompts.
- The bridge targets Skydive's composer, preserves existing drafts, verifies the text before pressing Return and refuses a busy session. It never automatically retries an uncertain submission. Skydive may keep working after a timeout. Check the Mac before repeating an action and use **Stop Skydive** to interrupt it.
- The bridge uses no API key or network service. Your chat client and Skydive still process requests under their own account settings. Requested window images are temporarily written to a private cache, removed after processing and returned to the requesting client.
- If tools are missing, check `codex plugin list --marketplace skydive-first` and open a new local chat. For permission issues, ask **“Is Skydive ready?”** in that host. A Terminal permission can differ from the permission granted to a desktop app.

## Update or remove

From the checkout, run `git pull --ff-only && ./install.sh` to update. To remove the integration, run the following before deleting the checkout.

```bash
codex plugin remove skydive@skydive-first
codex plugin marketplace remove skydive-first
```

The compiled binary and lock live under `~/Library/Caches/io.github.21ar.skydive`. You can remove this folder after closing the plugin.

## Development

Run `bash tests/test.sh` on macOS. It builds the real Swift binary, tests requests with a fake desktop and checks the installer and cached startup. The [Codex integration test](tests/codex.sh) installs a checksum-verified CLI in a temporary directory and exercises registration and removal. Neither test acts on your desktop. For a live check after setup, try the Calculator request above.

MIT licensed. See [third-party notices](plugins/skydive/THIRD_PARTY_NOTICES.md) for the macOS integration adapted from Wangnov's Skydive CLI.
