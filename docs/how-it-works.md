# How tinytoken works

tinytoken checks each provider every five minutes, and retries failed ones when you open the menu.

| Provider | Method |
|---|---|
| Claude | Runs `claude -p /usage` |
| Codex | Asks the local `codex app-server` for `account/rateLimits/read` |
| Grok Bot | Calls `GetSandUsageStatus` on `api2.cursor.sh` |
| Grok Build | Calls `GetCurrentPeriodUsage` and `GetPlanInfo` on `api2.cursor.sh` |

## Display

- The menu bar icon has one bar per provider, showing the limit closest to running out. Orange means 80% or more. A faint empty bar means there is no current reading.
- The number of bars follows your plan. On older monthly Grok Build plans, First-party covers Grok and Composer models, and Other models covers the rest.
- Readings that fail to update, or are past their reset, are marked Stale.
- Right-click a provider to stop tracking it. This doesn't sign you out.

## Logins

- **Codex:** an API key login has no plan limits. Running `codex login` replaces a key saved in `~/.codex/auth.json`, so keep a copy if you need it.
- **Grok:** the desktop app's login is tried first, then `cursor-agent`. If the login has expired, open the app to renew it.
- **Keychain:** approval is tied to the app's signature. `build.sh` signs with your Apple Development certificate if you have one. Set `TINYTOKEN_SIGN_IDENTITY` to choose another, or to `-` for none.

## Updates

tinytoken requests the latest release from `api.github.com` at launch and then once a day. If the version is newer, the panel shows a link to the download page. It never downloads or installs anything itself. A failed check is silent and tries again an hour later. Like any web request, it shows GitHub your IP address. Turn it off with the keyboard button in the footer.

## Claude status line fallback

Only needed if `claude -p /usage` doesn't work on your version. Add this to `~/.claude/settings.json` with your own path:

```json
{"statusLine":{"type":"command","command":"'/path/to/tinytoken.app/Contents/MacOS/tinytoken-status' claude"}}
```

It saves only percentages and reset times, to `~/.tinytoken/claude.json`.

## Source layout

| File | Purpose |
|---|---|
| `tinytoken.swift` | App and menu |
| `Context.swift`, `History.swift` | Recent tab and reading recent chats |
| `Shortcuts.swift` | Global shortcuts and their settings |
| `Providers.swift` | Provider list and how each is read |
| `Claude.swift`, `Codex.swift`, `Login.swift` | Reading Claude, Codex and Grok |
| `Alerts.swift` | When to notify |
| `Updates.swift` | Daily check for a new version |
| `Quota.swift`, `Snapshot.swift`, `StatusHelper.swift` | Data types and the status line fallback |
| `Logos.swift` | Provider logos |

## Recent chats

The optional Recent tab reads selected sources when opened or refreshed. It has no polling timer. Source choices live in UserDefaults. CLI resume writes a private temporary `.command` file containing the quoted folder, executable path, resume flag and session ID. Terminal runs it directly. The script removes itself before invoking the CLI. Results stay in memory. No chat text is sent to tinytoken servers or indexed on disk.

| Source | Local metadata | Destination |
|---|---|---|
| Claude Code | First 256 KiB of top-level logs in `~/.claude/projects`, looking for CLI entrypoint, working directory, ID and title | Terminal runs `claude --resume <id>` in that folder |
| Claude Code in Claude Desktop | Unarchived `~/Library/Application Support/Claude/claude-code-sessions/<account>/<org>/local_<uuid>.json` records | `claude://code/continue?session=local_<uuid>` |
| Codex CLI | Session header in `~/.codex/sessions` and names in the last 2 MiB of `~/.codex/session_index.jsonl` | Terminal runs `codex resume <id>` |
| Grok Bot | Visible rows in the last roster under `~/Library/Application Support/Grok Bot/sand-client-persistence` | `grokbot://app/v1/agent?id=<uuid>` |
| Grok Build | Unarchived `~/.grok/agent-host-daemon/sessions/<uuid>/meta.json` files | `cursor://anysphere.cursor-deeplink/agent?id=<uuid>` |

Grok Build sorts by `updatedAtMs`. Requiring legacy Cursor project membership excluded newer sessions. File modification dates can reflect migration instead of activity. Grok Bot and Claude Desktop use `lastActivityAt`. A chat that began in the CLI opens in Terminal even if Desktop also tracks it. CLI logs can contain prompts, so the reader uses bounded reads and extracts metadata only for display. A CLI origin identifies the creator, not necessarily the last app to open the session.

Local formats and deep links can change. If a source stops working, open its app, check the signed-in account, then refresh Recent. Ambiguous Grok Bot rosters are skipped. A successful launch does not guarantee the target conversation loaded. A missing folder or CLI prevents automatic resume.
