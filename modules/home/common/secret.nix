# User level SOPS secrets are intentionally not used anymore.
#
# They used to be decrypted by the `sops-nix` *user* service, which requires
# ~/.config/sops/age/keys.txt. That key is Bitwarden-only (see the `sops-bw` and
# `with-sops-key` fish functions in ./shell.nix) and therefore absent at boot:
# the service failed silently on every reboot and the symlinks in ~/.ssh
# (e.g. ~/.ssh/common_ssh.pub) were left dangling.
#
# Secrets are now declared at the NixOS level, where they are decrypted with the
# host SSH key before login:
#   modules/nixos/common/security/secret.nix
# Keep using `with-sops-key sops secrets.yaml` to *edit* the secrets file.
{}
