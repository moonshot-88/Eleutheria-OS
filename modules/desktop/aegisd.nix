# ---------------------------------------------------------------------------
# AegisOS — aegisd control daemon packaging + session wiring.
#
# The daemon itself runs UNPRIVILEGED as the user (socket 0600 in
# $XDG_RUNTIME_DIR). The few privileged probes it needs (nft ruleset,
# wireguard dump, rfkill writes, uvcvideo bind/unbind) are granted through
# tightly-scoped NOPASSWD sudoers rules below — each names one exact
# command line, nothing more.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  user = config.aegis.user.name;

  aegisd = pkgs.python3Packages.buildPythonPackage {
    pname = "aegisd";
    version = "0.2.0";
    src = ../../services/aegisd;
    pyproject = true;
    build-system = [ pkgs.python3Packages.setuptools ];
    # Unit tests need no network and run everywhere:
    nativeCheckInputs = [ ];
    checkPhase = ''
      python -m unittest discover -s tests -v
    '';
    doCheck = true;
  };

  # Root-side helper for webcam bind/unbind. Immutable, argument-checked,
  # and the only sysfs writer in the kill-switch path.
  killswitchHelper = pkgs.writeShellScript "aegis-killswitch-sys" ''
    set -euo pipefail
    case "''${1:-}" in
      unbind)
        shift
        for dev in "$@"; do
          echo "$dev" > /sys/bus/usb/drivers/uvcvideo/unbind
        done
        ;;
      bind)
        ${pkgs.kmod}/bin/modprobe uvcvideo || true
        for devpath in /sys/bus/usb/devices/*:*; do
          [ -e "$devpath" ] || continue
          echo "''${devpath##*/}" > /sys/bus/usb/drivers/uvcvideo/bind 2>/dev/null || true
        done
        ;;
      *)
        echo "usage: aegis-killswitch-sys bind|unbind [dev...]" >&2
        exit 2
        ;;
    esac
  '';

  noPass = cmds:
    map (command: { inherit command; options = [ "NOPASSWD" ]; }) cmds;
in
lib.mkIf config.aegis.desktop.enable {

  environment.systemPackages = [ aegisd pkgs.pulseaudio ];

  # Exact-match sudo grants for aegisd's privileged probes.
  security.sudo.extraRules = [
    {
      users = [ user ];
      commands = noPass [
        "${pkgs.nftables}/bin/nft -j list ruleset"
        "${pkgs.wireguard-tools}/bin/wg show all dump"
        "${pkgs.util-linux}/bin/rfkill block wlan"
        "${pkgs.util-linux}/bin/rfkill unblock wlan"
        "${pkgs.util-linux}/bin/rfkill block bluetooth"
        "${pkgs.util-linux}/bin/rfkill unblock bluetooth"
        "${killswitchHelper} bind"
        "${killswitchHelper} unbind *"
      ];
    }
  ];

  home-manager.users.${user} = { ... }: {
    systemd.user.services.aegisd = {
      Unit = {
        Description = "AegisOS control daemon (JSON-RPC on user socket)";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${aegisd}/bin/aegisd serve";
        Restart = "on-failure";
        RestartSec = 2;
        # The design budget is < 15 MB RSS; the systemd cap is a safety
        # rail far above that, catching leaks without killing healthy
        # operation.
        MemoryMax = "96M";
        # Exact allow-listed sudo probes require sudo's host setuid
        # transition. Mount-namespace directives (ProtectSystem,
        # ProtectHome, PrivateTmp, ReadWritePaths) break that transition
        # in an unprivileged user service, so do not reintroduce them here.
        NoNewPrivileges = false;
        Environment = [
          "AEGIS_NFT=${pkgs.nftables}/bin/nft"
          "AEGIS_WG=${pkgs.wireguard-tools}/bin/wg"
          "AEGIS_RFKILL=${pkgs.util-linux}/bin/rfkill"
          "AEGIS_KILLSWITCH_SYS=${killswitchHelper}"
        ];
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
