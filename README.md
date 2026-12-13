# ServerCTL (OpsDeck)

[![Build macOS App](https://github.com/prabhatpoddarspt/macServerApp/actions/workflows/build.yml/badge.svg)](https://github.com/prabhatpoddarspt/macServerApp/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

Native macOS server management app built with SwiftUI that connects over `/usr/bin/ssh` using ControlMaster sockets, giving you a full operations dashboard, file browser, service managers, database browsers, SSH tunnels, and an interactive terminal without installing an agent on your servers.

## Features

- **Dashboard** — Live CPU, RAM, disk, load average, uptime, and top processes
- **Files** — Remote file browser with upload, download, copy, move, inline editor, and permissions
- **Projects** — Manage Git repositories under your projects root (pull, deploy, logs)
- **PM2 & Docker** — Monitor, start, stop, restart, and inspect host PM2 processes and Docker containers
- **MongoDB & Valkey / Redis** — Built-in browsers for containerized MongoDB, Valkey, and Redis instances
- **Nginx** — Inspect sites, edit configurations, test with `nginx -t`, and reload
- **Benchmark** — HTTP timing and resource tracking from PM2 logs with HTML export
- **Terminal** — Interactive SSH shell with xterm.js and job runner
- **Sessions & SSH Tunnels** — View active SSH sessions/login audit and manage local port-forwarding tunnels
- **Settings & System Tools** — Server setup, UFW/SSL security audit, health/uptime alerts, task manager, cron jobs, Linux users, swap & storage, APT packages, GitHub tokens, optional Gemini AI log diagnostics, and AES-256-GCM encrypted backup/restore (local `.vault` or Google Drive)

## Connect

ServerCTL uses `/usr/bin/ssh` with ControlMaster sockets, so host aliases in `~/.ssh/config`, SSH agents, PEM keys, and passwords work just like your terminal.

| Field | Example |
|---|---|
| Host | `example.com` or `192.0.2.10` (SSH config aliases work) |
| Port | `22` |
| Username | `ubuntu` or `root` |
| Auth | Password, PEM key file, or blank for SSH agent/keys |

## Install with Homebrew (macOS)

Requires **macOS 14.0 (Sonoma)+** on Apple Silicon (`arm64`).

```bash
brew tap prabhatpoddar/tap
brew install --cask serverctl
```

Or in one command:

```bash
brew install --cask prabhatpoddar/tap/serverctl
```

> **Note:** ServerCTL is currently ad-hoc signed (not notarized with an Apple Developer ID). If macOS Gatekeeper blocks the first launch, run:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/ServerCTL.app
> ```

## Build & Run (macOS)

Requires **macOS 14.0+** and **Xcode 15+** (or Apple Command Line Tools with Swift 5.9+).

```bash
git clone https://github.com/prabhatpoddarspt/macServerApp.git
cd macServerApp
make run
```

Other `Makefile` targets:

```bash
make build   # Compile release binary (.build/release/ServerCTL)
make app     # Package ServerCTL.app
make dmg     # Build ServerCTL.dmg disk image
make pkg     # Build ServerCTL.pkg installer
make clean   # Remove build artifacts
```

## Optional Integrations (Bring Your Own Keys)

ServerCTL contains no embedded API keys or OAuth secrets:

- **Google Drive Cloud Backup**: Create a **Desktop app** OAuth 2.0 Client ID in the [Google Cloud Console](https://console.cloud.google.com/apis/credentials) with the Google Drive API enabled. Enter it in **Settings → Cloud & Backup**, or copy `.env.example` to `.env` (or `~/.opsdeck.env`) and set `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET`.
- **Gemini AI Diagnostics**: Add your own Gemini API key in **Settings → Gemini AI** to enable AI-assisted deployment error analysis, Nginx auditing, and security checks.

## Security

- Credentials (SSH passwords, Git tokens, Gemini API keys, and OAuth tokens) are stored locally in the **macOS Keychain**.
- Backup `.vault` files are encrypted locally using **AES-256-GCM**.
- See [SECURITY.md](SECURITY.md) for reporting vulnerabilities.

## Contributing

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## License

Licensed under the [MIT License](LICENSE).
