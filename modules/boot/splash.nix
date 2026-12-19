# EleutheriaOS event-driven boot splash and preflight gate.
#
# Configures silent Plymouth boot with the generated `eleutheria` script
# theme (pkgs/eleutheria-plymouth-theme) and installs the oneshot
# eleutheria-preflight service that drives the splash through
# PREFLIGHT_START -> ALL_CLEAR/PREFLIGHT_FAIL -> HANDOFF before the
# graphical session starts.
{ config, lib, pkgs, ... }:

let
  cfg = config.eleutheria.boot.splash;
  preflightCfg = config.eleutheria.boot.preflight;

  theme = pkgs.callPackage ../../pkgs/eleutheria-plymouth-theme/default.nix { };

  preflightConfigJson = builtins.toJSON {
    plymouth = "${pkgs.plymouth}/bin/plymouth";
    nft = "${pkgs.nftables}/bin/nft";
    strictMode = preflightCfg.strictMode;
    flashHold = preflightCfg.timings.flashHold;
    failHold = preflightCfg.timings.failHold;
    checks = {
      gpu = preflightCfg.checks.gpu;
      firewall = preflightCfg.checks.firewall;
      encryption = lib.optionals preflightCfg.checks.encryption
        (lib.attrNames config.boot.initrd.luks.devices);
      units = preflightCfg.checks.units;
    };
  };

  preflightConfigFile = pkgs.writeText "eleutheria-preflight.json" preflightConfigJson;

  preflight = pkgs.writeScriptBin "eleutheria-preflight" ''
    #!${pkgs.python313Packages.python.interpreter}
    import importlib.util, json, sys
    spec = importlib.util.spec_from_file_location(
        "eleutheria_preflight",
        "${./eleutheria-preflight.py}",
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    with open(sys.argv[1], "r", encoding="utf-8") as handle:
        sys.exit(module.run(json.load(handle)))
  '';
in
{
  options.eleutheria.boot.splash.enable = lib.mkEnableOption
    "the EleutheriaOS Plymouth boot splash and preflight gate";

  options.eleutheria.boot.preflight.enable = lib.mkEnableOption
    "the event-driven preflight gate (implies splash.enable)";

  options.eleutheria.boot.preflight.checks.gpu = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Require DRM/KMS card nodes under /dev/dri before handoff. Live ISO and
      QEMU VM targets enable this because KMS nodes are expected; hosts
      without a GPU can turn it off.
    '';
  };

  options.eleutheria.boot.preflight.checks.firewall = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Require an active nftables/firewall service with a loaded ruleset.
    '';
  };

  options.eleutheria.boot.preflight.checks.encryption = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Require every declared LUKS device (boot.initrd.luks.devices) to have
      an unlocked mapper node. Enable on installed hosts with LUKS; skipped
      on live media.
    '';
  };

  options.eleutheria.boot.preflight.checks.units = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Fail the preflight if any systemd unit is in the failed state.
    '';
  };

  options.eleutheria.boot.preflight.strictMode = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      On preflight failure, drop to emergency.target instead of showing the
      failure overlay and continuing. Disabled by default so live media
      always reaches a recoverable desktop.
    '';
  };

  options.eleutheria.boot.preflight.timings.flashHold = lib.mkOption {
    type = lib.types.float;
    default = 0.6;
    description = "Seconds between ALL_CLEAR and HANDOFF.";
  };

  options.eleutheria.boot.preflight.timings.failHold = lib.mkOption {
    type = lib.types.float;
    default = 3.0;
    description = "Seconds the failure overlay stays up before continuing.";
  };

  config = lib.mkIf (cfg.enable || preflightCfg.enable) {
    boot.plymouth.enable = true;
    boot.plymouth.theme = "eleutheria";
    boot.plymouth.themePackages = [ theme ];

    # Silent boot: keep kernel and systemd logs from bleeding through the
    # splash, but keep an emergency shell reachable on failure.
    boot.initrd.systemd.enable = true;
    boot.initrd.verbose = false;
    boot.consoleLogLevel = 0;
    boot.kernelParams = lib.mkAfter [
      "quiet"
      "splash"
      "loglevel=3"
      "rd.systemd.show_status=false"
      "rd.udev.log_level=3"
      "udev.log_priority=3"
      "boot.shell_on_fail"
    ];

    environment.systemPackages = [ preflight ];

    systemd.services.eleutheria-preflight = {
      description = "EleutheriaOS preflight gate for the boot splash";
      wantedBy = [ "multi-user.target" ];
      before = [
        "display-manager.service"
        "plymouth-quit-wait.service"
        "getty@tty1.service"
      ];
      after = [
        "local-fs.target"
        "systemd-udev-settle.service"
      ] ++ lib.optionals preflightCfg.checks.firewall [
        "nftables.service"
        "firewall.service"
        "network.target"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${preflight}/bin/eleutheria-preflight ${preflightConfigFile}";
        # Only a clean pass is success; failures surface through the unit so
        # strict mode can trigger onFailure=emergency.target.
        SuccessExitStatus = "0";
      };
      unitConfig = lib.mkIf preflightCfg.strictMode {
        onFailure = [ "emergency.target" ];
      };
    };
  };
}
