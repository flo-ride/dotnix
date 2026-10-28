{
  config,
  lib,
  pkgs,
  ...
}: let
  # Use the package actually running as the DMS service (IPC path match).
  dms = config.programs.dank-material-shell.package;
  lock = "${lib.getExe dms} ipc call lock lock";
  hyprctl = "${pkgs.hyprland}/bin/hyprctl";
  brightnessctl = "${lib.getExe pkgs.brightnessctl}";
  systemctl = "${pkgs.systemd}/bin/systemctl";
  loginctl = "${pkgs.systemd}/bin/loginctl";

  enableSuspend = config.enableSuspend;
  suspendListener =
    lib.optional enableSuspend
    {
      timeout = 1800; # 30min
      on-timeout = "${systemctl} suspend"; # suspend pc
    };
  cfg = config.modules.gui.wayland.hyprland;
in {
  config = lib.mkIf cfg.enable {
    services.hypridle = {
      enable = true;
      settings = {
        general = {
          lock_cmd = "${lock}"; # lock screen
          before_sleep_cmd = "${loginctl} lock-session"; # lock before suspend.
          after_sleep_cmd = "${hyprctl} dispatch dpms on"; # to avoid having to press a key twice to turn on the display.
          ignore_dbus_inhibit = false;
        };

        listener =
          [
            {
              timeout = 120; # 2min.
              on-timeout = "${brightnessctl} -sd rgb:kbd_backlight set 0"; # turn off keyboard backlight.
              on-resume = "${brightnessctl} -rd rgb:kbd_backlight"; # turn on keyboard backlight.
            }

            {
              timeout = 150; # 2.5min.
              on-timeout = "${brightnessctl} -s set 10"; # set monitor backlight to minimum, avoid 0 on OLED monitor.
              on-resume = "${brightnessctl} -r"; # monitor backlight restor.
            }

            {
              timeout = 300; # 5min
              on-timeout = "${loginctl} lock-session"; # lock screen when timeout has passed
            }

            {
              timeout = 330; # 5.5min
              on-timeout = "${hyprctl} dispatch dpms off"; # screen off when timeout has passed
              on-resume = "${hyprctl} dispatch dpms on"; # screen on when activity is detected after timeout has fired.
            }
          ]
          ++ suspendListener;
      };
    };
  };
}
