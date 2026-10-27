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

    # Productivity
    (discord.override {
      withOpenASAR = true;
      withVencord = true;
    })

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
