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
| `Providers.swift` | Provider list and how each is read |
| `Claude.swift`, `Codex.swift`, `Login.swift` | Reading Claude, Codex and Grok |
| `Alerts.swift` | When to notify |
| `Quota.swift`, `Snapshot.swift`, `StatusHelper.swift` | Data types and the status line fallback |
| `Logos.swift` | Provider logos |
