{
  flake,
  lib,
  config,
  ...
}: let
  cfg = config.modules.security.userSecrets;

  userHome = config.users.users.${cfg.user}.home;

  # Secret name in secrets.yaml -> file name under ~/.ssh
  sshKeys = {
    common_ssh_pub = "common_ssh.pub";
    forgejo_floride_pub = "forgejo_floride.pub";
    gitlab_ssh_pub = "gitlab.pub";
    hades_ssh_pub = "hades_ssh.pub";
    apollon_ssh_pub = "apollon_ssh.pub";
    cronos_ssh_pub = "cronos_ssh.pub";
  };

  # Secrets belong to a regular user instead of root.
  userSecret = path: {
    inherit path;
    owner = cfg.user;
    mode = "0400";
  };
in {
  imports = [
    flake.inputs.sops-nix.nixosModules.sops
  ];

  options.modules.security.userSecrets = {
    enable = lib.mkEnableOption "user secrets decrypted at boot with the host SSH key";

    user = lib.mkOption {
      type = lib.types.str;
      default = builtins.head config.myusers;
      description = "User owning the decrypted secrets.";
    };
  };

  config = lib.mkMerge [
    {
      # Host key based decryption: available before login, no user key needed.
      sops = {
        defaultSopsFile = ../../../../secrets.yaml;
        age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
      };
    }

    (lib.mkIf cfg.enable {
      sops.secrets =
        lib.mapAttrs' (name: file:
          lib.nameValuePair "ssh/${name}" (userSecret "${userHome}/.ssh/${file}"))
        sshKeys
        // {
          "opencode/grafana_service_account_token" = userSecret "${userHome}/.config/opencode/secrets/grafana_service_account_token";
        };
    })
  ];
}
