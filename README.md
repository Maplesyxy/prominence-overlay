# The desktop overlay

prominence-chan as a small round avatar floating above every app, on the owner's computer. Click it (or
Ctrl+Option+Space on macOS, Ctrl+Alt+Space elsewhere) for a chat box beside it that talks to the same owner
conversation as the Discord DM: same session, same tools, replies show up in both places. `/region` (or the
region chip) attaches a screenshot of a rectangle you drag; `/screen`, `/clip` and `/app` attach the whole screen,
the clipboard image, or the front app and its window title.

| | source | built as |
| --- | --- | --- |
| macOS 14+ | [`desktop/macos`](../desktop/macos) (Swift, AppKit) | `ProminenceOverlay.app`, universal |
| Windows 10/11 | [`desktop/app`](../desktop/app) (Tauri 2) | `-setup.exe` (per-user) and `.msi` |
| Linux x86_64 | [`desktop/app`](../desktop/app) (Tauri 2) | `.deb` and `.AppImage` |

## prominence-chan is a dependency

The overlay is a window onto the bot; it does nothing on its own. It talks to the prominence-chan running **on the
same computer**:

- `bot.py` starts `overlay_bridge.py` at boot (config `"overlay"`, default `true`): an HTTP endpoint on
  `127.0.0.1:47823` (or a free port if that's taken).
- It writes `{"port", "token"}` (mode 0600) to the per-user config dir, where the overlay looks:
  - macOS: `~/Library/Application Support/prominence/overlay_endpoint.json`
  - Linux: `$XDG_CONFIG_HOME/prominence/overlay_endpoint.json` (usually `~/.config/prominence/`)
  - Windows: `%APPDATA%\prominence\overlay_endpoint.json`

  `PROMINENCE_OVERLAY_ENDPOINT=<path>` overrides it on both sides. The token survives bot restarts, and the overlay
  re-reads the file on every request, so neither side ever needs restarting for the other.
- Every request carries the token; the bridge also refuses requests with an `Origin` header or a non-loopback
  `Host`, so a web page can't talk to it.

A question from the overlay goes in exactly like a DM from the owner (queued, steered into the running task, or
handed to a parallel agent; or the answer to a waiting `dm.py ask`). It is mirrored into the DM with its images
(`-# <owner_name> via overlay`), and the overlay shows the bot's DM messages that follow it.

The bot itself runs on macOS or Linux. On Windows, run it in WSL2: the bridge notices WSL and also writes the
endpoint file to the Windows `%APPDATA%`, and WSL2 forwards localhost, so the Windows overlay finds it. Or run the bot
on another computer and use remote mode.

## Install

Every [release](https://github.com/prominence-chan/prominence-chan/releases) has, per OS:

- **prominence-chan + overlay** (the default): `prominence-chan-<version>-macos.zip`, `-windows.zip`,
  `-linux.tar.gz`. Unpack and run `install.sh` (macOS: or `install.command`; Windows: `install.cmd`). It copies the
  bot to `~/prominence-chan` (`PROMINENCE_DIR` picks another folder; an existing copy is left alone) and installs the
  overlay. Then set the bot up with [SETUP.md](../SETUP.md) and start it; the overlay connects by itself.
- **overlay only**, for an existing prominence-chan: `ProminenceOverlay-<version>-macos.zip`, the Windows
  `-setup.exe` / `.msi`, the Linux `.deb` / `.AppImage`. Update the bot first (`python3 upstream.py`) so it has
  `overlay_bridge.py`.

macOS builds are ad-hoc signed and not notarized: the installer clears the download quarantine; by hand,
`xattr -dr com.apple.quarantine ProminenceOverlay.app`. Region screenshots need Screen Recording; the app's setup
panel walks through it.

## Remote mode (optional, off by default)

An overlay on *another* computer, over Tailscale: set `"overlay_remote": true` in the bot's `config.json` and restart
it. It then also listens on its Tailscale IPv4 only, accepts only nodes owned by the same Tailscale user, and wants a
per-device token: run `python3 overlay_pair.py new` on the bot's computer and type `/pair prom://…` (the link it
prints) in the Windows/Linux overlay's chat box. `overlay_pair.py list` / `revoke <id>` manage devices; see
`overlay_remote.py` for the security model.

## Build and test

- macOS: `desktop/macos/build.sh` (Xcode command line tools). Windows/Linux: `desktop/app` with the Tauri CLI, or
  `desktop/app/build.sh` (Docker). Details in each folder's README.
- `python3 overlay_bridge.py mock [--log sent.jsonl]` serves the real endpoint with a stand-in backend (no Discord,
  no bot) that answers with what it got, including the colors in each quarter of any image.
- `python3 -m unittest tests/test_overlay_bridge.py`: the endpoint (auth, round trip, images).
- `desktop/tests/e2e.py` drives an installed overlay end to end with real mouse and keyboard input: opens the chat,
  asks, captures a region over a known color pattern, checks the bridge got the text and the right image and that
  the reply came back, and saves a screenshot after each step.
- CI ([`.github/workflows/desktop.yml`](../.github/workflows/desktop.yml)) builds every artifact on macOS, Windows and
  Ubuntu runners, installs each from its bundle, runs `e2e.py` against it and uploads the screenshots (`e2e-<os>`).
  A `v<version>` tag matching `desktop/app/src-tauri/tauri.conf.json` also publishes the release.
