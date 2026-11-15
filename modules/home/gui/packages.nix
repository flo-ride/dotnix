{
  pkgs,
  flake,
  ...
}: let
  unstablePkgs = flake.inputs.nixos-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in {
  home.packages = with pkgs; [
    # Tools
    pavucontrol
    networkmanagerapplet
    pulsemixer
    brightnessctl

    # Dev
    libreoffice

    # AI
    (pkgs.callPackage ../../../packages/strata-desktop.nix {})

    # Chat
    element-desktop

    # Productivity
    unstablePkgs.super-productivity

    # Vencord/OpenAsar (and Equibop/Equicord) crash the Discord renderer on the
    # current Discord web build here: `i.A is not a constructor`, leaving a
    # black (Discord) or white (Equibop) window. Stock Discord works fine.
    discord

    # Fun
    spotify

    # SSH
    xpipe

    # Password
    unstablePkgs.bitwarden-desktop

    # Moonlight
    moonlight-qt

    feh
  ];
}
