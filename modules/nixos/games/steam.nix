{ flake
, config
, pkgs
, lib
, ...
}:
let
  inherit (flake) inputs;
  inherit (inputs) self;
  cfg = config.modules.games;
in
{
  options.modules.games.driPrime = lib.mkOption {
    type = lib.types.str;
    default = "";
    example = "pci-0000_03_00_0";
    description = ''
      DRI_PRIME value exported to the Steam process, and therefore inherited by
      every game it launches. On a hybrid machine the desktop runs on the
      integrated GPU, so games must be rendered by the discrete card: this
      replaces setting a launch option game by game. Empty leaves Steam's
      default rendering device untouched.
    '';
  };

  config = {
    programs.steam = {
      enable = true;
      remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
      dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
      localNetworkGameTransfers.openFirewall = true; # Open ports in the firewall for Steam Local Network Game Transfers
      protontricks.enable = true;

      package = pkgs.steam.override (
        lib.optionalAttrs (cfg.driPrime != "") {
          extraEnv = { DRI_PRIME = cfg.driPrime; };
        }
      );
    };
    programs.gamemode.enable = true;

    environment.systemPackages = with pkgs; [
      gamescope
      r2modman
      lutris
    ];

    nixpkgs.config.allowUnfreePredicate = pkg:
      builtins.elem (lib.getName pkg) [
        "steam"
        "steam-original"
        "steam-unwrapped"
        "steam-run"
      ];
  };
}
