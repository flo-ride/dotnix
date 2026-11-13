# Placeholder kept for auto-wiring: user level SOPS is disabled on purpose.
#
# The home-manager `sops-nix` service could never decrypt at boot, because it
# needs ~/.config/sops/age/keys.txt, which is only kept in Bitwarden.
# User secrets are now declared at the NixOS level instead (decrypted with the
# host SSH key): see modules/nixos/common/security/secret.nix
{}
