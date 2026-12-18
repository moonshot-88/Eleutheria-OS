#!/usr/bin/env python3
"""Regression checks for the Hyprland 0.55 legacy-configuration migration.

This is deliberately lightweight enough to run on Windows without Nix. The
candidate CI workflow additionally runs Hyprland's own --verify-config against
the exact Nix-generated file and package used by the ISO.
"""

from __future__ import annotations

import pathlib
import sys


ROOT = pathlib.Path(__file__).resolve().parent.parent
CONFIG = pathlib.Path("dotfiles/hypr/hyprland.conf")


def _code_lines(text: str):
    """Yield (line number, config text) with comments removed."""
    for number, raw in enumerate(text.splitlines(), start=1):
        line = raw.split("#", 1)[0].strip()
        if line:
            yield number, line


def check_config(text: str) -> list[str]:
    """Return compatibility errors for one legacy Hyprland configuration."""
    errors: list[str] = []
    sections: list[str] = []
    entries: list[tuple[str, str, str, int]] = []
    layers: list[dict[str, str]] = []

    for number, line in _code_lines(text):
        if line.endswith("{"):
            section = line[:-1].strip()
            sections.append(section)
            if section == "layerrule":
                layers.append({})
            continue
        if line == "}":
            if not sections:
                errors.append(f"line {number}: unexpected closing brace")
            else:
                sections.pop()
            continue
        if "=" not in line:
            continue

        key, value = (part.strip() for part in line.split("=", 1))
        path = ":".join([*sections, key])
        entries.append((path, key, value, number))
        if sections and sections[-1] == "layerrule":
            layers[-1][key] = value

    if sections:
        errors.append(f"unclosed configuration block: {sections[-1]}")

    forbidden = {
        "dwindle:pseudotile": "global dwindle pseudotile was removed; keep per-window pseudo instead",
        "misc:vfr": "vfr moved to debug:vfr",
        "gestures:workspace_swipe": "replace with gesture = 3, horizontal, workspace",
        "gestures:workspace_swipe_fingers": "finger count now belongs to the gesture declaration",
    }
    for path, key, value, number in entries:
        if path in forbidden:
            errors.append(f"line {number}: {path}: {forbidden[path]}")
        if path == "layerrule:ignorealpha":
            errors.append(f"line {number}: layerrule ignorealpha was renamed to ignore_alpha")
        if key.startswith("bind"):
            fields = [field.strip() for field in value.split(",")]
            if len(fields) >= 3 and fields[2] == "togglesplit":
                errors.append(f"line {number}: togglesplit must be sent through layoutmsg")

    required = {
        "debug:vfr": "true",
        "gesture": "3, horizontal, workspace",
        "gestures:workspace_swipe_distance": "250",
        "gestures:workspace_swipe_min_speed_to_force": "20",
        "decoration:blur:ignore_opacity": "true",
        "decoration:blur:popups_ignorealpha": "0.2",
    }
    for path, expected in required.items():
        if not any(item_path == path and value == expected for item_path, _, value, _ in entries):
            errors.append(f"missing required setting: {path} = {expected}")

    binds = {
        ",".join(field.strip() for field in value.split(","))
        for path, key, value, _ in entries
        if path == "bind" and key == "bind"
    }
    for expected in (
        "$mainMod,J,layoutmsg,togglesplit",
        "$mainMod,P,pseudo,",
        "$mainMod,LEFT,exec,aegis-aerosnap left",
        "$mainMod,RIGHT,exec,aegis-aerosnap right",
        "$mainMod,UP,exec,aegis-aerosnap maximize",
        "$mainMod,DOWN,exec,aegis-aerosnap restore",
    ):
        if expected not in binds:
            errors.append(f"missing preserved binding: bind = {expected}")

    expected_layers = {
        "blur-waybar": ("waybar", "0.2"),
        "blur-rofi": ("rofi", "0.1"),
        "blur-dock": ("nwg-dock", "0.1"),
        "blur-eleutheria-glass": ("quickshell", "0.12"),
    }
    actual_layers = {
        layer.get("name", ""): (
            layer.get("match:namespace", ""),
            layer.get("ignore_alpha", ""),
        )
        for layer in layers
    }
    for name, (namespace, alpha) in expected_layers.items():
        if actual_layers.get(name) != (namespace, alpha):
            errors.append(
                f"layer rule {name} must use ignore_alpha = {alpha} for {namespace}"
            )

    return errors


