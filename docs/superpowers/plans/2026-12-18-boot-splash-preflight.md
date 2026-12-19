# Boot splash and preflight implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan inline because the owner has explicitly forbidden subagents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a declarative Plymouth boot splash and event-driven preflight gate to EleutheriaOS.

**Architecture:** A Nix package generates Plymouth raster assets and installs a script theme. A reusable `modules/boot/splash.nix` module configures silent boot and a oneshot preflight service. The existing ISO/VM/desktop hosts opt in while preserving Hyprland autologin/greetd behavior.

**Tech Stack:** NixOS 26.05 modules, Plymouth script plugin, Pillow via `python313Packages.pillow`, Python 3 stdlib preflight service, existing Python validation gates.

## Global constraints

- Keep all ISO/QEMU/download artifacts on `E:\EleutheriaOS-runtime`; do not compile the ISO locally.
- Do not commit raw binary PNG assets. The theme package must generate `background.png`, `background-flash.png`, `black.png`, and one transparent PNG per `EleutheriaOS` character during the Nix build.
- The Plymouth script must expose top-level `INIT_DELAY`, `REVEAL_DURATION`, `MIN_BLACKOUT_DURATION`, `FLASH_DURATION`, and `FAIL_DISPLAY_DURATION` constants.
- The service must send exact statuses `PREFLIGHT_START`, `ALL_CLEAR`, `PREFLIGHT_FAIL:<reason>`, and `HANDOFF` through `plymouth update --status=...`.
- `eleutheria.boot.preflight.strictMode` defaults to `false`.
- Preserve `aegisd`, `aegis-audit`, `aegis-experience`, Hyprland, and OpenXplorer behavior.

---

### Task 1: Boot splash contracts and asset generator tests

**Files:**
- Create: `scripts/check_boot_splash.py`
- Create: `scripts/test_boot_splash.py`
- Modify: `scripts/validate.py`

**Interfaces:**
- Produces `check_repository(root: pathlib.Path) -> list[str]`, matching the existing `check_windows_shell.py` convention.
- Produces `scripts/test_boot_splash.py` as an executable unittest suite covering asset generation and preflight pass/fail decisions.
- Consumes: repository files that do not yet exist, so the first run must fail.

- [ ] **Step 1: Write the failing static contract checker**

Create `scripts/check_boot_splash.py` with `check_repository(root)` that fails unless these paths and contracts exist:
- `pkgs/eleutheria-plymouth-theme/default.nix` contains `stdenvNoCC.mkDerivation`, `python313Packages.pillow`, `generate_assets.py`, `background.png`, `background-flash.png`, `black.png`, `glyph-`, `eleutheria.plymouth`, and `eleutheria.script`.
- `pkgs/eleutheria-plymouth-theme/eleutheria.script` contains `Plymouth.SetRefreshFunction`, `Plymouth.SetUpdateStatusFunction`, `INIT_DELAY`, `REVEAL_DURATION`, `MIN_BLACKOUT_DURATION`, `FLASH_DURATION`, `FAIL_DISPLAY_DURATION`, `PREFLIGHT_START`, `ALL_CLEAR`, `PREFLIGHT_FAIL`, `HANDOFF`, `Image.Text`, and `EleutheriaOS`.
- `modules/boot/splash.nix` declares `eleutheria.boot.splash.enable`, `eleutheria.boot.preflight.enable`, `eleutheria.boot.preflight.checks.gpu`, `.firewall`, `.encryption`, `.units`, and `eleutheria.boot.preflight.strictMode`.
- The module contains `boot.plymouth.theme = "eleutheria"`, `boot.initrd.systemd.enable = true`, `boot.consoleLogLevel = 0`, `boot.initrd.verbose = false`, `quiet`, `splash`, `loglevel=3`, `rd.systemd.show_status=false`, `rd.udev.log_level=3`, `udev.log_priority=3`, and `boot.shell_on_fail`.
- The module defines `systemd.services.eleutheria-preflight` with `Type = "oneshot"`, `Before = [` containing `display-manager.service`, `plymouth-quit-wait.service`, and `getty@tty1.service`, and `After = [` containing `local-fs.target` and `systemd-udev-settle.service`.

- [ ] **Step 2: Wire the static checker into validation**

In `scripts/validate.py`, import `check_boot_splash.check_repository` beside the existing Windows shell checker and append its errors. Increment the validation summary with `checked["bootSplash"] = 1`.

- [ ] **Step 3: Write failing asset/preflight tests**

Create `scripts/test_boot_splash.py` as `unittest` tests:
- Import `pkgs/eleutheria-plymouth-theme/generate_assets.py` with `importlib.util.spec_from_file_location` and call `generate_assets(tmpdir)`; assert `background.png` and `background-flash.png` are `2560x1440`, `black.png` is `64x64`, all twelve `glyph-*.png` files exist and have alpha, and PNG bytes begin with `b"\x89PNG"`.
- Import `modules/boot/eleutheria-preflight.py`; fake `send_status`, checks, and sleep to assert pass emits `PREFLIGHT_START`, `ALL_CLEAR`, `HANDOFF` and returns 0; assert failure emits `PREFLIGHT_START`, a status beginning `PREFLIGHT_FAIL:`, optional `HANDOFF`, and returns 1 only in strict mode.

