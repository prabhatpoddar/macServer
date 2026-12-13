# Security Policy

## Credential Storage & Handling

ServerCTL (OpsDeck) is a local client application that connects to your servers using `/usr/bin/ssh` with ControlMaster sockets:

- **SSH Passwords, Git Tokens, Gemini API Keys, and OAuth Tokens** are stored locally in the **macOS Keychain**.
- **Cloud & Local Backups (`.vault`)** are encrypted client-side with **AES-256-GCM** before leaving your machine.
- **No Telemetry or Central Backend**: Commands run directly over your SSH session to your servers, and optional AI/Drive integrations communicate directly with Google APIs using your own credentials.

## Reporting a Vulnerability

If you discover a security vulnerability (such as command injection in remote shell construction, credential leakage, or unsafe file/Keychain handling), please **do not** open a public issue with exploit details.

Instead, report it privately via GitHub Security Advisories on this repository or by contacting the maintainer directly so it can be patched before public disclosure.
