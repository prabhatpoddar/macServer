# Contributing to ServerCTL (OpsDeck)

Thank you for your interest in contributing to ServerCTL!

## Prerequisites

- macOS 14.0 (Sonoma) or later
- Xcode 15+ or Apple Command Line Tools (Swift 5.9+)

## Local Development

1. Fork and clone the repository:
   ```bash
   git clone https://github.com/prabhatpoddarspt/macServerApp.git
   cd macServerApp
   ```
2. Build and launch the macOS app:
   ```bash
   make run
   ```
   Useful targets:
   - `make build` — compile release binary
   - `make app` — package `ServerCTL.app`
   - `make dmg` — create `ServerCTL.dmg`
   - `make pkg` — create `ServerCTL.pkg`
   - `make clean` — remove build artifacts

3. Optional Google Drive backup OAuth setup:
   - Copy `.env.example` to `.env` or `~/.opsdeck.env` and fill in your own Google Cloud Desktop OAuth Client ID, or configure it in the app UI under **Settings → Cloud & Backup**.

## Security & Secrets Hygiene

- **Never commit** `.env`, `.opsdeck.env`, `*.vault`, SSH private keys (`*.pem`, `*.key`), API tokens, or personal server addresses.
- Use generic placeholder hostnames (`example.com`, `192.0.2.10`) and usernames (`ubuntu`, `user`) in UI defaults, tests, and documentation.

## Pull Request Guidelines

1. Keep pull requests focused on a single feature or fix.
2. Verify that `swift build` completes cleanly with no new errors.
3. Update `README.md` or `docs/` if you add user-facing features or configuration options.
4. Describe how you tested your changes (macOS version, target server OS, etc.) in the PR description.
