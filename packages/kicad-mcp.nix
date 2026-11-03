{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  kicad,
  makeWrapper,
  nodejs,
  python3,
}: let
  pname = "kicad-mcp";
  version = "2.8.3";

  # The upstream project requires the pure-python `kicad-skip` library for
  # schematic manipulation. It is not packaged in nixpkgs, so vendor it here.
  kicad-skip = python3.pkgs.buildPythonPackage rec {
    pname = "kicad-skip";
    version = "0.2.5";

    src = python3.pkgs.fetchPypi {
      inherit pname version;
      hash = "sha256-3GtHIV2h6C8syFZ/Dx6OWsgpf14ZQdlnGS4EM4DgjIM=";
    };

    pyproject = true;
    build-system = [python3.pkgs.setuptools];
    dependencies = [python3.pkgs.sexpdata];

    doCheck = false;

    meta = {
      description = "Python library for manipulating KiCad schematic files";
      homepage = "https://github.com/psychogenic/kicad-skip";
      license = lib.licenses.mit;
    };
  };

  # Interpreted python side of the server (kicad_interface.py + API adapters).
  pythonEnv = python3.withPackages (ps: [
    ps.sexpdata
    ps.kicad-python
    ps.pymupdf
    ps.cairosvg
    ps.colorlog
    ps.pydantic
    ps.requests
    ps.python-dotenv
    ps.pillow
    kicad-skip
  ]);

  # nixpkgs' `kicad` wrapper does not re-export the python bindings, they live
  # in the unwrapped `kicad.base` output (`pcbnew`, `_pcbnew.so`).
  kicadPythonPath = "${kicad.base}/lib/python${python3.pythonVersion}/site-packages";
in
  buildNpmPackage {
    inherit pname version;

    src = fetchFromGitHub {
      owner = "mixelpixx";
      repo = "KiCAD-MCP-Server";
      tag = "v${version}";
      hash = "sha256-n5o+Sbl00CjKhvJUlAG+e4yhky7zJtaBwJVQUrVOLcI=";
    };

    npmDepsHash = "sha256-QWGd2FQhn7uvYTPb7zF3qkIO2s/lQPQDl5kDkvKY17Q=";

    nativeBuildInputs = [makeWrapper];

    # `npm run build` (tsc) runs before installPhase via buildNpmPackage.
    installPhase = ''
      runHook preInstall

      mkdir -p $out/lib/kicad-mcp
      cp -r dist python config node_modules package.json $out/lib/kicad-mcp/

      runHook postInstall
    '';

    postInstall = ''
      makeWrapper ${lib.getExe nodejs} $out/bin/${pname} \
        --add-flags "$out/lib/kicad-mcp/dist/index.js" \
        --prefix PATH : ${lib.makeBinPath [kicad pythonEnv]} \
        --set-default KICAD_PYTHON ${lib.getExe pythonEnv} \
        --set-default KICAD_BACKEND auto \
        --prefix PYTHONPATH : ${kicadPythonPath} \
        --set-default NODE_ENV production
    '';

    meta = {
      description = "MCP server for AI-assisted PCB design with KiCad";
      homepage = "https://github.com/mixelpixx/KiCAD-MCP-Server";
      license = lib.licenses.mit;
      mainProgram = pname;
      platforms = ["x86_64-linux" "aarch64-linux"];
    };
  }
