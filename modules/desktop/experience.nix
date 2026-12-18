# EleutheriaOS liberation experience: glass controls, browser and terminal.
{ config, lib, pkgs, ... }:

let
  cfg = config.aegis.experience;
  user = config.aegis.user.name;
  aegis-experience = pkgs.python3Packages.buildPythonPackage {
    pname = "aegis-experience";
    version = "0.3.0";
    src = ../../tools/aegis-experience;
    pyproject = true;
    build-system = [ pkgs.python3Packages.setuptools ];
    checkPhase = ''
      python -m unittest discover -s tests -v
    '';
    doCheck = true;
  };
in
lib.mkIf (config.aegis.desktop.enable && cfg.enable) {
  environment.systemPackages = [
    aegis-experience
    pkgs.gtk3
    pkgs.awww
    pkgs.matugen
    pkgs.easyeffects
    pkgs.cava
    pkgs.unimatrix
    pkgs.starship
    pkgs.fish
    pkgs.nvd
    pkgs.xdg-utils
  ] ++ lib.optional cfg.videoWallpapers pkgs.mpvpaper;

  home-manager.users.${user} = { ... }: {
    programs.firefox = {
      enable = true;
      policies = {
        DisableTelemetry = true;
        DisableFirefoxStudies = true;
        DisablePocket = true;
        DisableFeedbackCommands = true;
        DontCheckDefaultBrowser = true;
        OfferToSaveLogins = false;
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
        };
        EnableTrackingProtection = {
          Value = true;
          Locked = true;
          Cryptomining = true;
          Fingerprinting = true;
          EmailTracking = true;
        };
        DNSOverHTTPS = {
          Enabled = false; # dnscrypt-proxy owns encrypted DNS system-wide.
          Locked = true;
        };
        ExtensionSettings = {
          "uBlock0@raymondhill.net" = {
            install_url = "https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi";
            installation_mode = "force_installed";
          };
          "*" = {
            installation_mode = "blocked";
            allowed_types = [ "extension" ];
          };
        };
      };
      profiles.default = {
        id = 0;
        isDefault = true;
        userChrome = builtins.readFile ../../dotfiles/firefox/chrome/userChrome.css;
        userContent = builtins.readFile ../../dotfiles/firefox/chrome/userContent.css;
        settings = {
          "toolkit.legacyUserProfileCustomizations.stylesheets" = true;
          "layout.css.backdrop-filter.enabled" = true;
          "gfx.webrender.all" = true;
          "browser.tabs.allow_transparent_browser" = true;
          "browser.compactmode.show" = true;
          "browser.uidensity" = 1;
          "datareporting.policy.dataSubmissionEnabled" = false;
          "toolkit.telemetry.enabled" = false;
          "network.prefetch-next" = false;
          "network.dns.disablePrefetch" = true;
          "dom.security.https_only_mode" = true;
          "media.peerconnection.ice.default_address_only" = true;
        };
      };
    };

    programs.fish = {
      enable = true;
      interactiveShellInit = ''
        set -g fish_greeting
        set -gx EZA_COLORS "da=1;34:di=1;34"
      '';
      shellAliases = {
        ll = "ls -alh --color=auto";
        la = "ls -A";
        fetch = "fastfetch";
        matrix = "unimatrix -s 96";
        rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#aegis-desktop";
        generations = "aegis-experience generations list";
      };
    };

    programs.starship = {
      enable = true;
      enableFishIntegration = true;
      enableZshIntegration = true;
    };

    xdg.configFile = {
      "kitty/kitty.conf".source = lib.mkForce (pkgs.writeText "kitty-eleutheria.conf" (
        builtins.readFile ../../dotfiles/kitty/kitty.conf
        + "\nshell ${pkgs.fish}/bin/fish\n"
      ));
      "starship.toml".source = ../../dotfiles/starship.toml;
      "cava/config".source = ../../dotfiles/cava/config;
      "fastfetch/config.jsonc".source = ../../dotfiles/fastfetch/config.jsonc;
    };

    home.file."Pictures/Wallpapers/.keep".text = "";

    # awww is the maintained NixOS 26.05 successor to swww. It exposes
    # awww-daemon + awww; stills and GIFs are applied only on explicit choice.
    systemd.user.services.awww-daemon = {
      Unit = {
        Description = "EleutheriaOS Wayland wallpaper daemon";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${pkgs.awww}/bin/awww-daemon";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
