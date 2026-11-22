# ---------------------------------------------------------------------------
# AegisOS — application sandboxing, hardened browser policy, USBGuard, and
# clipboard hygiene.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  user = config.aegis.user.name;
  usb = config.aegis.security.usbGuard;
  profile = config.aegis.security.profile;
in
{
  config = lib.mkMerge [
    # ------------------------------------------------------------------
    # Firejail: SUID sandbox wrappers for high-risk applications.
    # Each wrapper confines the binary with the upstream profile plus
    # our extra drop-ins in /etc/firejail (private tmp, no setuid, etc).
    # ------------------------------------------------------------------
    {
      programs.firejail = {
        enable = true;
        wrappedBinaries = {
          librewolf-sandboxed = {
            executable = "${lib.getBin pkgs.librewolf}/bin/librewolf";
            profile = "${pkgs.firejail}/etc/firejail/firefox.profile";
            extraArgs = [
              "--private-tmp"
              "--nonewprivs"
              "--seccomp"
            ];
          };
          mpv-sandboxed = {
            executable = "${lib.getBin pkgs.mpv}/bin/mpv";
            profile = "${pkgs.firejail}/etc/firejail/mpv.profile";
            extraArgs = [ "--private-tmp" "--nonewprivs" ];
          };
        };
      };

      # Global Firejail drop-in: tighten every profile at once.
      environment.etc."firejail/globals.local".text = ''
        # AegisOS global sandbox policy — applied to ALL profiles
        nonewprivs
        seccomp
        private-tmp
        restrict-namespaces
      '';

      # ------------------------------------------------------------------
      # USBGuard — BadUSB / rogue-HID firewall.
      # ------------------------------------------------------------------
      services.usbguard = lib.mkIf usb.enable {
        enable = true;
        # Unknown devices are blocked until a rule allows them; devices
        # present at daemon start (your keyboard) are allowed.
        implicitPolicyTarget = "block";
        presentDevicePolicy = "allow";
        insertedDevicePolicy = "apply-policy";
        IPCAllowedUsers = [ "root" user ];
        IPCAllowedGroups = [ "usbguard" "wheel" ];
        presentControllerPolicy = "keep";
      };

      users.groups.usbguard = { };

      # Watch the session lock state: while the screen is locked, newly
      # inserted USB devices are blocked outright (USB drop attacks hit
      # locked machines, e.g. at an airport).
      systemd.user.services.usbguard-lockwatch = lib.mkIf (usb.enable && usb.blockWhenLocked) {
        description = "Block newly inserted USB devices while the screen is locked";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        serviceConfig = {
          Type = "simple";
          Restart = "on-failure";
          RestartSec = 3;
        };
        script = ''
          set -euo pipefail
          USBGUARD="${pkgs.usbguard}/bin/usbguard"
          # hypridle is configured to run `loginctl lock-session`, which
          # emits these login1 signals on the SYSTEM bus — a reliable,
          # compositor-independent lock/unlock source.
          ${pkgs.dbus}/bin/dbus-monitor --system \
            "type='signal',interface='org.freedesktop.login1.Session'" 2>/dev/null \
          | while read -r line; do
              case "$line" in
                *member=Lock*)
                  "$USBGUARD" set-parameter InsertedDevicePolicy=block || true
                  ;;
                *member=Unlock*)
                  "$USBGUARD" set-parameter InsertedDevicePolicy=apply-policy || true
                  ;;
              esac
            done
        '';
      };

      # CLI helper to mint allow-rules for devices you trust.
      environment.systemPackages = [
        (pkgs.writeScriptBin "aegis-usbguard-rulegen"
          (builtins.readFile ../../scripts/usbguard-rulegen.sh))
      ];

      # ------------------------------------------------------------------
      # Clipboard hygiene: cliphist history wiped every 10 minutes so
      # copied passwords/tokens cannot be scraped from long-lived history.
      # ------------------------------------------------------------------
      systemd.user.services.cliphist-store = {
        description = "Watch Wayland clipboard into cliphist history";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        serviceConfig = {
          Type = "simple";
          Restart = "on-failure";
        };
        script = ''
          ${pkgs.wl-clipboard}/bin/wl-paste --type text --watch \
            ${pkgs.cliphist}/bin/cliphist store
        '';
      };

      systemd.user.timers.cliphist-wipe = {
        description = "Auto-wipe clipboard history every 10 minutes (OpSec)";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "10min";
          OnUnitActiveSec = "10min";
          Persistent = true;
        };
      };

      systemd.user.services.cliphist-wipe = {
        description = "Wipe cliphist clipboard history";
        serviceConfig.Type = "oneshot";
        script = ''
          ${pkgs.cliphist}/bin/cliphist wipe
          ${pkgs.wl-clipboard}/bin/wl-copy --clear || true
        '';
      };

      environment.systemPackages = with pkgs; [
        bubblewrap # low-level sandbox primitive (used by flatpak/firejail)
        usbguard-notifier # desktop prompt when a device is blocked
      ];
    }

    # ------------------------------------------------------------------
    # Hardened LibreWolf via home-manager: enterprise policies + user.js.
    # ------------------------------------------------------------------
    {
      home-manager.users.${user} = { pkgs, ... }: {
        programs.librewolf = {
          enable = true;

          # user.js — anti-fingerprinting surface, written into the default
          # profile (mkFirefoxModule layout: prefs live under profiles.*).
          profiles.default = {
            id = 0;
            isDefault = true;
            settings = {
              # RFP (Tor-Browser-grade fingerprinting resistance)
              "privacy.resistFingerprinting" = true;
              "privacy.resistFingerprinting.letterboxing" = true;
              "webgl.disabled" = false; # RFP already spoofs WebGL; keep usable

              # Network privacy
              "network.prefetch-next" = false;
              "network.dns.disablePrefetch" = true;
              "network.predictor.enabled" = false;
              "network.http.speculative-parallel-limit" = 0;
              "network.http.referer.XOriginTrimmingPolicy" = 2;
              "network.http.referer.trimmingPolicy" = 2;

              # State hygiene
              "privacy.clearOnShutdown.history" = true;
              "privacy.clearOnShutdown.cookies" = false; # keep logins per-session
              "privacy.clearOnShutdown.cache" = true;
              "privacy.clearOnShutdown.downloads" = true;
              "privacy.clearOnShutdown.formdata" = true;
              "places.history.enabled" = false;
              "browser.sessionstore.privacy_level" = 2;

              # Anti-telemetry belt & braces
              "datareporting.policy.dataSubmissionEnabled" = false;
              "toolkit.telemetry.enabled" = false;
              "toolkit.telemetry.unified" = false;
              "app.shield.optoutstudies.enabled" = false;
              "browser.discovery.enabled" = false;
              "browser.newtabpage.activity-stream.feeds.telemetry" = false;
              "browser.newtabpage.activity-stream.telemetry" = false;

              # Hardening knobs
              "dom.security.https_only_mode" = true;
              "dom.security.https_only_mode_ever_enabled" = true;
              "security.OCSP.require" = true;
              "security.tls.enable_0rtt_data" = false;
              "media.peerconnection.ice.default_address_only" = true;
              "media.peerconnection.ice.no_host" = true;
              "geo.enabled" = false;
              "dom.battery.enabled" = false;
              "dom.event.clipboardevents.enabled" = false;
              "browser.safebrowsing.malware.enabled" = false; # no Google lookups
              "browser.safebrowsing.phishing.enabled" = false;
            };
          };

          # policies.json — enforced at the enterprise level, user-proof.
          policies = {
            DisableTelemetry = true;
            DisableFirefoxStudies = true;
            DisablePocket = true;
            DisableFirefoxAccounts = true;
            DisableFormHistory = true;
            DisableFeedbackCommands = true;
            DontCheckDefaultBrowser = true;
            OfferToSaveLogins = false;
            PasswordManagerEnabled = false;
            AutofillCreditCardEnabled = false;
            SanitizeOnShutdown = {
              History = true;
              FormData = true;
              Cache = true;
            };
            EnableTrackingProtection = {
              Value = true;
              Locked = true;
              Cryptomining = true;
              Fingerprinting = true;
              EmailTracking = true;
            };
            Cookies = {
              Behavior = "reject-tracker-and-partition-foreign";
              Locked = false;
            };
            DNSOverHTTPS = {
              Enabled = false; # dnscrypt-proxy2 owns DNS on this OS
              Locked = true;
            };
            HardwareAcceleration = true;
            ExtensionSettings = {
              # uBlock Origin pinned, everything else blocked by default.
              "uBlock0@raymondhill.net" = {
                install_url =
                  "https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi";
                installation_mode = "force_installed";
              };
              "*" = {
                installation_mode = "blocked";
                allowed_types = [ "extension" ];
              };
            };
            FirefoxHome = {
              Search = false;
              TopSites = false;
              SponsoredTopSites = false;
              Highlights = false;
              Pocket = false;
              SponsoredPocket = false;
              Snippets = false;
              Locked = true;
            };
            UserMessaging = {
              ExtensionRecommendations = false;
              FeatureRecommendations = false;
              UrlbarInterventions = false;
              SkipOnboarding = true;
              MoreFromMozilla = false;
              Locked = true;
            };
          };
        };
      };
    }
  ];
}
