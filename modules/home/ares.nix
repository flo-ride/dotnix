{ pkgs, ... }: {
  modules.gui.wayland.hyprland.enable = false;
  modules.gui.wayland.niri.enable = true;
  modules.gui.dictation.enable = true;
  # Whisper on Vulkan defaults to the first enumerated GPU, which is now the
  # iGPU (15x slower). Pin it to the RX 9070 XT; if the VM holds the card,
  # whisper falls back to the CPU by itself.
  modules.gui.dictation.vkDevice = "1002:7550";
  enableSuspend = false;

  # libvirt defaults to qemu:///session for a normal user, which cannot use
  # swtpm, /var/lib/libvirt or the system network. Always talk to the system
  # daemon instead of typing -c qemu:///system everywhere.
  home.sessionVariables.LIBVIRT_DEFAULT_URI = "qemu:///system";

  # A dummy HDMI plug sits on the RX 9070 XT to give the guest a display. The
  # host must ignore that output: otherwise niri keeps the passed-through card
  # open for KMS, which breaks the hand-over (and leaves a ghost output behind).
  programs.niri.settings.outputs."HDMI-A-1".off = true;

  # The RX 9070 XT is handed to the Windows guest on demand, so niri must
  # never render on it: if the compositor held that render node, the hand-over
  # would fail (or take the compositor down with it). Addressed by PCI path so
  # the render node number does not matter; this is the Radeon iGPU.
  programs.niri.settings.debug.render-drm-device = "/dev/dri/by-path/pci-0000:11:00.0-render";

  # HyperFrames (HeyGen): build videos from HTML with an AI agent.
  # Studio is the desktop app, the CLI is what the agent drives (`hyperframes`).
  home.packages = [
    (pkgs.callPackage ../../packages/hyperframes-studio.nix { })
    (pkgs.callPackage ../../packages/hyperframes-cli.nix { })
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
