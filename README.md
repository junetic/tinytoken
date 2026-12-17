# tinytoken

A native macOS 14+ menu bar prototype for OpenAI Codex, Claude, Grok Bot and Grok Build. This is source code. The Mac build and live accounts still need testing.

## Run locally

Unzip, open Terminal in the tinytoken folder and run these commands with Xcode Command Line Tools installed.

```sh
bash build.sh && open build/tinytoken.app
```

The script runs parser tests, builds an ad-hoc signed app and compiles the optional status line helper. If xcrun is missing, run `xcode-select --install` first. Click the bar chart in the Mac menu bar. No Dock icon appears. Demo shows sample readings with a D in the menu bar. Exit demo to enable connections.

## Connect

tinytoken needs no other menu bar app. Press Log in on a provider. If it finds a login, the percentages appear. If not, the row says what is missing and shows the command to run.

| Provider | Source | Sign in with |
|---|---|---|
| Codex | `codex app-server`, from the CLI, the desktop app, or the ChatGPT extension in Cursor or VS Code | `codex login`, choosing ChatGPT |
| Claude | `claude -p /usage`, which uses no tokens. Falls back to the status line helper below | `claude auth login` |
| Grok Bot | The Grok Bot.app login, then the `cursor-agent` login | The app, or `cursor-agent login` |
| Grok Build | The Cursor.app login, then the `cursor-agent` login | The app, or `cursor-agent login` |

Codex API keys have no plan limits. Signing in with ChatGPT replaces an API key saved in `~/.codex/auth.json`, so keep a copy of the key if you still need it.

For the two Grok rows, macOS asks before tinytoken can read the app's Keychain item (`Cursor Safe Storage` or `Grok Bot Safe Storage`). Always Allow lets later refreshes run silently. build.sh signs with your Apple Development certificate if you have one, so approval survives rebuilds. Without one, builds are ad-hoc signed and macOS asks again after each rebuild. Only a click can raise this dialog. Background refreshes never do.

Each connected service refreshes every five minutes, and failed rows retry when the menu opens. Compare the percentages against the provider's own usage screen. Grok Bot and Grok Build can share a pool. tinytoken shows independent readings and never sums them. To stop tracking a provider, right-click its row. This does not log you out. Percentages are always usage, not what remains. The menu icon has one bar per fresh row, in display order, showing whichever of its limits is closest to running out. Amber means 80% or more used.

Each row shows as many bars as the provider reports for your plan, so the count can differ between accounts and change if you switch plans. Grok Build shows one weekly bar on current plans. Older monthly plans have two pools: First-party (Grok and Composer models) and Other models. Grok Bot has one weekly bar. Neither has a session limit. Codex can add limits for particular models, shown under their own heading.

tinytoken sends a notification when a limit reaches 80%, and another when that limit resets. Each is sent once. They depend on the five-minute refresh, so they can be a few minutes late, and need notification permission, which macOS asks for on first launch.

Open at login is off until you tick it. It registers tinytoken at its current location, so tick it again if you move the app.

## Status line helper

`tinytoken.app/Contents/MacOS/tinytoken-status` reads the JSON Claude Code sends to its status line and saves only percentages, window durations and reset dates to `~/.tinytoken/`. Readings update only while Claude Code is in use, and are marked stale after ten minutes or past reset. Use the full path to wherever you keep tinytoken.app.

**Claude, optional.** Only needed if `claude -p /usage` doesn't work on your version. Merge this into `~/.claude/settings.json`.

```json
{"statusLine":{"type":"command","command":"'/path/to/tinytoken.app/Contents/MacOS/tinytoken-status' claude"}}
```

If you already have a custom status line, pass the same JSON to tinytoken-status from your script and send its output to /dev/null. To revert, remove the setting and the files in `~/.tinytoken/`.

## Privacy and development

tinytoken has no backend or telemetry. Codex and Claude Code are asked for usage through their own programs, so tinytoken never sees those logins. For Grok Build and Grok Bot, tinytoken reads the existing access token, keeps it in memory and sends it only to api2.cursor.sh. It never writes to the login stores or refreshes tokens, because that could sign you out of the app. If a login expires, open the app to renew it. These are the apps' internal usage endpoints and storage formats, so an app update can break them. Demo does not initiate live requests. Previously started requests may finish in the background.

Quota.swift and Snapshot.swift parse data. Login.swift reads the Grok logins. Claude.swift and Codex.swift run those CLIs. Client.swift picks the source for each provider. Alerts.swift decides when to notify. Logos.swift holds the provider marks, which belong to their owners. tinytoken.swift contains the UI. Capture.swift is the status line helper. Tests.swift runs via build.sh. The GitHub workflow builds for the runner's architecture and uploads a development artifact. Public distribution would require separate signing and notarization. No release has been published.
