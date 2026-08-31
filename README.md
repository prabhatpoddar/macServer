# ServerCTL for Mac

Native macOS app that SSHs into your server (same as Terminal) and shows the ServerCTL dashboard: health, PM2, Docker, Nginx, projects, and an interactive shell.

## Connect

Same values you use in Terminal:

```
ssh -p 49779 prabhat_stt@010-p
```

| Field | Example |
|---|---|
| Host | `010-p` (SSH config aliases work) |
| Port | `49779` |
| Username | `prabhat_stt` |
| Password | your password, or leave blank for SSH keys |

Uses `/usr/bin/ssh` with a ControlMaster socket, so host aliases, `~/.ssh/config`, and keys behave like the terminal.

## Build

Needs macOS 14+ and Xcode or Command Line Tools.

```bash
cd macServerApp
make run
```

That compiles a release binary and opens `ServerCTL.app`.

```bash
make build   # binary only
make app     # wrap as ServerCTL.app
make clean
```

## After login

You get the same operations as the web dashboard, run over SSH:

- **Dashboard** — CPU, RAM, disk, load, uptime, TCP connections
- **Projects** — git repos under `/var/www`, pull, deploy
- **PM2** — list, start, stop, restart
- **Docker** — list, start, stop, restart, pause, unpause
- **Nginx** — status, sites, edit, test, reload
- **Terminal** — interactive SSH shell
- **Settings** — projects root, connection, disconnect
