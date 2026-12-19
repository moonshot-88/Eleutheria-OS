# Firefox, Desktop Icons, and Wallpaper Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Migrate runtime storage to `E:` and ship a cloud-built, QEMU-verified candidate with Firefox, real taskbar icons, and a dark-blue wallpaper.

**Architecture:** Runtime artifacts live outside the git repository in one fixed Windows directory. The existing layout-driven Quickshell taskbar resolves icons through native desktop-entry APIs; Nix/Home Manager supplies Firefox, Papirus-Dark, and the generated wallpaper without changing backend internals.

**Tech Stack:** Python 3, Batch, NixOS 26.05, Home Manager, Quickshell/QML, Hyprland, GitHub Actions, QEMU, Pillow.

## Global Constraints

- Keep the git repository on `C:`; all heavy runtime artifacts and future temporary ISO data live in `E:\EleutheriaOS-runtime`.
- Verify all 101 migrated files and five ISOs before deleting only the source runtime directory and launcher.
- Do not rename `aegisd`, `aegis-audit`, or `aegis-experience`.
- Build the ISO only in GitHub Actions; test it read-only at 1920 × 1080 with no hard disk attached.
- Preserve the previous candidate as rollback and keep every existing interaction test green.

---

### Task 1: Runtime migration

**Files:**
- Modify: `download_candidate_iso.py`, `run_windows_shell_pipeline.py`, `verify_windows_shell_candidate.py`, `boot_runtime_candidate.py`
- Modify and relocate: `run_eleutheriaos_candidate.bat`
- Verify: `E:\EleutheriaOS-runtime\migration-manifest.json`

**Interfaces:**
- Produces: every runtime script resolves `RUNTIME` or `output_dir` as `pathlib.Path(r"E:\EleutheriaOS-runtime")`; the launcher resolves ISO/firmware directly beneath `%~dp0`.

- [ ] Wait for `MIGRATION_VERIFIED_FILES=101`, `MIGRATION_VERIFIED_BYTES=25480101419`, and five `VERIFIED_ISO` records.
- [ ] Replace the four `ROOT / "runtime"` assignments with the fixed `E:` path and change launcher paths from `%ROOT%runtime\...` to `%ROOT%...`.
- [ ] Run `python -m py_compile download_candidate_iso.py run_windows_shell_pipeline.py verify_windows_shell_candidate.py boot_runtime_candidate.py` and `cmd.exe //c "E:\EleutheriaOS-runtime\run_eleutheriaos_candidate.bat" --verify-only`; expect the previous candidate's verified hash and exit status 0.
- [ ] Confirm no QEMU process is active, remove exactly the source `runtime` directory and source launcher, and record logical bytes plus `C:` free-space change.

### Task 2: Desktop structural contracts

**Files:**
- Modify: `aegis-os/scripts/check_windows_shell.py`
- Test: `python scripts/check_windows_shell.py`

**Interfaces:**
- Consumes: repository QML, Nix, pin file, and layout JSON.
- Produces: explicit failures for missing Firefox integration, letter placeholders, absent native icon resolution, missing icon theme/size, and non-blue wallpaper.

- [ ] Add assertions that `apps-and-theming.nix` enables Firefox and installs Papirus; the pin file and Start menu contain `firefox.desktop`; `PinnedApps.qml` contains `DesktopEntries`, `Quickshell.iconPath`, and an `Image` delegate but no `charAt(0)` placeholder; the layout declares `Papirus-Dark` and a positive icon size; `hyprland.nix` contains the navy palette; and `hyprland.conf` contains `exec-once = hyprpaper`.
- [ ] Run the check before desktop edits and confirm it fails for the new requirements rather than for unrelated regressions.

### Task 3: Desktop implementation

**Files:**
- Modify: `modules/desktop/apps-and-theming.nix`, `modules/desktop/experience.nix` only if verification shows a profile gap, `modules/desktop/hyprland.nix`, `modules/desktop/shell-layout.nix`
- Modify: `dotfiles/nwg-dock-hyprland/pinned`, `dotfiles/aegis/shell-layout.json`, `dotfiles/quickshell/PinnedApps.qml`, `StartMenu.qml`, `WindowsShell.qml`, `dotfiles/hypr/hyprpaper.conf` comments only

**Interfaces:**
- Consumes: `DesktopEntries.byId(id)`, `DesktopEntries.heuristicLookup(name)`, `Quickshell.iconPath(icon, fallback)`.
- Produces: each merged taskbar entry has `desktopId`, `label`, `icon`, and `clients`; Firefox is available from Start and the third pin.

- [ ] Enable Firefox in the desktop application module while leaving its existing profile and policy block intact.
- [ ] Insert Firefox after Terminal in Start and after Kitty in pins; set Start height to 700 px and update layout icon metadata and service icon-theme environment.
- [ ] Resolve names/icons for pins and running clients, render themed square images, and preserve launch/focus/tooltips/counts. Use `application-x-executable` only as an image fallback.
- [ ] Generate a `#101d38` to `#070d1b` gradient with blue glows and retain `exec-once = hyprpaper`.
- [ ] Run `python scripts/check_windows_shell.py` and `python scripts/validate.py`; expect PASS.

### Task 4: Full validation and source delivery

**Files:**
- Modify only files implicated by a demonstrated validation failure.

- [ ] Run `python scripts/check_options.py`, `python scripts/check_packages.py`, `python scripts/check_hm_options.py`, and `python scripts/check_hyprland_config.py`; expect PASS.
- [ ] Run all `aegisd`, `aegis-audit`, and `aegis-experience` unit suites; expect zero failures.
- [ ] Inspect the diff, ensure internal names and unrelated behavior are unchanged, commit the design, plan, tests, and implementation, and push only `candidate/windows-shell-runtime`.

### Task 5: Cloud build and Full HD proof

**Files:**
- Modify before execution: `verify_windows_shell_candidate.py`
- Produce: new ISO, serial/console logs, Full HD screenshots, and evidence JSON in `E:\EleutheriaOS-runtime`.

**Interfaces:**
- Consumes: the pushed commit's successful GitHub run and one unexpired `eleutheriaos-0.3.0-hyprland-candidate` artifact.
- Produces: hash-verified ISO plus machine-checkable Firefox, taskbar, wallpaper, and interaction evidence.

- [ ] Update Start/power coordinates for the extra row; add a Firefox pin launch and real-client assertion, taskbar-icon crop, `hyprpaper` process/config diagnostics, and an empty-workspace blue-gradient assertion.
- [ ] Start `run_windows_shell_pipeline.py`; require the exact pushed source SHA, successful CI, one artifact, matching ISO SHA-256, and successful QEMU verification.
- [ ] Inspect the Full HD taskbar, Firefox, Start, and wallpaper screenshots. Report source commit, run/artifact IDs, ISO path/size/hash, migration savings, all gates, interactions, screenshots, and any remaining limitations.
