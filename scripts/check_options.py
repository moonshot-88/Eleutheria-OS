#!/usr/bin/env python3
"""Verify every NixOS option path used by AegisOS against the official
nixos-26.05 options.json (downloaded to /tmp/options.json.br or ./options.json).

This catches renamed/removed options — the class of error a syntax check
cannot see. External module options (lanzaboote, impermanence, home-manager,
aegis.*) are listed separately and skipped by design.
"""

from __future__ import annotations

import json
import pathlib
import sys

try:
    import brotli
except ImportError:
    sys.exit("pip install brotli first")

candidates = [
    pathlib.Path("/tmp/options.json.br"),
    pathlib.Path("options.json.br"),
    pathlib.Path("scripts/options.json.br"),
]
src = next((p for p in candidates if p.exists()), None)
if src is None:
    sys.exit("options.json.br not found")

data = json.loads(brotli.decompress(src.read_bytes()))
print(f"loaded {len(data)} options from {src}")

# Every NixOS (nixpkgs) option path used anywhere in this repository.
# Prefixes match whole subtrees (e.g. "services.openssh" covers .settings.*).
USED = [
    # boot / kernel
    "boot.loader.efi.canTouchEfiVariables", "boot.loader.efi.efiSysMountPoint",
    "boot.loader.systemd-boot.enable", "boot.loader.systemd-boot.configurationLimit",
    "boot.loader.timeout", "boot.initrd.systemd.enable", "boot.initrd.systemd.services",
    "boot.initrd.luks.devices", "boot.initrd.availableKernelModules",
    "boot.initrd.kernelModules", "boot.kernelModules", "boot.kernelPackages",
    "boot.kernelParams", "boot.kernel.sysctl", "boot.blacklistedKernelModules",
    "boot.plymouth.enable", "boot.plymouth.theme", "boot.plymouth.themePackages",
    "boot.consoleLogLevel", "boot.initrd.verbose",
    # storage
    "zramSwap.enable", "zramSwap.algorithm", "zramSwap.memoryPercent", "zramSwap.priority",
    "services.btrfs.autoScrub.enable", "services.btrfs.autoScrub.interval",
    "services.btrfs.autoScrub.fileSystems",
    "services.snapper.snapshotInterval", "services.snapper.cleanupInterval",
    "services.snapper.configs",
    "fileSystems", "swapDevices",
    # security
    "security.apparmor.enable", "security.apparmor.killUnconfinedConfinables",
    "security.apparmor.packages", "security.auditd.enable", "security.audit.enable",
    "security.audit.rules", "security.protectKernelImage", "security.forcePageTableIsolation",
    "security.unprivilegedUsernsClone", "security.polkit.enable", "security.rtkit.enable",
    "security.sudo.extraConfig", "security.sudo.wheelNeedsPassword",
    "security.pam.services", "systemd.coredump.enable",
    # network
    "networking.hostName", "networking.networkmanager.enable", "networking.networkmanager.dns",
    "networking.networkmanager.wifi.powersave",
    "networking.networkmanager.wifi.scanRandMacAddress",
    "networking.networkmanager.settings",
    "networking.nameservers", "networking.nftables.enable", "networking.nftables.tables",
    "networking.firewall.enable", "networking.firewall.allowPing",
    "networking.firewall.logRefusedConnections", "networking.firewall.logRefusedPackets",
    "networking.firewall.allowedTCPPorts", "networking.firewall.allowedUDPPorts",
    "networking.wireless.enable", "networking.wg-quick.interfaces",
    "services.resolved.enable", "services.dnscrypt-proxy.enable", "services.dnscrypt-proxy.settings",
    "services.tor.enable", "services.tor.openFirewall", "services.tor.client", "services.tor.settings",
    # usbguard / firejail
    "services.usbguard.enable", "services.usbguard.implicitPolicyTarget",
    "services.usbguard.presentDevicePolicy", "services.usbguard.insertedDevicePolicy",
    "services.usbguard.IPCAllowedUsers", "services.usbguard.IPCAllowedGroups",
    "services.usbguard.presentControllerPolicy",
    "programs.firejail.enable", "programs.firejail.wrappedBinaries",
    # desktop plumbing
    "programs.hyprland.enable", "programs.hyprland.xwayland.enable", "programs.hyprland.withUWSM",
    "services.greetd.enable", "services.greetd.settings", "services.getty.autologinUser",
    "xdg.portal.enable", "xdg.portal.extraPortals", "xdg.portal.config",
    "services.pipewire.enable", "services.pipewire.alsa.enable", "services.pipewire.alsa.support32Bit",
    "services.pipewire.pulse.enable", "services.pipewire.wireplumber.enable",
    "services.pulseaudio.enable", "services.gnome.gnome-keyring.enable",
    "environment.sessionVariables", "environment.systemPackages", "environment.etc",
    "fonts.enableDefaultPackages", "fonts.packages", "fonts.fontconfig.defaultFonts",
    "programs.thunar.enable", "programs.thunar.plugins", "services.gvfs.enable",
    "services.gvfs.package", "services.udisks2.enable", "services.dbus.packages",
    "services.tumbler.enable", "programs.zsh.enable",
    # hardware
    "hardware.cpu.amd.updateMicrocode", "hardware.cpu.intel.updateMicrocode",
    "hardware.enableRedistributableFirmware", "hardware.bluetooth.enable",
    "hardware.bluetooth.powerOnBoot", "hardware.graphics.enable", "hardware.graphics.enable32Bit",
    "services.xserver.videoDrivers", "hardware.nvidia.modesetting.enable",
    "hardware.nvidia.powerManagement.enable", "hardware.nvidia.open",
    "hardware.nvidia.nvidiaSettings", "hardware.nvidia.package",
    # services
    "services.openssh.enable", "services.openssh.settings", "services.fstrim.enable",
    "services.fwupd.enable", "services.thermald.enable", "services.power-profiles-daemon.enable",
    "services.printing.enable", "services.avahi.enable",
    "services.qemuGuest.enable", "services.spice-vdagentd.enable",
    # users / nix / system
    "users.mutableUsers", "users.users", "users.groups",
    "nix.settings", "nix.gc.automatic", "nix.gc.dates", "nix.gc.options",
    "nixpkgs.config", "nixpkgs.hostPlatform",
    "system.stateVersion", "systemd.user.services", "systemd.user.timers",
    "console.keyMap", "time.timeZone", "i18n.defaultLocale",
    "virtualisation.vmVariant",
    # ---- Phase 2: daemon / shells ----
    "security.sudo.extraRules", "xdg.mime",
    "systemd.services", "systemd.tmpfiles.rules", "systemd.user.paths",
    # ---- Phase 2: anti-tracking / compartments ----
    "networking.modemmanager", "services.opensnitch",
    # ---- Phase 2: performance ----
    "services.scx", "services.ananicy", "systemd.oomd",
    "services.gnome.tinysparql", "services.gnome.localsearch",
    "services.locate.enable", "services.journald.extraConfig",
    # ---- Phase 2: windows apps ----
    "programs.gamescope",
]

# Used by this repo but intentionally not asserted:
#  - nixpkgs.config.allowUnfree  — freeform submodule; children aren't indexed
#  - isoImage.*                  — defined by nixos/modules/installer/cd-dvd/
#                                  iso-image.nix, which the channel's options
#                                  index does not include
#  - boot.lanzaboote.*           — external lanzaboote flake module
#  - environment.persistence.*   — external impermanence flake module
#  - home-manager options        — separate option index (spot-verified)
#  - aegis.*                     — defined by our own modules/system/options.nix
EXEMPT_PREFIXES = ("nixpkgs.config.", "isoImage.", "boot.lanzaboote.")

missing = []
for opt in USED:
    if opt in data:
        continue
    # subtree fallback: any key equal to opt or starting with opt + "."
    if not any(k == opt or k.startswith(opt + ".") for k in data):
        missing.append(opt)

if missing:
    print("\nMISSING from nixos-26.05 option index:")
    for m in missing:
        # suggest nearest known keys
        near = [k for k in data if m.split(".")[0] + "." in k][:0]
        print(f"  ✗ {m}")
    sys.exit(1)
print(f"PASS — all {len(USED)} option paths exist in nixos-26.05.")
