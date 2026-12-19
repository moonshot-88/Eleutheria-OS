# EleutheriaOS Plymouth theme. All raster assets are generated at build time
# from generate_assets.py (Pillow only); no binary images are committed.
# Produces background.png, background-flash.png, black.png and one
# transparent glyph-XX.png per character of the "EleutheriaOS" wordmark,
# installed alongside eleutheria.plymouth and eleutheria.script.
{
  lib,
  stdenvNoCC,
  python313Packages,
  dejavu_fonts,
}:

stdenvNoCC.mkDerivation {
  pname = "eleutheria-plymouth-theme";
  version = "0.1.0";

  src = ./.;

  nativeBuildInputs = [
    python313Packages.python
    python313Packages.pillow
  ];

  FONT_FILE = "${dejavu_fonts}/share/fonts/truetype/DejaVuSans-Bold.ttf";

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild
    python3 ${./generate_assets.py} build/assets
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    themeDir=$out/share/plymouth/themes/eleutheria
    mkdir -p "$themeDir"
    cp build/assets/background.png "$themeDir/background.png"
    cp build/assets/background-flash.png "$themeDir/background-flash.png"
    cp build/assets/black.png "$themeDir/black.png"
    cp build/assets/glyph-*.png "$themeDir/"
    cp ${./eleutheria.script} "$themeDir/eleutheria.script"
    substitute ${./eleutheria.plymouth} "$themeDir/eleutheria.plymouth" \
      --subst-var out
    runHook postInstall
  '';

  meta = with lib; {
    description = "Event-driven EleutheriaOS Plymouth boot splash theme";
    license = licenses.mit;
    platforms = platforms.linux;
  };
}
