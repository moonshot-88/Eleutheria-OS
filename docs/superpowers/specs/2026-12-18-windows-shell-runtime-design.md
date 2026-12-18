# EleutheriaOS Windows Shell Runtime — Design

Date: 2026-12-18
Status: Approved by the owner on 2026-12-18

## Goal

Replace the current macOS-like top bar and floating dock with a working Windows-10-style bottom taskbar while preserving EleutheriaOS's Hyprland compositor, custom Quickshell interface, relocatable layout schema, and local backends. Add an honest antivirus-settings destination without installing an antivirus engine. Install a focused set of media, file, hardware, network, and defensive-security terminal utilities. Unfinished surfaces must identify themselves as **IN PROGRESS** rather than simulate working features.

## Architecture

Keep exactly one compositor and one primary shell:

- **Hyprland** owns windows, workspaces, focus, keyboard bindings, and compositor effects.
- **Quickshell** owns the taskbar, Start menu, Task View, settings surface, and WIP panels.
- **`aegisd`** remains the telemetry, audio, process, and OpSec daemon. The new taskbar does not duplicate those APIs.
- **`aegis-experience`** owns installed-application discovery and argv/JSON application records shared with Spotlight.
- **Home Manager and NixOS modules** install packages and configuration. No build or activation step downloads utility payloads.

KDE is not added as a second desktop. Caelestia is not added as a second shell. Individual KDE applications remain installable later without changing this architecture.

## Taskbar and layout

Create one `bottomTaskbar` layout zone and hide the old `topBar` and `dock` zones. The taskbar is full-width, bottom-anchored, non-floating, approximately 40–48 pixels high, and uses the existing dark theme tokens with square or lightly rounded controls.

Left-to-right order:

1. **Eleutheria Start** — a custom Eleutheria identity, not a copied Microsoft logo.
2. **Search** — opens the Search WIP panel.
3. **Task View** — opens real workspaces and windows.
4. **Pinned and running applications** — pins first, then unpinned running windows; activation indicators identify running applications.
5. **Flexible spacer**.
6. **System tray, volume, network/OpSec status, clock, and show-desktop strip**.

The layout remains data-driven through `shell-layout.json`. New `kind: "windows"` buttons carry only a fixed action name. Widget loading maps those actions to QML components; backend APIs do not depend on taskbar geometry.

## Start menu

A bottom-left Quickshell surface provides:

- **Files:** launch Thunar through the desktop application system.
- **Terminal:** launch Kitty.
- **All Apps:** list real installed `.desktop` applications returned by `aegis-experience apps list`.
- **Settings:** open the EleutheriaOS settings surface; its Antivirus category is always available.
- **Lock:** invoke the existing `aegis-lock` command.
- **Power:** reveal explicit Sleep, Restart, Shut Down, and Cancel controls. Sleep uses `systemctl suspend`; Restart and Shut Down require a second confirmation before invoking `systemctl reboot` or `systemctl poweroff`.

Application launch arguments remain arrays. Desktop-entry field codes are removed by the existing parser, terminal applications are wrapped in Kitty, and no application name or user input is interpolated into a shell command. Existing `.desktop` pins are launched through the desktop application system rather than treating the desktop filename as an executable.

## Task View and running applications

Quickshell queries Hyprland with fixed argv commands:

- `hyprctl -j workspaces`
- `hyprctl -j activeworkspace`
- `hyprctl -j clients`

Task View groups real clients by workspace, shows empty workspaces honestly, activates a selected window with its Hyprland address, and provides workspace switching. The taskbar application model merges these clients with the existing pin list. A running application's button focuses the first client for that application in the current Hyprland model; a pinned application with no running client launches it. Duplicate clients are represented by a count rather than fabricated separate applications.

Polling must not overlap a previous unfinished request. Invalid or unavailable Hyprland JSON leaves the last valid model intact and shows a concise unavailable state instead of clearing the taskbar or displaying fake windows.

## WIP and settings surfaces

One reusable `WipPanel.qml` displays a black panel with a title, **IN PROGRESS**, a short factual explanation, and a Close control. Search opens it with wording equivalent to:

> Search is in progress. Local-LLM and system-wide search integration are not connected yet.

