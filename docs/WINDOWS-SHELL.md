# Windows-style shell operator guide

EleutheriaOS uses **Hyprland** as its compositor and **Quickshell** as its only primary shell. The bottom taskbar is data-driven by `dotfiles/aegis/shell-layout.json`; the backend does not depend on taskbar geometry.

## Taskbar

From left to right:

1. **Eleutheria** opens Start.
2. **Search — IN PROGRESS** opens an explicit unfinished-feature panel.
3. **Task View** lists real Hyprland workspaces and windows.
4. Pinned and running applications share the next section. Pins come first, an underline means running, and `×N` means multiple windows.
5. System tray, volume, VPN/OpSec status, clock, and Show desktop occupy the right side.

The previous top bar and floating dock remain in the layout schema but are hidden. Volume and VPN detail popups open upward from the bottom taskbar.

## Start menu

- **Files** launches OpenXplorer through its stable `io.winspace.Development.desktop` entry. It is the first taskbar pin, the default `inode/directory` handler, and the `Super+E` application. Thunar remains installed only as a fallback.
- **Terminal** launches Kitty.
- **All Apps** discovers real installed `.desktop` records through `aegis-experience apps list`. Select an entry to launch it.
- **Settings** opens the EleutheriaOS settings surface.
- **Lock** runs the existing session lock.
- **Power → Sleep** requests suspend immediately.
- **Power → Restart** and **Power → Shut Down** require a second Confirm action. Cancel closes the confirmation without changing system state.
- **Close**, outside click, or `Escape` dismisses the current surface.

Application launch errors are shown in Start. A missing desktop entry or failed process is never reported as a successful launch.

## Task View and running applications

Task View obtains workspaces, the active workspace, and clients directly from Hyprland. Select a workspace to switch to it. Select a real window to focus its Hyprland address and close Task View. Empty workspaces say **No open windows**.

Select a pinned application with no running window to launch it. Select a pinned or unpinned running application to focus the first client in the current model. If Hyprland data is unavailable, the shell preserves its last valid model and displays a concise status instead of inventing windows.

## Search status

The taskbar Search destination is **IN PROGRESS**. Local-LLM and system-wide search integration are not connected yet. Its black panel is an honest status surface, not a working assistant or indexed-search interface.

The existing local Spotlight interface remains separate: `Super+Space` or `Alt+Space` opens it. It can find applications and existing local actions; `web:` requests are explicitly labeled web searches.

## Antivirus status

Open **Start → Settings → Antivirus**.

**Not installed — no protection active.**

EleutheriaOS currently ships no antivirus engine. Scanning and real-time protection are planned for a later version. There are no scan, threat-history, exclusion, or protection controls in this version, and no success or protection state is simulated.

## Installed utilities

The desktop utilities module installs these Nix-packaged tools:

- Media/files: `ffmpeg`, `fd`, `ripgrep`, `sqlite`, `p7zip`, `unzip`, `rsync`.
- Hardware/storage: `usbutils`, `pciutils`, `smartmontools`.
- Network inspection/defensive analysis: `nmap`, `tcpdump`, `wireshark`, `socat`, `mtr`, `dig`, `whois`, `lynis`, `openssl`.

Installing a diagnostic utility does not bypass normal capture, device, or administrator authorization. No exploit framework, password cracker, antivirus engine, or new blanket sudo permission is included.

## Verified Hyprland basics

The configured main modifier is `Super` (the Windows key on most keyboards):

- `Super+E`: Files.
- `Super+L`: Lock.
- `Super+D`: Show desktop.
- `Super+1` through `Super+9`: switch workspace; `Super+0`: workspace 10.
- `Super+Q`: close the active window.
- `Super+F`: fullscreen.
- `Ctrl+Shift+Esc`: terminal-based process monitor.
- `Super+I`: existing control center.
- `Super+M`: existing process drawer.

See `dotfiles/hypr/hyprland.conf` for the complete binding set.