- [ ] **Step 4: Run and verify failure**

Run: `python scripts/validate.py && python scripts/test_boot_splash.py`
Expected: both fail because the package, script, module, and preflight implementation do not exist.

### Task 2: Generated Plymouth theme package

**Files:**
- Create: `pkgs/eleutheria-plymouth-theme/default.nix`
- Create: `pkgs/eleutheria-plymouth-theme/generate_assets.py`
- Create: `pkgs/eleutheria-plymouth-theme/eleutheria.plymouth`
- Create: `pkgs/eleutheria-plymouth-theme/eleutheria.script`

**Interfaces:**
- Produces package `eleutheriaPlymouthTheme` with `$out/share/plymouth/themes/eleutheria/eleutheria.plymouth` and `eleutheria.script`.
- `generate_assets.generate_assets(output_dir: pathlib.Path) -> None` is pure relative to its output directory and uses `FONT_FILE` from the environment with a deterministic local fallback only for tests.

- [ ] **Step 1: Implement the generator**

`generate_assets.py` must use Pillow only. Generate a 2560×1440 diagonal/radial gradient from `#1D267D` toward `#6B78F8`, a brighter flash variant, a 64×64 opaque black overlay, and transparent high-resolution glyphs for every character in `EleutheriaOS` using DejaVu Sans Bold with white fill, wide spacing handled by the Plymouth script, and a soft white glow.

- [ ] **Step 2: Implement the derivation**

`default.nix` is a `stdenvNoCC.mkDerivation` taking `lib`, `stdenvNoCC`, `python313Packages`, and `dejavu_fonts`. It sets `FONT_FILE` to the DejaVu Sans Bold file, builds assets into `build/assets`, and installs them plus `eleutheria.script` and a store-path-substituted `eleutheria.plymouth` into `$out/share/plymouth/themes/eleutheria`.

- [ ] **Step 3: Implement the Plymouth script**

Use full-screen background and black sprites with z-layers; preload each glyph at multiple scale steps so refresh work does not call `Image.Scale` every frame. `INIT` holds the background for `INIT_DELAY`, reveals glyphs left-to-right over `REVEAL_DURATION` with opacity and 1.25×→1.0× scale, `PREFLIGHT_START` shows black for at least `MIN_BLACKOUT_DURATION`, `ALL_CLEAR` shows the flash background and fully assembled text for `FLASH_DURATION`, unknown failure statuses show `EleutheriaOS` plus `Image.Text(status, ...)`, and `HANDOFF` returns to black.

- [ ] **Step 4: Run focused tests**

Run: `python scripts/test_boot_splash.py && python scripts/check_boot_splash.py`
Expected: PASS. If the static checker reports missing module contracts, that belongs to Task 4; do not weaken the checker.

### Task 3: Event-driven preflight service implementation

**Files:**
- Create: `modules/boot/eleutheria-preflight.py`

**Interfaces:**
- Produces functions `send_status(plymouth: str, status: str) -> bool`, `check_gpu(root: pathlib.Path = pathlib.Path("/dev")) -> str | None`, `check_firewall(systemctl: str, nft: str) -> str | None`, `check_encryption(devices: list[str], mapper: pathlib.Path = pathlib.Path("/dev/mapper")) -> str | None`, `check_units(systemctl: str) -> str | None`, and `run(config: dict) -> int`.
- `run()` emits the four Plymouth statuses and returns 0 for pass/non-strict fail and 1 only for strict failure.

- [ ] **Step 1: Implement pure check functions**

GPU check requires at least one `/dev/dri/card*`. Firewall check accepts either an active `nftables.service` or `firewall.service` plus a non-empty `nft list ruleset`. Encryption check requires every configured `/dev/mapper/<name>` node. Unit check rejects any `systemctl --failed --no-legend --plain` output.

- [ ] **Step 2: Implement `run(config)`**

Send `PREFLIGHT_START`; execute enabled checks; on success send `ALL_CLEAR`, wait `flash_hold`, send `HANDOFF`, return 0. On failure send `PREFLIGHT_FAIL:<short reason>`, log full command context, wait `fail_hold`, return 1 in strict mode or send `HANDOFF` and return 0 otherwise.

- [ ] **Step 3: Run focused tests**

Run: `python scripts/test_boot_splash.py`
Expected: all asset and preflight tests PASS.

### Task 4: Reusable NixOS module and host wiring

**Files:**
- Create: `modules/boot/splash.nix`
- Modify: `flake.nix`
- Modify: `hosts/aegis-iso/default.nix`
- Modify: `hosts/aegis-vm/default.nix`
- Modify: `hosts/aegis-desktop/default.nix`
- Modify: `scripts/check_options.py`
- Modify: `scripts/check_packages.py`

