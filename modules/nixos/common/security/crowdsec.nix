{
  flake,
  pkgs,
  ...
}: let
  unstablePkgs = flake.inputs.nixos-unstable.legacyPackages.${pkgs.stdenv.hostPlatform.system};
in {
  disabledModules = ["services/security/crowdsec.nix"];
  imports = [
    "${flake.inputs.nixos-unstable}/nixos/modules/services/security/crowdsec/default.nix"
  ];

  # The unstable module documents a `sec-crowdsec-reset` anchor that is unknown
  # to the 26.05 manual redirects, which would fail the manual build.
  documentation.nixos.checkRedirects = false;

  services.crowdsec = {
    enable = true;
    package = unstablePkgs.crowdsec;
    autoUpdateService = true;

    readOnlyPaths = ["/var/log/audit"];

    settings.acquisitions = [
      {
        source = "journalctl";
        journalctl_filter = ["_TRANSPORT=journal"];
        labels.type = "syslog";
      }
      {
        filename = "/var/log/audit/audit.log";
        labels.type = "auditd";
      }
    ];
  };

  services.crowdsec-firewall-bouncer = {
    enable = false;
  };
}
