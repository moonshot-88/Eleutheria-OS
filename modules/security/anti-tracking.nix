# ---------------------------------------------------------------------------
# AegisOS — anti-tracking & privacy-leak eradication (Phase 2).
#
#   • ephemeral /etc/machine-id per boot        (aegis.privacy.ephemeralMachineId)
#   • optional random hostname                  (aegis.privacy.randomizeHostname)
#   • MAC randomization for Wi-Fi + Ethernet    (aegis.privacy.macRandomization)
#   • tracker/telemetry DNS sinkhole            (aegis.privacy.dnsSinkhole)
#   • hard DNS egress lock (53/853 → loopback)  (aegis.privacy.dnsEgressLock)
#   • automatic mat2 metadata scrubbing         (aegis.privacy.metadataWatcher)
#   • nightly aegis-audit background scan       (aegis.privacy.auditTimer)
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  cfg = config.aegis.privacy;
  user = config.aegis.user.name;

  # The privacy auditor, packaged the same way as aegisd.
  aegis-audit = pkgs.python3Packages.buildPythonPackage {
    pname = "aegis-audit";
    version = "0.2.0";
    src = ../../tools/aegis-audit;
    pyproject = true;
    build-system = [ pkgs.python3Packages.setuptools ];
    doCheck = true;
    checkPhase = ''
      python -m unittest discover -s tests -v
    '';
  };

  # Curated telemetry / analytics / tracker sinkhole for dnscrypt-proxy's
  # blocked_names engine. Matching happens at the resolver, so every
  # application on the system is covered at once. Patterns: dnscrypt-proxy
  # supports exact names and *.suffix globs.
  telemetryBlocklist = pkgs.writeText "aegis-telemetry-blocklist.txt" ''
    # --- OS-vendor telemetry -------------------------------------------------
    vortex.data.microsoft.com
    vortex-win.data.microsoft.com
    telecommand.telemetry.microsoft.com
    watson.telemetry.microsoft.com
    diagnostics.support.microsoft.com
    settings-win.data.microsoft.com
    *.telemetry.microsoft.com
    telemetry.appex.bing.net
    sqm.telemetry.sonia.com
    # --- GPU / driver vendors -------------------------------------------------
    telemetry.gfe.nvidia.com
    events.gfe.nvidia.com
    # --- Mozilla (LibreWolf policies already kill this in-browser) -----------
    incoming.telemetry.mozilla.org
    telemetry-incoming.r53-2.services.mozilla.com
    # --- Ads / analytics networks ---------------------------------------------
    *.google-analytics.com
    *.analytics.google.com
    *.googletagmanager.com
    *.googlesyndication.com
    *.doubleclick.net
    *.adservice.google.com
    app-measurement.com
    *.app-measurement.com
    *.facebook.net
    graph.facebook.com
    *.ads.linkedin.com
    px.ads.linkedin.com
    *.analytics.twitter.com
    static.ads-twitter.com
    *.amazon-adsystem.com
    *.adnxs.com
    *.adsrvr.org
    *.adform.net
    *.scorecardresearch.com
    *.quantserve.com
    *.chartbeat.com
    *.hotjar.com
    *.mouseflow.com
    *.fullstory.com
    *.segment.io
    *.segment.com
    *.mixpanel.com
    *.amplitude.com
    *.heapanalytics.com
    *.newrelic.com
    *.nr-data.net
    *.bugsnag.com
    *.sentry.io
    *.crashlytics.com
    *.branch.io
    # --- Device-vendor phone-home ---------------------------------------------
    *.samsung-com.112.2o7.net
    nmetrics.samsung.com
    *.metrics.samsung.com
    api-us.faceplusplus.com
    # --- Game-launcher telemetry ----------------------------------------------
    *.telemetry.epicgames.com
    metrics.unity3d.com
    *.unityads.unity3d.com
  '';