def check_repository(root: pathlib.Path = ROOT) -> list[str]:
    """Check the authoritative config, session startup and Aero Snap wiring."""
    config_path = root / CONFIG
    config_text = config_path.read_text(encoding="utf-8")
    errors = [f"{CONFIG}: {error}" for error in check_config(config_text)]

    code_lines = [line for _, line in _code_lines(config_text)]
    session_target = "exec-once = systemctl --user start graphical-session.target"
    if session_target not in code_lines:
        errors.append(f"{CONFIG}: non-UWSM sessions must start graphical-session.target")
    elif "exec-once = dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE" in code_lines:
        if code_lines.index(session_target) < code_lines.index("exec-once = dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE HYPRLAND_INSTANCE_SIGNATURE"):
            errors.append(f"{CONFIG}: graphical-session.target must start after session environment import")

    shell_module = (root / "modules/desktop/shell-layout.nix").read_text(encoding="utf-8")
    unit_section = shell_module.split("Service = {", 1)[0]
    unit_after = next((line for line in unit_section.splitlines() if "After =" in line), "")
    if '"aegisd.service"' not in unit_after:
        errors.append("modules/desktop/shell-layout.nix: aegisd ordering belongs in the Unit section")
    if "After =" in shell_module.split("Service = {", 1)[1].split("};", 1)[0]:
        errors.append("modules/desktop/shell-layout.nix: systemd ignores After in the Service section")

    daemon_module = (root / "modules/desktop/aegisd.nix").read_text(encoding="utf-8")
    if 'ProtectSystem = "strict";' in daemon_module and 'ReadWritePaths = [ "%t" ];' not in daemon_module:
        errors.append("modules/desktop/aegisd.nix: strict hardening must leave the user runtime directory writable for aegisd.sock")
    if "NoNewPrivileges = true;" in daemon_module:
        errors.append("modules/desktop/aegisd.nix: NoNewPrivileges blocks the exact allow-listed sudo probes")
    if "pkgs.pulseaudio" not in daemon_module:
        errors.append("modules/desktop/aegisd.nix: audio.state requires the pactl client from pulseaudio")

    experience = (root / "dotfiles/quickshell/Experience.qml").read_text(encoding="utf-8")
    if "    Keys.onEscapePressed: root.hide()\n}" in experience:
        errors.append("dotfiles/quickshell/Experience.qml: Keys handlers cannot attach to a non-Item PanelWindow")
    if "focus: root.visible" not in experience:
        errors.append("dotfiles/quickshell/Experience.qml: the visible panel content must own keyboard focus")
    if "aegisShellTheme" not in shell_module or '"colors": {}' not in shell_module:
        errors.append("modules/desktop/shell-layout.nix: create a writable empty palette before Quickshell starts")
    if "lib.hm.dag" in shell_module or "config.lib.dag.entryAfter" not in shell_module:
        errors.append("modules/desktop/shell-layout.nix: Home Manager DAG helpers come from the user module's config.lib.dag")

    snap = (root / "scripts/aerosnap.sh").read_text(encoding="utf-8")
    for dispatcher in ("setfloating", "settiled", "resizewindowpixel", "movewindowpixel"):
        if dispatcher not in snap:
            errors.append(f"scripts/aerosnap.sh: missing {dispatcher} dispatcher")

    module = (root / "modules/desktop/hyprland.nix").read_text(encoding="utf-8")
    package_wiring = '(writeScriptBin "aegis-aerosnap" (builtins.readFile ../../scripts/aerosnap.sh))'
    if package_wiring not in module:
        errors.append("modules/desktop/hyprland.nix: aegis-aerosnap is not packaged from scripts/aerosnap.sh")
    for dependency in ("hyprland", "jq"):
        if not any(line.strip() == dependency or line.strip().startswith(f"{dependency} #") for line in module.splitlines()):
            errors.append(f"modules/desktop/hyprland.nix: missing Aero Snap dependency {dependency}")

    return errors


def main() -> int:
    errors = check_repository()
    if errors:
        print(f"FAIL — {len(errors)} Hyprland regression(s):")
        for error in errors:
            print(f"  ✗ {error}")
        return 1
    print("PASS — Hyprland 0.55 compatibility and Aero Snap wiring checks passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
