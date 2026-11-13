{...}: {
  imports = [];

  networking.hostName = "erge";

  # Decrypt the user secrets (SSH public keys, tokens) at boot with the host key.
  modules.security.userSecrets.enable = true;

  system.stateVersion = "25.05";
}
