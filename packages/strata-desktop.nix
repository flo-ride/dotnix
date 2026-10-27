{
  appimageTools,
  fetchurl,
  lib,
}: let
  pname = "strata-desktop";
  version = "0.2.6";
  src = fetchurl {
    url = "https://github.com/Niko1221/Strata/releases/download/v${version}/Strata-${version}-linux-x86_64.AppImage";
    hash = "sha256-a1Er+rMmFiawpNFJP6QU8FytED9RQP6BfGMJSkpQKFg=";
  };
  contents = appimageTools.extractType2 {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;

    extraInstallCommands = ''
      install -Dm444 ${contents}/usr/share/applications/Strata.desktop \
        $out/share/applications/${pname}.desktop
      substituteInPlace $out/share/applications/${pname}.desktop \
        --replace-fail 'Exec=strata-desktop' "Exec=$out/bin/${pname}"
      install -Dm444 ${contents}/usr/share/icons/hicolor/512x512/apps/strata-desktop.png \
        $out/share/icons/hicolor/512x512/apps/${pname}.png
    '';

    meta = {
      description = "Local AI chat, coding and image assistant";
      homepage = "https://github.com/Niko1221/Strata";
      license = lib.licenses.mit;
      mainProgram = pname;
      platforms = ["x86_64-linux"];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };
  }
