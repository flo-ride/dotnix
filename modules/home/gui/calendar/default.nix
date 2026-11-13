{ flake, ... }: {
  imports = [
    flake.inputs.dux-calendar.homeModules.dank-calendar
  ];

  programs.dank-calendar = {
    enable = true;

    systemd = {
      enable = true; # Auto-start dcal.service (calendar daemon, hidden)
      restartIfChanged = true; # Restart dcal.service when the package changes
    };

    # UI settings written to ~/.config/dankcal/ui-settings.json
    settings = {
      remindersEnabled = true;
      use24HourClock = true;
    };
  };
}
