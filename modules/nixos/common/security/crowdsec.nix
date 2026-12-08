{
  pkgs,
  ...
}: {
  services.crowdsec = {
    enable = true;
    package = pkgs.crowdsec;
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
