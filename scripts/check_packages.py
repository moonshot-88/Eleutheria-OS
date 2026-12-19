#!/usr/bin/env python3
"""Verify every nixpkgs attribute used by AegisOS against the official
nixos-26.05 packages.json (downloaded to scripts/packages.json.br).

A typo'd or renamed attribute (rofi-wayland, pkgs.xfce.thunar-*) is a hard
evaluation failure — this catches it without a Nix store.
"""

from __future__ import annotations

import json
import pathlib
import sys

try:
    import brotli
except ImportError:
    sys.exit("pip install brotli first")

src = pathlib.Path("scripts/packages.json.br")
if not src.exists():
    sys.exit("packages.json.br not found — run scripts/validate.sh first")

pkgs = json.loads(brotli.decompress(src.read_bytes()))["packages"]
print(f"loaded {len(pkgs)} packages from {src}")

# Every pkgs.* attribute referenced across the repository.
USED = [
    # fonts
    "inter", "jetbrains-mono", "noto-fonts", "noto-fonts-color-emoji",
    "dejavu_fonts", "plymouth", "nftables",
    "python313Packages.python", "python313Packages.pillow",
    "font-awesome", "nerd-fonts.symbols-only",
    # hypr ecosystem
    "hyprland", "hyprlock", "hypridle", "hyprpaper", "hyprpicker",
    "hyprshot", "polkit_gnome", "tuigreet",
    # wayland / desktop tools
    "wl-clipboard", "wl-clip-persist", "cliphist", "grim", "slurp",
    "satty", "swappy", "brightnessctl", "playerctl", "pamixer",
    "jq", "libnotify", "imagemagick",
    # bar / dock / launcher
    "waybar", "nwg-dock-hyprland", "rofi", "pavucontrol", "pulseaudio",
    "networkmanagerapplet", "wlogout",
    # apps
    "kitty", "btop", "mission-center", "vscodium", "nemo",
    "wl-clipboard-rs", "papirus-icon-theme", "adw-gtk3", "bibata-cursors",
    "libsForQt5.qt5ct", "qt6Packages.qt6ct", "lxqt.pavucontrol-qt", "imv", "mpv",
    "zathura", "fastfetch", "file-roller", "adwaita-qt",
    "awww", "matugen", "mpvpaper", "easyeffects", "cava", "unimatrix",
    "starship", "fish", "firefox", "nvd", "xdg-utils", "gtk3",
    "thunar-archive-plugin", "thunar-media-tags-plugin", "thunar-volman",
    # native OpenXplorer package and filesystem integration
    "cifs-utils", "libsoup_3", "gtk4", "glib", "glib-networking", "pkg-config",
    "wrapGAppsHook4", "python3", "desktop-file-utils", "appstream",
    "hicolor-icon-theme", "gst_all_1.gstreamer", "gst_all_1.gst-plugins-base",
    "gst_all_1.gst-plugins-good", "gvfs",
    # desktop media / diagnostics / defensive analysis
    "ffmpeg", "fd", "ripgrep", "sqlite", "p7zip", "unzip", "rsync",
    "usbutils", "pciutils", "smartmontools",
    "nmap", "tcpdump", "wireshark", "socat", "mtr", "dig", "whois", "lynis", "openssl",
    # browser / sandbox
    "librewolf", "firejail", "bubblewrap", "usbguard", "usbguard-notifier",
    # security / storage
    "apparmor-utils", "apparmor-profiles", "audit", "btrfs-progs",
    "compsize", "snapper", "snapper-gui", "cryptsetup",
    # network opsec
    "tor", "torsocks", "nyx", "dbus",
    # installer / iso toolkit
    "gparted", "parted", "gptfdisk", "sbctl", "arch-install-scripts",
    "git", "vim",
    # kernel / misc (linux_hardened was REMOVED upstream before 26.05 —
    # AegisOS hardens the stock kernel via boot params + kconfig overlay)
    "linuxPackages.kernel", "nixfmt", "thunar",
    # ---- Phase 2: shell / daemon ----
    "quickshell", "util-linux", "iproute2", "kmod", "coreutils", "findutils",
    "networkmanager", "dnscrypt-proxy", "wireguard-tools", "nftables",
    # ---- Phase 2: performance ----
    "ananicy-cpp", "ananicy-rules-cachyos", "scx.full",
    # ---- Phase 2: anti-tracking / compartments ----
    "mat2", "exiftool", "opensnitch", "opensnitch-ui", "cage",
    # ---- Phase 2: windows apps ----
    "wine64Packages.stagingFull", "proton-ge-bin", "bottles",
    "dxvk", "vkd3d-proton", "winetricks", "gamescope",
]

missing = [p for p in USED if p not in pkgs]
if missing:
    print("\nMISSING from nixos-26.05 package index:")
    for m in missing:
        print(f"  ✗ {m}")
    sys.exit(1)
print(f"PASS — all {len(USED)} package attributes exist in nixos-26.05.")
