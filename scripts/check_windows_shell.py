#!/usr/bin/env python3
"""Static safety and honesty contracts for the Windows-style shell."""
from __future__ import annotations

import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
QML_DIR = pathlib.Path("dotfiles/quickshell")


def _read(root: pathlib.Path, relative: pathlib.Path, errors: list[str]) -> str:
    path = root / relative
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        errors.append(f"{relative.as_posix()}: required file is missing")
        return ""


def check_repository(root: pathlib.Path = ROOT) -> list[str]:
    errors: list[str] = []
    launcher = _read(root, QML_DIR / "AppLauncher.qml", errors)
    if '"gtk-launch", desktopId' not in launcher:
        errors.append("AppLauncher.qml: desktop IDs must use gtk-launch argv")
    if '"sh", "-c"' in launcher:
        errors.append("AppLauncher.qml: shell interpolation is forbidden")

    settings = _read(root, QML_DIR / "SettingsPanel.qml", errors)
    if "Not installed — no protection active." not in settings:
        errors.append("SettingsPanel.qml: exact antivirus absence state is required")
    for forbidden in ("Scan now", "Real-time protection", "Threat history", "Exclusions"):
        if forbidden in settings:
            errors.append(f"SettingsPanel.qml: unsupported control/copy: {forbidden}")

    start = _read(root, QML_DIR / "StartMenu.qml", errors)
    for required in (
        '["apps", "list"]',
        '"systemctl", "suspend"',
        '"systemctl", "reboot"',
        '"systemctl", "poweroff"',
    ):
        if required not in start:
            errors.append(f"StartMenu.qml: missing {required}")

    hypr = _read(root, QML_DIR / "HyprClients.qml", errors)
    for required in (
        '["hyprctl", "-j", "workspaces"]',
        '["hyprctl", "-j", "activeworkspace"]',
        '["hyprctl", "-j", "clients"]',
        '"dispatch", "focuswindow", "address:" + address',
        '"dispatch", "workspace", String(id)',
        'if (busy)',
    ):
        if required not in hypr:
            errors.append(f"HyprClients.qml: missing {required}")
    if '"sh", "-c"' in hypr:
        errors.append("Hyprland actions must not use a shell")

    pins = _read(root, QML_DIR / "PinnedApps.qml", errors)
    if '"sh", "-c"' in pins or '"hyprctl", "dispatch", "exec", appId' in pins:
        errors.append("PinnedApps.qml: desktop IDs must not be executed through hyprctl")
    if "AppLauncher.launchDesktop(desktopId)" not in pins:
        errors.append("PinnedApps.qml: desktop pins must use desktop launching")
    for required in (
        "DesktopEntries.byId", "DesktopEntries.heuristicLookup",
        "Quickshell.iconPath", "Image {", "modelData.icon",
    ):
        if required not in pins:
            errors.append(f"PinnedApps.qml: missing real-icon support {required}")
    if "charAt(0)" in pins:
        errors.append("PinnedApps.qml: single-letter placeholders are forbidden")

    apps_module = _read(root, pathlib.Path("modules/desktop/apps-and-theming.nix"), errors)
    for required in ("programs.firefox.enable = true;", "papirus-icon-theme", 'name = "Papirus-Dark";'):
        if required not in apps_module:
            errors.append(f"apps-and-theming.nix: missing {required}")
    experience = _read(root, pathlib.Path("modules/desktop/experience.nix"), errors)
    for required in ("userChrome.css", "userContent.css", "toolkit.legacyUserProfileCustomizations.stylesheets"):
        if required not in experience:
            errors.append(f"experience.nix: Firefox profile is missing {required}")

    package = _read(root, pathlib.Path("pkgs/openxplorer/default.nix"), errors)
    for required in (
        "rustPlatform.buildRustPackage", 'version = "2.1.5";',
        "6abbba26cc7fc602f2274e49b0f4466053d9b72c",
        "cargoLock.lockFile", "wrapGAppsHook4", "gtk4", "sqlite", "libsoup_3",
        "gst_all_1.gstreamer", "gst_all_1.gst-plugins-base", "gst_all_1.gst-plugins-good",
        'OX_APP_ID = "io.winspace.Development";', "openxplorer-native",
        "openxplorer-mount-share", "openxplorer-admin-delete", "package_data.py",
        ".openxplorer-wrapped", "io.winspace.Development.desktop", "io.winspace.Development.service",
    ):
        if required not in package:
            errors.append(f"openxplorer/default.nix: missing {required}")
    if not (root / "pkgs/openxplorer/Cargo.lock").is_file():
        errors.append("openxplorer/Cargo.lock: upstream native lockfile is required")
    for required in (
        'releaseDir = "target/${stdenv.hostPlatform.config}/release";',
        '--program "${releaseDir}/openxplorer-native"',
        '--mount-helper "${releaseDir}/openxplorer-mount-share"',
        '--admin-delete "${releaseDir}/openxplorer-admin-delete"',
    ):
        if required not in package:
            errors.append(f"openxplorer/default.nix: Cargo target release path missing {required}")

    file_manager = _read(root, pathlib.Path("modules/desktop/file-manager.nix"), errors)
    for required in (
        "options.eleutheria.desktop.fileManager.enable", "config.aegis.desktop.enable",
        "services.gvfs.enable = true;", "services.udisks2.enable = true;",
        "services.dbus.packages", "cifs-utils", "xdg.mime.defaultApplications",
        '"inode/directory" = "io.winspace.Development.desktop";',
        "xdg.portal.extraPortals", '"org.freedesktop.impl.portal.FileChooser" = [ "gtk" ];',
        "org.freedesktop.FileManager1.service", "--filemanager-service",
    ):
        if required not in file_manager:
            errors.append(f"file-manager.nix: missing {required}")
    flake = _read(root, pathlib.Path("flake.nix"), errors)
    for required in ("./modules/desktop/file-manager.nix", "eleutheria.desktop.fileManager.enable"):
        if required not in flake:
            errors.append(f"flake.nix: missing OpenXplorer wiring {required}")

    for required in ('action === "firefox"', '"action": "firefox"', '"firefox.desktop"'):
        if required not in start:
            errors.append(f"StartMenu.qml: missing Firefox action {required}")
    for required in ('launchDesktop("io.winspace.Development.desktop")', "Browse with OpenXplorer"):
        if required not in start:
            errors.append(f"StartMenu.qml: missing OpenXplorer action {required}")
    pin_file = _read(root, pathlib.Path("dotfiles/nwg-dock-hyprland/pinned"), errors)
    pin_lines = [line.strip() for line in pin_file.splitlines() if line.strip()]
    if pin_lines[:3] != ["io.winspace.Development.desktop", "kitty.desktop", "firefox.desktop"]:
        errors.append("pinned: OpenXplorer, Kitty and Firefox must be the first three pins")

    desktop_module = _read(root, pathlib.Path("modules/desktop/hyprland.nix"), errors)
    if "gradient:'#101d38'-'#070d1b'" not in desktop_module:
        errors.append("hyprland.nix: generated wallpaper must use the dark-blue palette")
    hyprland_session = _read(root, pathlib.Path("dotfiles/hypr/hyprland.conf"), errors)
    if "exec-once = hyprpaper" not in hyprland_session:
        errors.append("hyprland.conf: hyprpaper must launch on boot")
    if "exec, openxplorer" not in hyprland_session:
        errors.append("hyprland.conf: Win+E must launch OpenXplorer")
    shell_module = _read(root, pathlib.Path("modules/desktop/shell-layout.nix"), errors)
    if "QS_ICON_THEME=" not in shell_module:
        errors.append("shell-layout.nix: Quickshell must receive the configured icon theme")

    button = _read(root, QML_DIR / "WindowsButton.qml", errors)
    if '"qs", "-c", "aegis", "ipc", "call", "--", "windows", "toggle", spec.action' not in button:
        errors.append("WindowsButton.qml: parameterized windows IPC requires the -- argument separator")
    overlay = _read(root, QML_DIR / "WindowsShell.qml", errors)
    for required in ("StartMenu", "TaskView", "SettingsPanel", "WipPanel", "IN PROGRESS"):
        if required not in overlay and required != "IN PROGRESS":
            errors.append(f"WindowsShell.qml: missing {required}")
    if "Math.min(700" not in overlay:
        errors.append("WindowsShell.qml: Start panel must fit the Firefox row and power confirmations")
    shell = _read(root, QML_DIR / "shell.qml", errors)
    if 'target: "windows"' not in shell or "WindowsShell" not in shell:
        errors.append("shell.qml: windows IPC target and overlay are required")
    widget_loader = _read(root, QML_DIR / "WidgetLoader.qml", errors)
    if 'kind === "windows"' not in widget_loader or "WindowsButton" not in widget_loader:
        errors.append("WidgetLoader.qml: windows widget mapping is required")
    rpc = _read(root, QML_DIR / "RpcWidget.qml", errors)
    if 'property string zoneEdge' not in rpc or 'anchors.bottom: root.zoneEdge === "bottom" ? parent.top : undefined' not in rpc:
        errors.append("RpcWidget.qml: bottom taskbar popups must open upward")

    utilities = _read(root, pathlib.Path("modules/desktop/utilities.nix"), errors)
    required_packages = {
        "ffmpeg", "fd", "ripgrep", "sqlite", "p7zip", "unzip", "rsync",
        "usbutils", "pciutils", "smartmontools", "nmap", "tcpdump",
        "wireshark", "socat", "mtr", "dig", "whois", "lynis", "openssl",
    }
    for package in sorted(required_packages):
        if package not in utilities:
            errors.append(f"utilities.nix: missing approved package {package}")
    for forbidden in ("clamav", "clamtk", "metasploit", "john", "hashcat"):
        if forbidden in utilities:
            errors.append(f"utilities.nix: forbidden out-of-scope package {forbidden}")

    layout_path = root / "dotfiles/aegis/shell-layout.json"
    try:
        layout = json.loads(layout_path.read_text(encoding="utf-8"))
        zones = layout["zones"]
        if zones["topBar"]["visible"] is not False or zones["dock"]["visible"] is not False:
            errors.append("shell-layout.json: old top bar and dock must be hidden")
        bar = zones["bottomTaskbar"]
        expected_widgets = [
            "windowsStart", "windowsSearch", "windowsTaskView", "pinnedApps",
            "spacer", "tray", "volume", "vpnShield", "clock", "showDesktop",
        ]
        if bar.get("edge") != "bottom" or bar.get("visible") is not True:
            errors.append("bottomTaskbar: visible bottom edge is required")
        if bar.get("floating") is not False or bar.get("exclusive") is not True:
            errors.append("bottomTaskbar: non-floating exclusive geometry is required")
        if not 40 <= int(bar.get("height", 0)) <= 48:
            errors.append("bottomTaskbar: height must be 40–48 pixels")
        if bar.get("widgets") != expected_widgets:
            errors.append("bottomTaskbar: widget order does not match the approved taskbar")
        for widget_id, action in (("windowsStart", "start"), ("windowsSearch", "search"), ("windowsTaskView", "taskview")):
            spec = layout["widgets"].get(widget_id, {})
            if spec.get("kind") != "windows" or spec.get("action") != action:
                errors.append(f"{widget_id}: fixed windows action {action} is required")
        pinned_spec = layout["widgets"].get("pinnedApps", {})
        if pinned_spec.get("fileManagerDesktopId") != "io.winspace.Development.desktop":
            errors.append("pinnedApps: OpenXplorer's stable desktop ID is required")
        if pinned_spec.get("iconTheme") != "Papirus-Dark":
            errors.append("pinnedApps: Papirus-Dark icon theme is required")
        if not 16 <= int(pinned_spec.get("iconSize", 0)) <= 48:
            errors.append("pinnedApps: iconSize must be between 16 and 48 pixels")
    except FileNotFoundError:
        errors.append("dotfiles/aegis/shell-layout.json: required file is missing")
    except (json.JSONDecodeError, KeyError, TypeError, ValueError) as exc:
        errors.append(f"shell-layout.json: invalid Windows taskbar schema: {exc}")
    return errors


def main() -> int:
    errors = check_repository()
    if errors:
        print(f"FAIL — {len(errors)} Windows shell contract regression(s):")
        for error in errors:
            print(f"  ✗ {error}")
        return 1
    print("PASS — Windows shell static contracts.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
