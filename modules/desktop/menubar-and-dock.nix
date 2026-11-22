# ---------------------------------------------------------------------------
# AegisOS — the macOS visual layer: Waybar global menu bar (28px), the
# nwg-dock-hyprland floating dock, and the Rofi Spotlight-style launcher.
# All styling lives as plain CSS/JSONC under dotfiles/ so designers can
# iterate without touching Nix.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  user = config.aegis.user.name;
  # Phase 2: when the Quickshell backend renders the layout, the Waybar
  # and nwg-dock services stand down (dotfiles stay installed).
  waybarBackend = (config.aegis.shell.backend or "waybar") == "waybar";
in
lib.mkIf config.aegis.desktop.enable {
  environment.systemPackages = with pkgs; [
    waybar
    nwg-dock-hyprland
    rofi # 26.05: rofi-wayland merged into main rofi (Wayland-native now)
    pavucontrol
    networkmanagerapplet
    wlogout # graphical power menu fallback
    (writeScriptBin "aegis-os-menu" (builtins.readFile ../../scripts/os-menu.sh))
    (writeScriptBin "aegis-waybar-vpn" (builtins.readFile ../../scripts/waybar-vpn.sh))
    (writeScriptBin "aegis-waybar-firewall" (builtins.readFile ../../scripts/waybar-firewall.sh))
    (writeScriptBin "aegis-cliphist-rofi" (builtins.readFile ../../scripts/cliphist-rofi.sh))
  ];

  home-manager.users.${user} = { ... }: {
    xdg.configFile = {
      "waybar/config.jsonc".source = ../../dotfiles/waybar/config.jsonc;
      "waybar/style.css".source = ../../dotfiles/waybar/style.css;
      "rofi/config.rasi".source = ../../dotfiles/rofi/config.rasi;
      "rofi/aegis-dark.rasi".source = ../../dotfiles/rofi/aegis-dark.rasi;
      "nwg-dock-hyprland/style.css".source =
        ../../dotfiles/nwg-dock-hyprland/style.css;
    };

    # Pinned dock apps. The Go nwg-dock-hyprland reads ~/.cache/nwg-dock-pinned;
    # the 2026 Rust successor (nwg-dock) reads ~/.cache/mac-dock-pinned.
    # Seed both — whichever binary nixpkgs ships, the pins land.
    home.file.".cache/nwg-dock-pinned".source =
      ../../dotfiles/nwg-dock-hyprland/pinned;
    home.file.".cache/mac-dock-pinned".source =
      ../../dotfiles/nwg-dock-hyprland/pinned;

    # ---- Waybar: top global menu bar ---------------------------------------
    systemd.user.services.waybar = lib.mkIf waybarBackend {
      Unit = {
        Description = "AegisOS global menu bar (Waybar)";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = "${pkgs.waybar}/bin/waybar";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    # ---- nwg-dock-hyprland: bottom floating dock -----------------------------
    systemd.user.services.nwg-dock = lib.mkIf waybarBackend {
      Unit = {
        Description = "AegisOS floating dock (nwg-dock-hyprland)";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        # systemd quote-grouping keeps the launcher command one argv element.
        ExecStart = ''
          ${pkgs.nwg-dock-hyprland}/bin/nwg-dock-hyprland -position bottom -layer overlay -mb 8 -hd 700 -ico Papirus-Dark -i 42 -c "rofi -show drun"
        '';
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
  };
}
