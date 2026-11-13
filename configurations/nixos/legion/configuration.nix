{pkgs, ...}: let
in {
  imports = [./hardware-configuration.nix];

  modules.gui.wayland.hyprland.enable = true;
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

  networking.hostName = "legion";

  # TODO: Maybe move this
  networking.networkmanager.enable = true;
  networking.nameservers = ["8.8.8.8" "1.1.1.1"];

  # TODO: Maybe move this
  console.keyMap = "uk";

  time.hardwareClockInLocalTime = true;

  # Used for backwards compatibility, please read the changelog before changing.
  # $ darwin-rebuild changelog
  system.stateVersion = "24.11";

  environment.systemPackages = with pkgs; [
    kicad
    freecad-wayland
    bambu-studio
  ];
}
