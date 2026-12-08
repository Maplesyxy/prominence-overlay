"""Release notes for a desktop release: which file is which. Usage: notes.py <version> > notes.md"""
import sys

V = sys.argv[1].lstrip("v")
print(f"""prominence-chan {V} with the desktop overlay: a floating avatar + chat box above every app that talks to your
own prominence-chan's owner conversation, region screenshots included. **The overlay needs prominence-chan**: it is a
window onto the bot running on the same computer, so the default downloads bring both.

### prominence-chan + overlay (start here)

| OS | file | install |
| --- | --- | --- |
| macOS 14+ (Apple silicon and Intel) | `prominence-chan-{V}-macos.zip` | unzip, run `./install.sh` (or open `install.command`) |
| Windows 10/11 x64 | `prominence-chan-{V}-windows.zip` | unzip, double-click `install.cmd` |
| Linux x86_64 | `prominence-chan-{V}-linux.tar.gz` | extract, run `./install.sh` |

Each installs the bot to `~/prominence-chan` and the overlay, then points you at `SETUP.md` for the bot's own setup
(Discord application, `config.json`, Claude Code). On Windows the bot runs in WSL2 (or on another computer, paired
over Tailscale); see `docs/DESKTOP.md`.

### Overlay only (you already run prominence-chan)

| OS | file |
| --- | --- |
| macOS | `ProminenceOverlay-{V}-macos.zip` (ad-hoc signed: after unzipping, `xattr -dr com.apple.quarantine ProminenceOverlay.app`) |
| Windows | `Prominence.Overlay_{V}_x64-setup.exe` (per-user, no admin) or `Prominence.Overlay_{V}_x64_en-US.msi` |
| Linux | `Prominence.Overlay_{V}_amd64.deb` or `Prominence.Overlay_{V}_amd64.AppImage` |

It connects to the bot on the same computer through the endpoint file the bot writes
(`~/Library/Application Support/prominence/`, `%APPDATA%\\prominence\\`, `~/.config/prominence/`), so update the bot
to this version or later first (`python3 upstream.py`).

Every artifact here was built by CI, installed on a fresh macOS, Windows and Linux runner, and driven end to end
(open the chat, ask, capture a region, get the reply) before this release was made.""")
