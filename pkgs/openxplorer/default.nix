# OpenXplorer's native Rust + GTK 4 application, not the documentation site.
# Keep the stable application ID aligned with upstream's release packages.
{
  lib,
  stdenv,
  rustPlatform,
  fetchurl,
  pkg-config,
  wrapGAppsHook4,
  python3,
  desktop-file-utils,
  appstream,
  gtk4,
  glib,
  sqlite,
  libsoup_3,
  glib-networking,
  hicolor-icon-theme,
  gst_all_1,
}:

let
  version = "2.1.5";
  revision = "6abbba26cc7fc602f2274e49b0f4466053d9b72c";
  releaseDir = "target/${stdenv.hostPlatform.config}/release";
in
rustPlatform.buildRustPackage {
  pname = "openxplorer";
  inherit version;

  # A flat archive hash avoids conflating it with an unpacked fetchzip hash.
  src = fetchurl {
    name = "openxplorer-${version}-source.tar.gz";
    url = "https://codeload.github.com/AKolenda/openxplorer/tar.gz/${revision}";
    hash = "sha256-kPowRrwC/YHQqH1bX4AacfN4HLTs4OAVkaJOXEiextA=";
  };

  sourceRoot = "openxplorer-${revision}/native";
  cargoLock.lockFile = ./Cargo.lock;

  # Upstream's plain build defaults to the preview ID. Release packages must
  # explicitly select the stable ID used by its desktop and D-Bus contracts.
  OX_APP_ID = "io.winspace.Development";

  nativeBuildInputs = [
    pkg-config
    wrapGAppsHook4
    python3
    desktop-file-utils
    appstream
  ];

  buildInputs = [
    gtk4
    glib
    sqlite
    libsoup_3
    glib-networking
    hicolor-icon-theme
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
  ];

  cargoBuildFlags = [
    "--package" "ox-app" "--bin" "openxplorer-native"
    "--package" "ox-core" "--bin" "openxplorer-mount-share"
    "--package" "ox-core" "--bin" "openxplorer-admin-delete"
  ];

  # The full upstream test workspace includes GUI/session fixtures. Package
  # metadata is validated below; the EleutheriaOS ISO test launches the app.
  doCheck = false;

  postPatch = ''
    # Upstream otherwise hard-codes FHS locations for restarts, its optional
    # SMB mount helper and its per-user FileManager1 registration.
    substituteInPlace crates/ox-core/src/update/restart.rs \
      --replace-fail '"/usr/bin/openxplorer"' '"${placeholder "out"}/bin/openxplorer"'
    substituteInPlace crates/ox-core/src/network/mount_plan.rs \
      --replace-fail '/usr/bin/openxplorer-mount-share' '${placeholder "out"}/bin/openxplorer-mount-share'
    substituteInPlace crates/ox-core/src/integration/reveal.rs \
      --replace-fail '/usr/bin/winspace' '${placeholder "out"}/bin/winspace'
  '';

  installPhase = ''
    runHook preInstall

    # Use upstream's own release installer for the real binary, helpers,
    # stable desktop file, AppStream metadata, icon, translations and D-Bus
    # activation files. It also carries the required third-party licences.
    python3 tools/package_data.py \
      --app-id io.winspace.Development \
      --layout fhs \
      --program "${releaseDir}/openxplorer-native" \
      --mount-helper "${releaseDir}/openxplorer-mount-share" \
      --admin-delete "${releaseDir}/openxplorer-admin-delete" \
      --destdir "$out"

    mv "$out/usr/"* "$out/"
    rmdir "$out/usr"

    substituteInPlace "$out/share/dbus-1/services/io.winspace.Development.service" \
      --replace-fail '/usr/bin/openxplorer' "$out/bin/openxplorer"
    substituteInPlace "$out/share/polkit-1/actions/io.winspace.Development.policy" \
      --replace-fail \
      '/usr/libexec/openxplorer/openxplorer-admin-delete' \
      "$out/libexec/openxplorer/openxplorer-admin-delete"

    desktop-file-validate "$out/share/applications/io.winspace.Development.desktop"
    appstreamcli validate --no-net "$out/share/metainfo/io.winspace.Development.metainfo.xml"

    runHook postInstall
  '';

  # wrapGAppsHook4 renames the real executable to .openxplorer-wrapped.
  # Upstream locates its privileged helper relative to current_exe(), so
  # provide the matching Nix layout and keep the polkit action path exact.
  postFixup = ''
    if [ -x "$out/bin/.openxplorer-wrapped" ]; then
      mkdir -p "$out/libexec/.openxplorer-wrapped"
      ln -sf ../openxplorer/openxplorer-admin-delete \
        "$out/libexec/.openxplorer-wrapped/openxplorer-admin-delete"
      substituteInPlace "$out/share/polkit-1/actions/io.winspace.Development.policy" \
        --replace-fail \
        "$out/libexec/openxplorer/openxplorer-admin-delete" \
        "$out/libexec/.openxplorer-wrapped/openxplorer-admin-delete"
    fi
    test -x "$out/bin/openxplorer"
    test -x "$out/bin/openxplorer-mount-share"
    test -s "$out/share/applications/io.winspace.Development.desktop"
  '';

  passthru = {
    applicationId = "io.winspace.Development";
    desktopFileName = "io.winspace.Development.desktop";
  };

  meta = {
    description = "Explorer-style native GTK 4 local and SMB file manager";
    homepage = "https://github.com/AKolenda/openxplorer";
    license = lib.licenses.agpl3Only;
    mainProgram = "openxplorer";
    platforms = lib.platforms.linux;
  };
}
