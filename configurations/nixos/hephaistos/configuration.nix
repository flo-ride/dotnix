{
  pkgs,
  lib,
  ...
}: {
  imports = [./hardware-configuration.nix];

  modules.gui.wayland.niri.enable = true;
  modules.gui.wayland.hyprland.enable = false;
  modules.gui.xserver.enable = false;

  # Decrypt the user secrets (SSH public keys, tokens) at boot with the host key.
  modules.security.userSecrets.enable = true;

  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.efi.efiSysMountPoint = "/boot/efi";
  boot.loader.grub.enable = true;
  boot.loader.grub.efiSupport = true;
  boot.loader.grub.device = "nodev";
  boot.loader.grub.useOSProber = true;

  # nixpkgs.hostPlatform = "x86_64-linux";

  networking.hostName = "hephaistos";

  # TODO: Maybe move this
  networking.networkmanager.enable = true;

  # TODO: Maybe move this
  console.keyMap = "uk";

  # Enable PCSCD for smart card
  services.pcscd.enable = true;

  # Digital
  services.fprintd.enable = true;

  # Used for backwards compatibility, please read the changelog before changing.
  # $ darwin-rebuild changelog
  system.stateVersion = "24.11";

  environment.systemPackages = with pkgs; [
    kicad
    freecad-wayland
  ];

  users.users.floride.openssh.authorizedKeys.keys = lib.mkForce [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDIugfQz7O1Cu1mhBkITwRby4X8vkSVHPaWlkbH0aa0e" # Hephaistos OpenSSH
  ];
}
