{
  appimageTools,
  fetchurl,
  lib,
}: let
  pname = "hyperframes-studio";
  # Upstream ships no semantic version in the AppImage: use the build label from
  # resources/build.json next to the download date.
  version = "b1028-unstable-2026-11-15";
  src = fetchurl {
    url = "https://static.heygen.ai/hyperframes-oss/desktop/HyperFrames-x86_64.AppImage";
    hash = "sha256-1uItZGFEpLlZMSPxtgYQQ1v9dQMFhcP+jhyUGJH/iso=";
  };
  contents = appimageTools.extractType2 {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;

    extraInstallCommands = ''
      install -Dm444 ${contents}/dev.hyperframes.desktop.desktop \
        $out/share/applications/${pname}.desktop
      substituteInPlace $out/share/applications/${pname}.desktop \
        --replace-fail 'Exec=AppRun' "Exec=$out/bin/${pname}"
      install -Dm444 ${contents}/dev.hyperframes.desktop.png \
        $out/share/icons/hicolor/1024x1024/apps/${pname}.png
    '';

    meta = {
      description = "HeyGen HyperFrames Studio, make videos with an AI agent";
      homepage = "https://hyperframes.heygen.com";
      license = lib.licenses.asl20;
      mainProgram = pname;
      platforms = ["x86_64-linux"];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };
  }
