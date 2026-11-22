# ---------------------------------------------------------------------------
# AegisOS — sandboxed Windows app layer (Phase 2).
#
#   aegis-win [--proton] -- app.exe
#     gamescope (nested compositor: no Linux windows, clipboard, or global
#     keystrokes visible to the Windows app) + bubblewrap (tmpfs home, no
#     session IPC, random hostname) + Wine-Staging or Proton-GE, with DXVK
#     and VKD3D-Proton for DirectX translation. Bottles is installed as the
#     friendly prefix manager; both paths keep Windows software out of the
#     Linux session and out of $HOME.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  cfg = config.aegis.compat;

  aegis-win = pkgs.writeShellScriptBin "aegis-win"
    (builtins.replaceStrings
      [ "@dxvk@" "@vkd3d@" "@proton@" ]
      # proton-ge-bin's $out is deliberately a stub file ("should not be
      # installed into environments"); the usable GE-Proton tree lives in
      # its steamcompattool output (top-level `proton` runner script).
      [ "${pkgs.dxvk}" "${pkgs.vkd3d-proton}" "${pkgs.proton-ge-bin.steamcompattool}" ]
      (builtins.readFile ../../scripts/aegis-win.sh));
in
lib.mkIf (cfg.windowsApps && config.aegis.desktop.enable) {

  # Gamescope session plumbing: udev rules + renice capability wrapper.
  programs.gamescope = {
    enable = true;
    capSysNice = true;
  };

  # 32-bit graphics drivers for 32-bit Windows binaries (Phase 1 enables
  # hardware.graphics.enable32Bit; assert it here for standalone hosts).
  hardware.graphics.enable32Bit = lib.mkDefault true;

  environment.systemPackages = [
    aegis-win
    pkgs.wine64Packages.stagingFull
    pkgs.bottles
    pkgs.dxvk
    pkgs.vkd3d-proton
    pkgs.winetricks
  ];

  # .exe files double-clickable: register aegis-win as the handler.
  xdg.mime = {
    addedAssociations = {
      "application/vnd.microsoft.portable-executable" = "aegis-win.desktop";
      "application/x-ms-dos-executable" = "aegis-win.desktop";
    };
  };

  environment.etc."xdg/applications/aegis-win.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=AegisOS Windows App Runner (sandboxed)
    Comment=Run Windows software inside gamescope + bubblewrap
    Exec=${aegis-win}/bin/aegis-win -- %f
    NoDisplay=true
    MimeType=application/vnd.microsoft.portable-executable;application/x-ms-dos-executable;
  '';
}
