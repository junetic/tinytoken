<img src="assets/icon.png" width="128" alt="tinytoken app icon">

# tinytoken: Claude Code, Codex and Grok usage limits in your Mac menu bar

[![Build](https://github.com/junetic/tinytoken/actions/workflows/mac.yml/badge.svg)](https://github.com/junetic/tinytoken/actions/workflows/mac.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Track AI agent usage & resume chats from your Mac menu bar.**

See how close you are to your AI usage limits, and when they reset, right in the menu bar without clicking. Search and reopen recent agent conversations across Claude Code, Codex, Grok Bot and Grok Build without switching between apps.

Global keyboard shortcuts, native Mac app, free and open source.

**[Download tinytoken](https://github.com/junetic/tinytoken/releases/latest/download/tinytoken.zip)** for macOS 14 or later (Apple silicon or Intel)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/menubar-dark.png">
  <img src="assets/menubar-light.png" width="480" alt="tinytoken's menu bar icon: four thin bars showing how much of each provider's limit is used, one of them orange at 87%, next to the Wi-Fi, battery and clock items">
</picture>

One thin bar per provider shows how much you've used of the limit closest to running out. A bar turns orange at 80%. Click it for the details below.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshot-dark.png">
  <img src="assets/screenshot-light.png" width="720" alt="tinytoken's Usage tab with session and weekly limits for Codex, Claude, Grok Bot and Grok Build, next to its Recent tab listing chats by project, with sample data">
</picture>

- **Glanceable menu bar icon:** a minimal bar per provider, so you see your usage without opening anything
- **Every limit your plan has:** session, weekly or monthly, with a reset countdown
- **Alerts** when a limit reaches 80%, and when it resets
- **Recent chats** from Claude Code, Codex CLI, Grok Bot and Grok Build, searchable and one click to reopen
- **Global shortcuts** to open or close either tab from anywhere
- **Uses the logins already on your Mac:** no API keys or new accounts
- **Private:** no server, analytics or telemetry
- **Update notices:** a daily check of GitHub shows when there's a new version. You can turn it off
- **Native Swift**, with no third-party dependencies

## Install

1. Unzip the download and drag **tinytoken** to your Applications folder.
2. Open it, click its icon in the menu bar, then click **Log in** next to each provider you use. There's no Dock icon.

### Build from source

Needs Apple's command line tools (`xcode-select --install`).

```sh
git clone https://github.com/junetic/tinytoken.git
cd tinytoken
./build.sh && open build/tinytoken.app
```

## Global shortcuts

| Shortcut | Opens |
|---|---|
| ⌘⌥T | Usage |
| ⌘⌥⇧T | Recent with search focused, or setup on first use |

Press a shortcut again to close the menu, or press the other one to switch tabs. While the menu is open, ← and → also switch tabs. In Recent search, they move the cursor once you've typed something.

Click the keyboard button in the footer to change the modifiers and letter or disable either shortcut. The keys use US keyboard positions. ⌘⌥T can override Finder’s toolbar toggle. If registration fails, click the warning triangle to retry or change the combination.

## Recent chats

Choose **Recent** and select the apps you want to include. Click **Show recent chats** or **Try demo** to explore with fictional chats. Use the gear to change sources. Deselect all and save to turn Recent off. Usage tracking is independent.

Search by title, project or provider. Hover for the full timestamp and folder. Click a result to reopen it, or use ↑, ↓ and Return in search. Right-click to copy a session ID or CLI command.

| Source | Opens in | Included chats |
|---|---|---|
| Claude Code | Terminal | Local CLI sessions |
| Claude Code in Claude Desktop | Claude Desktop | Unarchived Claude Code sessions on this Mac |
| Codex CLI (beta) | Terminal | Local CLI sessions identified by Codex |
| Grok Bot | Grok Bot | Visible bots from one local roster |
| Grok Build | Cursor | Unarchived local sessions |

CLI chats open in Terminal using a temporary executable file that removes itself before launching the CLI. You can also right-click a chat to copy the command. Codex CLI resume still needs interactive verification. Desktop Codex, Claude Code cloud sessions, regular Claude chats, web history and cloud-only Build chats are outside this preview.

### Where do titles and times come from?

Recent reads local metadata when you open or refresh the tab. Chats without a title may show a project and date. Grok and Claude Desktop report activity times. CLI times reflect local transcript changes. Copying a transcript can change its time. Recent keeps results in memory and makes no model requests. Opening a chat hands it to its original provider, which may connect to its own service.

## Usage providers

| Provider | Limits shown | Reads from | Sign in with |
|---|---|---|---|
| Claude | Session, weekly | Claude Code | `claude auth login` |
| OpenAI Codex | Session, weekly | Codex CLI, app or editor extension | `codex login` with ChatGPT |
| Grok Bot | Weekly | Grok Bot app, or `cursor-agent` | The app |
| Grok Build (Cursor) | Weekly, or two monthly pools on older plans | Cursor app, or `cursor-agent` | The app |

## FAQ

### How do I check my Claude Code usage limit on a Mac?
Run `/usage` in Claude Code, or use tinytoken to keep the session and weekly percentages in your menu bar.

### How do I check my Codex usage limit?
Run `/status` in the Codex CLI, or use tinytoken to see the session and weekly percentages in your menu bar. It reads them from the Codex CLI, app or editor extension.

### When does Claude Code's weekly limit reset?
It depends on your account. `/usage` in Claude Code shows the reset time, and tinytoken shows a countdown for both the session and weekly limits.

### How do I resume a Claude Code or Codex session?
Run `claude --resume` or `codex resume` in the project's folder and pick a session. Or open tinytoken's **Recent** tab and click the chat: it opens Terminal in the right folder and resumes it.

### How do I find an old Claude Code conversation?
Open **Recent** and search by title or project. It lists sessions from Claude Code, Codex CLI, Grok Bot and Grok Build together, newest first.

### Does checking usage cost tokens?
No. tinytoken only asks for usage figures. It never sends a prompt to a model.

### Why does macOS ask for Keychain access?
Only Grok Bot and Grok Build need it, because their apps encrypt their logins. Choose **Always Allow** to be asked once. If you build it yourself without an Apple Development certificate, macOS asks again after each rebuild.

### Is my login safe?
Claude Code and Codex report usage themselves, so tinytoken never sees those logins. For Grok, it reads the existing token, keeps it in memory and sends it only to `api2.cursor.sh`. It never changes or refreshes a login.

### Why doesn't the number match ChatGPT?
ChatGPT shows how much is left. tinytoken shows how much is used, so 12% used is 88% left.

### How do I update tinytoken?
When there's a new version, an **Update** button appears at the bottom of the panel and opens the download page. Quit tinytoken, then replace it in Applications. The daily check asks GitHub for the latest version number and sends nothing about your accounts or usage. To turn it off, click the keyboard button in the footer and untick **Check for updates daily**.

### Does it work with API keys?
No. API keys are billed by use and have no plan limits to show.

## Good to know

Grok usage comes from undocumented endpoints, so an app update can break it. [How it works](docs/how-it-works.md) covers the details.

## Contributing

Issues and pull requests are welcome. `./build.sh` runs the tests and builds the app, and `./screenshots.sh` then regenerates the README images. To add a provider, start in [`Sources/Providers.swift`](Sources/Providers.swift).

## License

[MIT](LICENSE). Not affiliated with Anthropic, OpenAI, xAI or Cursor. Product names and logos belong to their owners.
