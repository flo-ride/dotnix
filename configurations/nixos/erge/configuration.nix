{lib, ...}: {
  imports = [];

  networking.hostName = "erge";

  # Decrypt the user secrets (SSH public keys, tokens) at boot with the host key.
  modules.security.userSecrets.enable = true;

  # AppArmor is not usable inside WSL, and its profiles fail to evaluate there
  # (the WSL module disables /etc/resolv.conf, which the AppArmor includes read).
  security.apparmor.enable = lib.mkForce false;

  system.stateVersion = "25.05";
}