**Interfaces:**
- Consumes `pkgs.callPackage ../../pkgs/eleutheria-plymouth-theme/default.nix { }`.
- Consumes `modules/boot/eleutheria-preflight.py` via `pkgs.writeScriptBin`.
- Produces enabled `eleutheria-preflight.service` and Plymouth theme `eleutheria` on all three hosts.

- [ ] **Step 1: Implement `modules/boot/splash.nix`**

Declare the splash/preflight option tree. Configure Plymouth and silent boot with `lib.mkAfter` for kernel parameters. Build a preflight CLI with explicit store paths for `plymouth`, `systemctl`, and `nft`, plus toggles and expected LUKS mapper names from `config.boot.initrd.luks.devices`. Add a `Type=oneshot`, `RemainAfterExit=true` service ordered before display-manager, `plymouth-quit-wait`, and `getty@tty1`, after local filesystem/device settle and enabled firewall/network units. Use `onFailure = [ "emergency.target" ]` only when strict mode is enabled.

- [ ] **Step 2: Wire the module and defaults**

Import `./modules/boot/splash.nix` in `flake.nix` `commonModules`. In the shared inline module set `eleutheria.boot.splash.enable = lib.mkDefault true;` and `eleutheria.boot.preflight.enable = lib.mkDefault true;`. Add an explicit splash-enable line in each of `hosts/aegis-iso/default.nix`, `hosts/aegis-vm/default.nix`, and `hosts/aegis-desktop/default.nix` so host ownership is visible.

- [ ] **Step 3: Update option/package gates**

Add to `scripts/check_options.py`: `boot.plymouth.enable`, `boot.plymouth.theme`, `boot.plymouth.themePackages`, `boot.consoleLogLevel`, and `boot.initrd.verbose`. Add to `scripts/check_packages.py`: `plymouth`, `dejavu_fonts`, `python313Packages.python`, and `python313Packages.pillow`.

- [ ] **Step 4: Run focused contracts**

Run: `python scripts/check_boot_splash.py && python scripts/check_options.py && python scripts/check_packages.py`
Expected: PASS.

### Task 5: Full local validation and commit

**Files:**
- Modify: `.github/workflows/candidate.yml`
- Modify: repository files from Tasks 1–4

- [ ] **Step 1: Add the new unit test to CI**

In `.github/workflows/candidate.yml`, add `python3 scripts/test_boot_splash.py` to the existing daemon/audit/experience unit-test step.

- [ ] **Step 2: Run all local gates**

Run:
```bash
python scripts/validate.py
python scripts/check_options.py
python scripts/check_packages.py
python scripts/check_hm_options.py
python scripts/check_hyprland_config.py
python scripts/check_quickshell_config.py
python scripts/test_boot_splash.py
python -m unittest discover -s services/aegisd/tests
python -m unittest discover -s tools/aegis-audit/tests
python -m unittest discover -s tools/aegis-experience/tests
git diff --check
```
Expected: all pass with zero structural errors and 99 pre-existing unit tests plus the new boot splash tests.

- [ ] **Step 3: Review the diff and commit**

Confirm the diff contains only the boot splash/preflight files plus intended validation/workflow updates. Commit with message `feat: add event-driven boot splash and preflight` and push `candidate/windows-shell-runtime`.

### Task 6: Cloud ISO build, download, and QEMU evidence

**Files:**
- Modify: `C:\Users\anish\OneDrive\Documents\kimi\tasks\2026-11-22\02-06-42-ff2e99f1\verify_windows_shell_candidate.py`
- Modify: `C:\Users\anish\OneDrive\Documents\kimi\tasks\2026-11-22\02-06-42-ff2e99f1\run_windows_shell_pipeline.py` only if new evidence keys must flow through the pipeline

- [ ] **Step 1: Extend the runtime verifier**

Boot the exact candidate ISO in QEMU at 1920×1080. Capture timed screenshots during boot, verify the Plymouth theme package and preflight service exist in the guest, and require journal evidence for `PREFLIGHT_START`, `ALL_CLEAR`, `HANDOFF`, and a clean handoff into Hyprland. Preserve the existing OpenXplorer/Firefox/icon/wallpaper checks.

- [ ] **Step 2: Verify normal and failure overlays**

Normal boot: inspect screenshots and guest journal for the gradient reveal, black preflight phase, flash phase, second black phase, and desktop handoff. Controlled failure: boot with a temporary kernel parameter or injected preflight condition that fails one check, capture `PREFLIGHT_FAIL:<reason>` and the rendered `Image.Text` overlay, then confirm non-strict mode continues.

- [ ] **Step 3: Run pipeline and verify artifacts**

Run `python -u run_windows_shell_pipeline.py` with logs/screenshots under `E:\EleutheriaOS-runtime`. Require a successful GitHub Actions run, one unexpired candidate artifact, a SHA-256-verified ISO, successful QEMU verification, and screenshot files before reporting ready.
