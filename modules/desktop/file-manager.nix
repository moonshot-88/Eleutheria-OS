# OpenXplorer desktop integration. The package is reusable independently of
# the shell; hosts opt in through eleutheria.desktop.fileManager.enable.
{ config, lib, pkgs, ... }:

let
  cfg = config.eleutheria.desktop.fileManager;
  user = config.aegis.user.name;
  openxplorer = pkgs.callPackage ../../pkgs/openxplorer/default.nix { };
in
{
  options.eleutheria.desktop.fileManager.enable = lib.mkEnableOption
    "OpenXplorer as the default desktop file manager";

  config = lib.mkIf (config.aegis.desktop.enable && cfg.enable) {
    environment.systemPackages = [
      openxplorer
      pkgs.cifs-utils # persistent SMB mounts through openxplorer-mount-share
      pkgs.xdg-utils # xdg-open / xdg-mime integration
    ];

    # NixOS 26.05's standard GVfs package includes SMB, SFTP, FUSE, trash and
    # device backends on Linux. Its module also enables UDisks2 and D-Bus.
    services.gvfs.enable = true;
    services.gvfs.package = pkgs.gvfs;
    services.udisks2.enable = true;
    services.dbus.packages = [ openxplorer ];
    # security.polkit links /share/polkit-1 from environment.systemPackages.

    # Make OpenXplorer's optional portal implementation discoverable, but keep
    # GTK as the FileChooser backend. The user can opt into OpenXplorer later.
    xdg.portal.extraPortals = [ openxplorer ];
    xdg.portal.config.common."org.freedesktop.impl.portal.FileChooser" = [ "gtk" ];

    xdg.mime.defaultApplications = {
      "inode/directory" = "io.winspace.Development.desktop";
    };

    # Upstream intentionally makes FileManager1 a per-user opt-in rather than
    # a system-wide service. EleutheriaOS declares that opt-in for the desktop
    # user so browsers' "Show in folder" requests resolve without taking over
    # every user's session. reveal.rs is patched to this same store command.
    home-manager.users.${user} = {
      xdg.dataFile."dbus-1/services/org.freedesktop.FileManager1.service".text = ''
        # Managed by Winspace: file-manager-integration v1
        [D-BUS Service]
        Name=org.freedesktop.FileManager1
        Exec=${openxplorer}/bin/winspace --filemanager-service
      '';
      xdg.configFile."autostart/io.winspace.FileManager1.desktop".text = ''
        # Managed by Winspace: file-manager-integration v1
        [Desktop Entry]
        Type=Application
        Name=Winspace Show in Folder integration
        Comment=Handle explicit file-reveal requests without opening a window at login
        Exec=${openxplorer}/bin/winspace --filemanager-service
        Icon=io.winspace.Development
        NoDisplay=true
        X-GNOME-Autostart-enabled=true
      '';
    };
  };
}
