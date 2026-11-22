# ---------------------------------------------------------------------------
# AegisOS — Hyprland compositor: session plumbing, login path, portals,
# audio, fonts, and the user's Hyprland/hyprlock/hypridle/hyprpaper configs
# (which live as plain dotfiles under dotfiles/hypr/).
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  user = config.aegis.user.name;
  isNvidia = config.aegis.gpu.driver == "nvidia";
  autologin = config.aegis.desktop.autologin;
in
lib.mkIf config.aegis.desktop.enable {
  # ---- Compositor ----------------------------------------------------------
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
    withUWSM = false; # plain Hyprland session; UWSM adds moving parts
  };

  # ---- Login path ----------------------------------------------------------
  # greetd + tuigreet for installed systems; tty1 autologin for the VM/ISO.
  services.greetd = lib.mkIf (!autologin) {
    enable = true;
    settings = {
      default_session = {
        command = ''
          ${pkgs.tuigreet}/bin/tuigreet \
            --time --remember --asterisks \
            --theme "border=magenta;text=white;prompt=lightmagenta;time=gray;action=magenta;button=white;container=black;input=lightmagenta" \
            --cmd Hyprland
        '';
        user = "greeter";
      };
    };
  };

  # mkForce: the ISO's installation-device profile also sets this to
  # "nixos" at default priority — our live-session user must win there.
  services.getty.autologinUser = lib.mkIf autologin (lib.mkForce user);

  # ---- Portals / desktop integration ---------------------------------------
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-hyprland
      xdg-desktop-portal-gtk
    ];
    config.common.default = [ "hyprland" "gtk" ];
  };

  # ---- Audio: PipeWire stack -------------------------------------------------
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };
  services.pulseaudio.enable = false; # PipeWire replaces it

  # ---- Keyring + polkit agent -------------------------------------------------
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = !autologin;
  systemd.user.services.polkit-agent = {
    description = "polkit authentication agent";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    serviceConfig = {
      Type = "simple";
      Restart = "on-failure";
      ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
    };
  };

  # ---- Session environment ----------------------------------------------------
  environment.sessionVariables =
    {
      NIXOS_OZONE_WL = "1"; # Electron/Chromium on Wayland
      MOZ_ENABLE_WAYLAND = "1";
      QT_QPA_PLATFORM = "wayland;xcb";
      QT_WAYLAND_DISABLE_WINDOWDECORATION = "1";
      SDL_VIDEODRIVER = "wayland";
      CLUTTER_BACKEND = "wayland";
      XDG_SESSION_TYPE = "wayland";
      XDG_CURRENT_DESKTOP = "Hyprland";
      XDG_SESSION_DESKTOP = "Hyprland";
      ELECTRON_OZONE_PLATFORM_HINT = "wayland";
      _JAVA_AWT_WM_NONREPARENTING = "1";
    }
    // lib.optionalAttrs isNvidia {
      LIBVA_DRIVER_NAME = "nvidia";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      WLR_NO_HARDWARE_CURSORS = "1"; # NVIDIA cursor workaround
    };

  # ---- Fonts: UI + monospace + the glyphs waybar/rofi/dock need --------------
  fonts = {
    enableDefaultPackages = true;
    packages = with pkgs; [
      inter
      jetbrains-mono
      noto-fonts
      noto-fonts-color-emoji
      font-awesome
      nerd-fonts.symbols-only
    ];
    fontconfig.defaultFonts = {
      sansSerif = [ "Inter" "Noto Sans" ];
      serif = [ "Noto Serif" ];
      monospace = [ "JetBrains Mono" ];
      emoji = [ "Noto Color Emoji" ];
    };
  };

  # ---- Compositor-adjacent packages --------------------------------------------
  environment.systemPackages = with pkgs; [
    hyprland
    hyprlock
    hypridle
    hyprpaper
    hyprpicker
    wl-clipboard
    cliphist
    grim
    slurp
    satty
    swappy
    hyprshot
    brightnessctl
    playerctl
    pamixer
    jq # hyprctl JSON parsing in helper scripts
    libnotify
    wl-clip-persist # clipboard survives apps closing
    (writeScriptBin "aegis-aerosnap" (builtins.readFile ../../scripts/aerosnap.sh))
    (writeScriptBin "aegis-show-desktop" (builtins.readFile ../../scripts/show-desktop.sh))
    (writeScriptBin "aegis-screenshot" (builtins.readFile ../../scripts/screenshot.sh))
    (writeScriptBin "aegis-lock" (builtins.readFile ../../scripts/lock.sh))
  ];

  # ---- User-level configuration --------------------------------------------------
  home-manager.users.${user} = { ... }: {
    # Plain-file dotfiles — edit them in the repo, rebuild, done.
    xdg.configFile = {
      "hypr/hyprland.conf".source = ../../dotfiles/hypr/hyprland.conf;
      "hypr/hyprlock.conf".source = ../../dotfiles/hypr/hyprlock.conf;
      "hypr/hypridle.conf".source = ../../dotfiles/hypr/hypridle.conf;
      "hypr/hyprpaper.conf".source = ../../dotfiles/hypr/hyprpaper.conf;
    };

    # Screenshots land here; grim/satty scripts assume it exists.
    home.file."Pictures/Screenshots/.keep".text = "";

    # Wallpaper: generated dark-slate gradient at build time — zero assets.
    # NOTE: $out has no extension, so the encoder is named explicitly
    # (PNG32:) — without it IM falls back to the read-only GRADIENT
    # pseudo-format for writing and the build fails.
    home.file.".local/share/aegis/wallpaper.png".source =
      pkgs.runCommand "aegis-wallpaper" { nativeBuildInputs = [ pkgs.imagemagick ]; } ''
        magick -size 3840x2160 \
          -define gradient:direction=south \
          gradient:'#161922'-'#0d0f14' \
          \( -size 3840x2160 xc:black -fill '#818cf8' \
             -draw "circle 3200,300 3450,300" -blur 0x240 -evaluate multiply 0.35 \) \
          -compose screen -composite \
          \( -size 3840x2160 xc:black -fill '#a5b4fc' \
             -draw "circle 500,1900 950,1900" -blur 0x280 -evaluate multiply 0.25 \) \
          -compose screen -composite \
          PNG32:$out
      '';

    # Autologin path (VM / live ISO): start Hyprland from tty1.
    programs.zsh.profileExtra = lib.mkIf autologin ''
      if [ -z "$WAYLAND_DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
        exec Hyprland
      fi
    '';

    home.stateVersion = "26.05";
  };
}
