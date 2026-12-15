# Installing Skydive First for a user

When asked to set up this project, work on the user's Mac. If this is already a checkout, run `bash ./install.sh` here. Otherwise clone `https://github.com/21ar/skydive.git` once to a permanent folder and run its installer. Preserve any existing checkout and local changes. The installer compiles a native executable and registers this folder with the Codex CLI. Keep the folder in place.

For another local MCP client, register just one stdio server named `skydive`. Use `/bin/bash` as the command and the absolute path to `plugins/skydive/run.sh` as the only argument. Avoid registering a second server when the plugin is installed.

After installation, use a new local session. Check `skydive_status` once if readiness verification is requested. Leave macOS consent to the user. Do not operate their desktop as part of setup. Report installation and live desktop readiness separately.

For normal GUI requests, call `skydive_task` directly. Skip preflight calls. Follow the bundled skill. For development run `bash tests/test.sh` on macOS. Automated tests use simulated controls and must never submit a desktop action.

When the user explicitly requests a live check, run `./test-live.sh` on the attended Mac with Skydive open and idle. The test asks the user to make the second request directly in Skydive. Never press the verification buttons yourself. Report the two results separately, including any step that could not run. Never imply a passing CI run verified the signed-in app.
