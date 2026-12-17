<img src="assets/icon.png" width="128" alt="tinytoken app icon">

# tinytoken: Minimal AI usage indicators in your Mac menu bar

[![Build](https://github.com/junetic/tinytoken/actions/workflows/mac.yml/badge.svg)](https://github.com/junetic/tinytoken/actions/workflows/mac.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A tiny Mac menu bar app that shows how close you are to hitting your AI usage limits. No clicking required.

Supports Claude, Codex, Grok Bot and Grok Build. Free, open source, native Swift.

**[Download tinytoken](https://github.com/junetic/tinytoken/releases/latest/download/tinytoken.zip)** for macOS 14 or later (Apple silicon or Intel)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/screenshot-dark.png">
  <img src="assets/screenshot-light.png" width="348" alt="tinytoken menu showing session and weekly usage limits for Codex, Claude, Grok Bot and Grok Build, with sample data">
</picture>

- **Every limit your plan has:** session, weekly or monthly, with a reset countdown
- **Alerts** when a limit reaches 80%, and when it resets
- **Uses the logins already on your Mac:** no API keys or new accounts
- **Private:** no server, analytics or telemetry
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

## Supported providers

| Provider | Limits shown | Reads from | Sign in with |
|---|---|---|---|
| Claude | Session, weekly | Claude Code | `claude auth login` |
| OpenAI Codex | Session, weekly | Codex CLI, app or editor extension | `codex login` with ChatGPT |
| Grok Bot | Weekly | Grok Bot app, or `cursor-agent` | The app |
| Grok Build (Cursor) | Weekly, or two monthly pools on older plans | Cursor app, or `cursor-agent` | The app |

## FAQ

### How do I check my Claude Code usage limit on a Mac?
Run `/usage` in Claude Code, or use tinytoken to keep the session and weekly percentages in your menu bar.

### Does checking usage cost tokens?
No. tinytoken only asks for usage figures. It never sends a prompt to a model.

### Why does macOS ask for Keychain access?
Only Grok Bot and Grok Build need it, because their apps encrypt their logins. Choose **Always Allow** to be asked once. If you build it yourself without an Apple Development certificate, macOS asks again after each rebuild.

### Is my login safe?
Claude Code and Codex report usage themselves, so tinytoken never sees those logins. For Grok, it reads the existing token, keeps it in memory and sends it only to `api2.cursor.sh`. It never changes or refreshes a login.

### Why doesn't the number match ChatGPT?
ChatGPT shows how much is left. tinytoken shows how much is used, so 12% used is 88% left.

### Does it work with API keys?
No. API keys are billed by use and have no plan limits to show.

## Good to know

Grok usage comes from undocumented endpoints, so an app update can break it. [How it works](docs/how-it-works.md) covers the details.

## Contributing

Issues and pull requests are welcome. `./build.sh` runs the tests and builds the app. To add a provider, start in [`Sources/Providers.swift`](Sources/Providers.swift).

## License

[MIT](LICENSE). Not affiliated with Anthropic, OpenAI, xAI or Cursor. Product names and logos belong to their owners.
