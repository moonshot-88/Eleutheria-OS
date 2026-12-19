# ---------------------------------------------------------------------------
# AegisOS — applications + the dark-slate GTK/Qt theme layer.
# OpenXplorer (default via file-manager.nix), Thunar fallback, Kitty terminal,
# btop (Ctrl+Shift+Esc), screenshot pipeline, and a consistent #0d0f14 look
# and a consistent #0d0f14 look across GTK3/GTK4/Qt.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  user = config.aegis.user.name;
in
lib.mkIf config.aegis.desktop.enable {
  # ---- System services Thunar relies on --------------------------------------
  programs.thunar = {
    enable = true;
    # 26.05: thunar plugins are top-level attrs (pkgs.xfce.* scope is gone).
    plugins = with pkgs; [
      thunar-archive-plugin
      thunar-media-tags-plugin
      thunar-volman
    ];
  };
  services.gvfs.enable = true; # trash, network mounts, MTP
  services.tumbler.enable = true; # file thumbnails

  # ---- Core desktop applications ------------------------------------------------
  environment.systemPackages = with pkgs; [
    kitty
    btop
    mission-center # GUI task manager (Ctrl+Shift+Esc alternative)
    vscodium # pinned in the dock as the code editor
    nemo # alternative dual-pane file manager
    wl-clipboard-rs
    papirus-icon-theme
    adw-gtk3
    bibata-cursors
    libsForQt5.qt5ct
    qt6Packages.qt6ct # 26.05: qt6ct lives in the qt6Packages scope
    lxqt.pavucontrol-qt
    imv # image viewer
    mpv # media player (also firejailed, see sandboxing.nix)
    zathura # keyboard-driven PDF viewer
    fastfetch # "About AegisOS" splash in the OS menu
    file-roller # archive backend for thunar-archive-plugin
  ];

  home-manager.users.${user} = { ... }: {
    xdg.configFile = {
      "kitty/kitty.conf".source = ../../dotfiles/kitty/kitty.conf;
      "satty/config.toml".source = ../../dotfiles/satty/config.toml;
      "swappy/config".source = ../../dotfiles/swappy/config;
      "Thunar/uca.xml".source = ../../dotfiles/Thunar/uca.xml;
    };

    # ---- Dark-slate GTK theme --------------------------------------------------
    gtk = {
      enable = true;
      theme = {
        name = "adw-gtk3-dark";
        package = pkgs.adw-gtk3;
      };
      iconTheme = {
        name = "Papirus-Dark";
        package = pkgs.papirus-icon-theme;
      };
      cursorTheme = {
        name = "Bibata-Modern-Classic";
        package = pkgs.bibata-cursors;
        size = 24;
      };
      font = {
        name = "Inter";
        size = 11;
      };
      gtk3.extraConfig = {
        gtk-application-prefer-dark-theme = true;
        gtk-decoration-layout = "menu:minimize,maximize,close";
      };
      gtk4.extraConfig = {
        gtk-application-prefer-dark-theme = true;
        gtk-decoration-layout = "menu:minimize,maximize,close";
      };
    };

    # ---- Qt follows the same palette --------------------------------------------
    qt = {
      enable = true;
      platformTheme.name = "qtct";
      style = {
        name = "adwaita-dark";
        package = pkgs.adwaita-qt;
      };
    };

    # Firefox is part of the base desktop closure. Its policies and default
    # profile (including both custom stylesheets) remain in experience.nix.
    programs.firefox.enable = true;

    # ---- btop: the Ctrl+Shift+Esc task manager -----------------------------------
    programs.btop = {
      enable = true;
      settings = {
        color_theme = "Default";
        theme_background = false; # keep Kitty's translucent background
        truecolor = true;
        vim_keys = false;
        rounded_corners = true;
        graph_symbol = "braille";
        update_ms = 1000;
        proc_sorting = "cpu lazy";
        show_disks = true;
        show_battery = true;
      };
    };

    # ---- zsh quality-of-life -------------------------------------------------------
    programs.zsh = {
      enable = true;
      enableCompletion = true;
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;
      history = {
        size = 10000;
        ignoreDups = true;
        ignoreSpace = true; # " secret-command" never hits the history file
      };
      shellAliases = {
        ll = "ls -alh --color=auto";
        la = "ls -A";
        ".." = "cd ..";
        rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#aegis-desktop";
        rollback = "sudo nixos-rebuild switch --rollback";
        snap-list = "sudo snapper -c root list";
        vpn-up = "sudo systemctl start wg-quick-wg0";
        vpn-down = "sudo systemctl stop wg-quick-wg0";
        clip = "aegis-cliphist-rofi";
      };
      initContent = ''
        # Fast, quiet prompt: path + git-less status + indigo chevron.
        PROMPT='%F{#818cf8}%~%f %F{#a5b4fc}❯%f '
      '';
    };
  };
}
