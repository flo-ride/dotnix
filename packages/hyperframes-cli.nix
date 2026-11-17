{
  chromium,
  ffmpeg,
  lib,
  nodejs,
  whisper-cpp,
  writeShellApplication,
}:
# HyperFrames is not packaged in nixpkgs and cannot be built from npm here
# (native modules + models downloaded at runtime), so the CLI is run through
# npx and cached in ~/.npm/_npx.
writeShellApplication {
  name = "hyperframes";
  runtimeInputs = [
    nodejs
    ffmpeg
    chromium
    whisper-cpp
  ];
  text = ''
    # Render with the nixpkgs Chromium instead of the Chrome build the CLI would
    # download (which is not runnable on NixOS).
    export HYPERFRAMES_BROWSER_PATH="${chromium}/bin/chromium"

    exec npx --yes hyperframes@latest "$@"
  '';

  meta = {
    description = "HeyGen HyperFrames CLI, create HTML video compositions";
    homepage = "https://hyperframes.heygen.com/packages/cli";
    license = lib.licenses.asl20;
    mainProgram = "hyperframes";
    platforms = ["x86_64-linux"];
  };
}
