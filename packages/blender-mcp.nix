{
  lib,
  fetchgit,
  python3,
}:
let
  pname = "blender-mcp";
  version = "1.0.3";

  # Official Blender MCP server (lab/blender_mcp). The repository holds both the
  # Blender add-on and the MCP server; only the server part (`mcp/`) is packaged.
  src = fetchgit {
    url = "https://projects.blender.org/lab/blender_mcp.git";
    rev = "2cea8d566dde07fbac28a61d698909d69724e853";
    hash = "sha256-pYeByO4Oi5eyynsJhGVd1vBWXHvhGn+Y5LGit6Kazlw=";
  };
in
  python3.pkgs.buildPythonApplication {
    inherit pname version;

    src = "${src}/mcp";

    pyproject = true;
    build-system = [python3.pkgs.setuptools];
    dependencies = with python3.pkgs; [
      docutils
      # Upstream requires mcp<2; nixpkgs' default `mcp` is 2.x since 26.11.
      mcp_1
      pyyaml
    ];

    # Upstream tests spawn a headless Blender instance.
    doCheck = false;

    meta = {
      description = "Official MCP server for Blender";
      homepage = "https://www.blender.org/lab/mcp-server/";
      license = lib.licenses.gpl3Plus;
      mainProgram = pname;
      platforms = ["x86_64-linux" "aarch64-linux"];
    };
  }
