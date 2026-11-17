{pkgs, ...}: {
  modules.gui.wayland.hyprland.enable = false;
  modules.gui.wayland.niri.enable = true;
  modules.gui.dictation.enable = true;
  enableSuspend = false;

  # HyperFrames (HeyGen): build videos from HTML with an AI agent.
  # Studio is the desktop app, the CLI is what the agent drives (`hyperframes`).
  home.packages = [
    (pkgs.callPackage ../../packages/hyperframes-studio.nix {})
    (pkgs.callPackage ../../packages/hyperframes-cli.nix {})
  ];

  wayland.windowManager.hyprland.settings = {
    monitor = [
      {
        output = "DP-1";
        mode = "3440x1440@60";
        position = "1920x0";
        scale = 1;
      }
      {
        output = "HDMI-A-1";
        mode = "1920x1080";
        position = "0x120";
        scale = 1;
      }
    ];
  };
}