in
{
  imports = [ ];

  config = lib.mkMerge [

    # ---- aegis-audit: CLI everywhere --------------------------------------
    {
      environment.systemPackages = [ aegis-audit pkgs.mat2 pkgs.exiftool ];
    }

    # ---- Ephemeral machine-id ---------------------------------------------
    (lib.mkIf cfg.ephemeralMachineId {
      systemd.services.aegis-machine-id-randomize = {
        description = "Randomize /etc/machine-id for this boot";
        wantedBy = [ "sysinit.target" ];
        before = [
          "systemd-journald.service"
          "dbus.service"
          "systemd-machine-id-commit.service"
        ];
        after = [ "local-fs.target" ];
        unitConfig.DefaultDependencies = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "aegis-machine-id-randomize" ''
            set -euo pipefail
            rm -f /etc/machine-id
            # systemd generates a fresh random id when the file is absent.
            ${pkgs.systemd}/bin/systemd-machine-id-setup --print >/dev/null
            mkdir -p /var/lib/dbus
            ln -sfn /etc/machine-id /var/lib/dbus/machine-id
          '';
        };
      };
    })

    # ---- Random hostname ----------------------------------------------------
    (lib.mkIf cfg.randomizeHostname {
      systemd.services.aegis-random-hostname = {
        description = "Set a random hostname for this boot";
        wantedBy = [ "sysinit.target" ];
        before = [ "network-pre.target" "NetworkManager.service" ];
        after = [ "local-fs.target" ];
        unitConfig.DefaultDependencies = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = pkgs.writeShellScript "aegis-random-hostname" ''
            set -euo pipefail
            suffix="$(${pkgs.coreutils}/bin/head -c4 /dev/urandom \
              | ${pkgs.coreutils}/bin/od -An -tx1 | ${pkgs.coreutils}/bin/tr -d ' \n')"
            echo "aegis-''${suffix}" > /proc/sys/kernel/hostname
          '';
        };
      };
    })

    # ---- MAC randomization ---------------------------------------------------
    (lib.mkIf cfg.macRandomization {
      networking.networkmanager.settings.connection = {
        "wifi.cloned-mac-address" = "random";
        "ethernet.cloned-mac-address" = "random";
      };
    })

    # ---- DNS tracker sinkhole -------------------------------------------------
    (lib.mkIf cfg.dnsSinkhole {
      services.dnscrypt-proxy.settings.blocked_names = {
        blocked_names_file = "${telemetryBlocklist}";
      };
    })

    # ---- Hard DNS egress lock -------------------------------------------------
    # Nothing may speak DNS (53) or DoT (853) off-box; only the loopback
    # dnscrypt-proxy resolver may. Apps with hard-coded resolvers get
    # silence, not leaks.
    (lib.mkIf cfg.dnsEgressLock {
      networking.nftables.tables."aegis-dns-lock" = {
        family = "inet";
        content = ''
          chain output {
            type filter hook output priority filter - 4; policy accept;
            oifname "lo" accept comment "local resolver path"
            udp dport { 53, 853 } counter drop comment "no plaintext DNS off-box"
            tcp dport { 53, 853 } counter drop comment "no plaintext DNS/DoT off-box"
          }
        '';
      };
    })

    # ---- mat2 metadata watcher + nightly audit (user session) -----------------
    (lib.mkIf (config.aegis.desktop.enable
               && (cfg.metadataWatcher || cfg.auditTimer)) {
      home-manager.users.${user} = { ... }: lib.mkMerge [

        (lib.mkIf cfg.metadataWatcher {
          systemd.user.paths.aegis-metadata-scrub = {
            Unit.Description = "Watch download/screenshot dirs for new files";
            Path = {
              PathChanged = [ "%h/Downloads" "%h/Pictures/Screenshots" ];
              Unit = "aegis-metadata-scrub.service";
            };
            Install.WantedBy = [ "default.target" ];
          };
          systemd.user.services.aegis-metadata-scrub = {
            Unit.Description = "Strip EXIF/GPS/device metadata from new files";
            Service = {
              Type = "oneshot";
              ExecStart = pkgs.writeShellScript "aegis-metadata-scrub" ''
                set -u
                for dir in "$HOME/Downloads" "$HOME/Pictures/Screenshots"; do
                  [ -d "$dir" ] || continue
                  ${pkgs.findutils}/bin/find "$dir" -maxdepth 1 -type f \
                    -mmin -10 -print0 2>/dev/null \
                    | ${pkgs.findutils}/bin/xargs -0 -r \
                        ${pkgs.mat2}/bin/mat2 --inplace 2>/dev/null || true
                done
              '';
            };
          };
        })

        (lib.mkIf cfg.auditTimer {
          systemd.user.services.aegis-audit-scan = {
            Unit.Description = "AegisOS privacy audit scan";
            Service = {
              Type = "oneshot";
              ExecStart = pkgs.writeShellScript "aegis-audit-scan" ''
                set -u
                outdir="$HOME/.local/share/aegis"
                ${pkgs.coreutils}/bin/mkdir -p "$outdir"
                tmp="$outdir/last-audit.json.tmp"
                if ${aegis-audit}/bin/aegis-audit --json > "$tmp"; then
                  ${pkgs.coreutils}/bin/mv "$tmp" "$outdir/last-audit.json"
                else
                  rc=$?
                  ${pkgs.coreutils}/bin/mv "$tmp" "$outdir/last-audit.json"
                  ${pkgs.libnotify}/bin/notify-send -u critical \
                    "AegisOS privacy audit" \
                    "Regressions found (exit $rc) — run aegis-audit --fix" \
                    || true
                fi
              '';
            };
          };
          systemd.user.timers.aegis-audit-scan = {
            Unit.Description = "Nightly privacy audit";
            Timer = {
              OnCalendar = "*-*-* 03:17:00";
              Persistent = true;
            };
            Install.WantedBy = [ "timers.target" ];
          };
        })
      ];
    })
  ];
}