Other unfinished entry points reuse this component. No WIP panel contains an enabled control that pretends to perform the deferred function.

`SettingsPanel.qml` provides a persistent **Antivirus** category containing exactly this security state:

> **Not installed — no protection active.**

It explains that EleutheriaOS currently ships no antivirus engine and that scanning and real-time protection are planned for a later version. Scan, threat-history, exclusion, and protection controls are absent in this version; only factual status text and navigation controls are shown. No antivirus package, background scanner, or virus-definition updater is introduced by this work.

## Terminal utilities

Install only verified NixOS 26.05 attributes in a focused desktop utilities module:

- Media and files: `ffmpeg`, `fd`, `ripgrep`, `sqlite`, `p7zip`, `unzip`, `rsync`.
- Hardware and storage diagnostics: `usbutils`, `pciutils`, `smartmontools`.
- Network inspection and defensive analysis: `nmap`, `tcpdump`, `wireshark`, `socat`, `mtr`, `dig`, `whois`, `lynis`, `openssl`.

These tools do not receive new blanket passwordless privileges. Existing NixOS capture/device permissions remain authoritative. Exploit frameworks, password crackers, and antivirus engines are outside this slice. Installation of a diagnostic tool does not imply that every privileged capture mode works without authorization.

## Data flow and component boundaries

1. `WindowsButton.qml` sends a fixed `windows` IPC action such as `start`, `search`, `taskview`, or `settings`.
2. `WindowsShell.qml` owns overlay visibility, focus, Escape dismissal, and view switching.
3. `StartMenu.qml`, `TaskView.qml`, `SettingsPanel.qml`, and `WipPanel.qml` render only their own surface.
4. `HyprClients.qml` supplies normalized window/workspace records for Task View and running-application controls.
5. `aegis-experience apps list` returns `{ "applications": [...] }` inside the existing `{ ok, data, error }` envelope. It reuses Spotlight's desktop-file discovery instead of creating a second parser.
6. Existing RPC widgets continue to call `aegisd` for volume and OpSec status. Start and Task View do not route Hyprland operations through `aegisd`.

Each component has one purpose and can be structurally checked independently. The layout JSON controls placement; QML controls interaction; Python owns desktop-entry parsing; Hyprland remains the source of truth for windows.

## Error handling and security

- Backend and Hyprland failures produce visible, concise status text and never fabricated success.
- Start menu power actions require confirmation and no arbitrary command input.
- No new sudo rule, mount-namespace relaxation, exploit tooling, antivirus engine, or hidden network service is part of this feature.
- The earlier daemon privilege repair remains separate: its unprivileged user, memory cap, exact sudo allowlist, and absolute tool paths must remain intact.
- WIP text is a state explanation, not an error or a promise that a backend is running.
- Existing rollback ISOs and the user's real `eleutheria.qcow2` remain untouched during verification.

## Verification

Test-first behavior additions cover `apps list`, argument handling, desktop-entry launch records, layout invariants, and the honest antivirus/WIP declarations. QML interaction is verified on the exact resulting ISO rather than inferred from source inspection.

The release gate is:

1. `bash scripts/validate.sh` and `python -m unittest discover -s tools/aegis-experience/tests -v` pass.
2. Every new Nix package attribute and option path passes the repository indexes.
3. GitHub CI completes the VM checks and candidate ISO build successfully.
4. The exact downloaded artifact has a recorded filename, byte count, and SHA-256 before boot.
5. An isolated QEMU run with no writable or physical disk verifies Hyprland, empty `hyprctl configerrors`, active shell/daemon services, and real audio/network RPC responses.
6. Graphical captures show the bottom taskbar, working Start and All Apps, real Task View, Search WIP, and Antivirus **Not installed — no protection active** state.
7. Start launches Files and Terminal, pinned applications launch, running-window focus works, Task View switches focus/workspace, Escape/Close dismisses panels, and power confirmation can be cancelled safely.
8. Any unverified action or remaining defect is named explicitly in delivery; source checks alone do not qualify the version as ready.

## Deferred

Local-LLM search, system-wide indexed search, a real antivirus engine, virus definitions, scan history, threat remediation, pixel-identical Microsoft assets, and deeper filesystem isolation through a future dedicated privileged helper remain later slices.
