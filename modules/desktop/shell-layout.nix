# ---------------------------------------------------------------------------
# AegisOS — layout-agnostic shell wiring.
#
# The layout document (dotfiles/aegis/shell-layout.json, overridable via
# aegis.shell.layout / layoutOverride) is the ONLY place that decides what
# lives in the top bar, dock, control center, and process drawer. The shell
# renderer (Quickshell by default, Waybar as the Phase 1 fallback) reads it
# at runtime; every data widget talks to aegisd over the user socket. Moving
# the taskbar, clock, volume, tray, or process drawer is a JSON edit — the
# backend never changes.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  cfg = config.aegis.shell;
  user = config.aegis.user.name;
  finalLayout = lib.recursiveUpdate cfg.layout cfg.layoutOverride;
  isQuickshell = cfg.backend == "quickshell";
in
{
  config = lib.mkIf (config.aegis.desktop.enable && cfg.enable) {

    environment.systemPackages = lib.mkIf isQuickshell [ pkgs.quickshell ];

    home-manager.users.${user} = { ... }: {
      # The merged layout the renderer actually reads.
      xdg.configFile."aegis/shell-layout.json".text =
        builtins.toJSON finalLayout;

      # Quickshell configuration root (~/.config/quickshell/aegis/shell.qml).
      xdg.configFile."quickshell/aegis" = lib.mkIf isQuickshell {
        source = ../../dotfiles/quickshell;
        recursive = true;
      };

      # Autostart the QML shell with the graphical session. The Phase 1
      # waybar/nwg-dock services in menubar-and-dock.nix self-disable when
      # backend != "waybar", so exactly one shell is ever active.
      systemd.user.services.aegis-shell =
        lib.mkIf (isQuickshell && cfg.autostart) {
          Unit = {
            Description = "AegisOS Quickshell (layout-driven)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Service = {
            ExecStart = "${pkgs.quickshell}/bin/qs -c aegis";
            Restart = "on-failure";
            RestartSec = 2;
            # aegisd must be reachable first; the socket unit orders it.
            After = [ "aegisd.service" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
        };
    };
  };
}
