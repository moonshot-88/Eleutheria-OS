# Firefox, Desktop Icons, and Wallpaper Design

## Goal

Deliver a new EleutheriaOS candidate with Firefox installed and pinned, real application icons for pinned and running taskbar entries, and a dark-blue wallpaper loaded on boot. Preserve the rollback ISO and all existing `aegis` internal names.

## Runtime storage

Keep the git repository in its current workspace. Move only the workspace `runtime` directory and `run_eleutheriaos_candidate.bat` to `E:\EleutheriaOS-runtime`. Verify every copied file by SHA-256 before deletion, then point downloads, partial downloads, firmware, logs, screenshots, evidence, and QEMU invocations at that directory. Do not touch unrelated files or directories.

## Desktop integration

- Explicitly enable Home Manager Firefox in `modules/desktop/apps-and-theming.nix`; retain the existing default profile, telemetry policies, `userChrome.css`, and `userContent.css` in `experience.nix`.
- Add `firefox.desktop` after `kitty.desktop` in the shared pin file and add a Firefox Start-menu action after Terminal.
- Increase the Start panel to 700 px at Full HD so every existing power and confirmation action remains reachable. Update the interaction coordinates accordingly.
- Keep Papirus-Dark installed and pass `QS_ICON_THEME=Papirus-Dark` to the Quickshell service. Add `iconTheme` and `iconSize` to the `pinnedApps` layout widget so presentation remains layout-driven.

## Icon resolution

Use Quickshell's documented `DesktopEntries.byId()` / `heuristicLookup()` and `Quickshell.iconPath()` APIs. Resolve a desktop entry's display name and icon for both pinned entries and running Hyprland clients. Render square `Image` sources at the configured icon size, preserving aspect ratio. Use the themed `application-x-executable` icon when no application-specific icon exists; never render letter placeholders. Preserve `AppLauncher.launchDesktop`, `HyprClients.focusClient`, running counts, and hover tooltips.

## Wallpaper

Retain `hyprpaper` as the only boot wallpaper provider and its existing `exec-once` launch. Change the generated 3840 × 2160 gradient to dark navy with restrained blue glows. No downloaded asset or runtime network access is required.

## Verification

Add structural checks before implementation and prove they fail on the old source. Run all existing structural, option, package, Home Manager, Hyprland, and unit-test gates. Extend QEMU verification before launching the pipeline so it checks Firefox's real Hyprland client, captures the taskbar icon region, verifies `hyprpaper`, and samples an empty workspace for a non-black blue-dominant gradient. Build only in GitHub Actions, download the new ISO to `E:`, verify its hash, and test at 1920 × 1080 with a read-only ISO and no attached hard disk.

## Explicit non-goals

No `aegisd`, `aegis-audit`, or `aegis-experience` rename; no local ISO build; no new desktop framework; no search/LLM implementation; no deletion outside the verified migration scope.
