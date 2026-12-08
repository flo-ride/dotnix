{
  description = "FloRide NixOS Flakes configurations";

  inputs = {
    # NixOS
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";

    # NixOS Unstable
    nixos-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    # Windows
    nixos-wsl.url = "github:nix-community/NixOS-WSL/main";

    # MacOS
    nix-darwin.url = "github:LnL7/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    # Any
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";

    nixos-unified.url = "github:srid/nixos-unified";

    # Hardware Predefined
    nixos-hardware.url = "github:nixos/nixos-hardware/master";

    # Software inputs
    nix-index-database.url = "github:nix-community/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    # Secrets Management
    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    # Theme
    catppuccin.url = "github:catppuccin/nix/release-26.11";

    # Hyprland
    hyprland.url = "github:hyprwm/Hyprland";

    # DankMaterialShell
    dms.url = "github:AvengeMedia/DankMaterialShell/stable";
    dms.inputs.nixpkgs.follows = "nixpkgs";
    dms-plugin-registry.url = "github:AvengeMedia/dms-plugin-registry";
    dms-plugin-registry.inputs.nixpkgs.follows = "nixpkgs";

    # Dux Calendar (dcal)
    dux-calendar.url = "github:duxlabs-dev/dux-calendar/v2.1.2";
    dux-calendar.inputs.nixpkgs.follows = "nixpkgs";

    # Niri PR for virtual outputs
    niri-pr.url = "github:willybarret/niri/wip/virtual-outputs";
    niri-pr.flake = false;

    # Niri
    niri.url = "github:sodiboo/niri-flake";
    niri.inputs.nixpkgs.follows = "nixpkgs";
    niri.inputs.niri-stable.follows = "niri-pr";
    niri.inputs.niri-unstable.follows = "niri-pr";

    # Neovim
    nixvim.url = "github:nix-community/nixvim/nixos-26.11";
    nixvim.inputs.flake-parts.follows = "flake-parts";
  };

  # Wired using https://nixos-unified.org/autowiring.html
  outputs = inputs:
    inputs.nixos-unified.lib.mkFlake
    {
      inherit inputs;
      root = ./.;

      # nixpkgs 26.11 dropped x86_64-darwin support, so it cannot be evaluated.
      systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];
    };
}
