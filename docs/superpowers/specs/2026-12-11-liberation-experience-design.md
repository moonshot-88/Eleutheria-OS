# EleutheriaOS Liberation Experience — Design

Date: 2026-12-11
Source: owner-approved `EleutheriaOS — Master Visual, UX & System Feature Specification`

## Goal

Deliver the next bootable EleutheriaOS version as a working vertical slice of the seven visual references: a liquid-glass desktop, real media/lyrics controls, wallpaper and accent switching, an honest Spotlight command surface, curated terminal tools, transparent Firefox, and safe NixOS generation management. This is not a collection of screenshots or placeholder controls.

## Architecture

Keep the existing Hyprland → Quickshell → local backend boundaries.

- **Hyprland** owns window physics, blur, opacity, and keybindings. Strengthen the existing overshoot profile and glass rules; do not introduce a second compositor in this slice.
- **Quickshell** owns the visual experience. A single `Experience.qml` overlay presents Spotlight, media/lyrics, wallpaper, and generation views through one IPC surface. Existing layout zones remain relocatable through `shell-layout.json`.
- **`aegis-experience`**, a new pure-stdlib Python package under `tools/aegis-experience/`, owns actions that are not part of `aegisd`: MPRIS/playerctl queries and transport, LRCLIB lyric retrieval with local caching, wallpaper discovery and activation, Matugen theme generation, local Spotlight actions, and NixOS generation discovery. It emits one JSON document per invocation, which is simple for QML and scripts to consume.
- **`aegisd` remains unchanged.** CPU/RAM/process/audio/OpSec telemetry stays behind its existing JSON-RPC API. The experience package does not duplicate it.
- **Home Manager** owns Firefox, terminal, and per-user configuration. Static assets are vendored; nothing is downloaded at activation or build time.

## Data flow

1. A keybinding or dock control invokes `qs -c aegis ipc call -- experience toggle <view>`.
2. QML starts `aegis-experience <domain> <action> ...` with an argv array, never a shell-built command string.
3. The backend returns `{ "ok": bool, "data": ..., "error": ... }`. Empty lyrics, missing players, absent wallpapers, unavailable Matugen, and unsupported rollback environments are normal states, not crashes.
4. Wallpaper selection activates `awww` for static images or `mpvpaper` for videos, then runs Matugen when installed and atomically writes the resulting palette for shell consumers. The shipped fallback palette remains valid when Matugen is unavailable.
5. Generation rollback is deliberately two-step: list generations first; require the exact generation number plus `--confirm` before invoking `pkexec nixos-rebuild switch --rollback` or a generation-specific boot switch. No arbitrary privilege command input is accepted.

## Components

- `SpotlightPanel.qml`: application/action results and explicit web fallback. It reports `Working with System` only while a real local action runs. It never claims a local AI or Harmonia response unless a configured provider actually returns one.
- `MediaPanel.qml`: current MPRIS track, transport, progress where available, and cached synchronized/plain lyrics. Lyrics are identified as unavailable when LRCLIB has no match.
- `WallpaperPanel.qml`: local image/video grid with filters, selection, and honest backend errors. User wallpaper directories are created declaratively; no remote images are required.
- `RollbackPanel.qml`: real NixOS generation timeline and explicit confirmation. The live ISO explains that rollback applies to installed systems rather than pretending to support it.
- `dotfiles/firefox/chrome/`: maintained translucent browser chrome; enterprise policies remove recommendations/telemetry and force only the audited uBlock Origin extension. Zen Internet is not force-installed because its exact 26.05 extension identity has not been verified.
- `dotfiles/{cava,fastfetch,unimatrix,starship}` and Kitty/Fish wiring: lightweight terminal suite using the shared palette.

## Safety and privacy

- No shell interpolation of user queries, paths, generation IDs, or player names.
- Network access is limited to an explicit lyric lookup or an explicit web-search action; wallpaper and application discovery are local.
- Lyrics cache and theme state live in user-writable XDG directories, never in the Nix store.
- Rollback requires a second, unambiguous confirmation and uses the system authentication prompt.
- Live/VM targets keep passwordless test ergonomics; no new passwordless production privilege grants.

## Verification

- Unit tests cover Spotlight parsing, media parsing/failures, lyric parsing/cache behavior, wallpaper discovery and backend selection, palette writing, and generation parsing/confirmation.
- Existing validation covers Python byte-compilation, QML delimiters, Nix structure, JSON/TOML, and referenced files; extend package and Home Manager option indexes for every new declaration.
- CI must pass structural checks, unit tests, `nix flake check --no-build`, the VM closure, and the live ISO build before the version is called ready.

## Deferred, explicitly

Native YouTube Music and Wallpaper Engine clients, depth-masked lock-screen segmentation, local-LLM provider integration, true infinite 2D window coordinates, and Zen Internet installation remain later slices. Their UI entry points are not faked in this version.
