{pkgs, ...}: {
  fonts = {
    packages = with pkgs; [
      meslo-lgs-nf
      # nerdfonts
    ];
    fontDir.enable = true;
  };

  # enable location service
  location.provider = "geoclue2";

  environment.systemPackages = with pkgs; [
    firefox
    librewolf
    chromium
    bluez
    pipewire
  ];
  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  programs = {
    dconf.enable = true;
    thunar.enable = true;
  };

  services = {
    tumbler.enable = true;
    gvfs.enable = true; # for thunar mounts
    udisks2.enable = true;
    # provide location
    geoclue2 = {
      enable = true;
      appConfig.gammastep = {
        isAllowed = true;
        isSystem = false;
      };
    };

    pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      # jack.enable = true; # deprecated in 26.11: use the pw-jack wrapper
      pulse.enable = true;
    };

    # battery info & stuff
    upower.enable = true;

    flatpak.enable = true;
  };

  # Sound has to be disabled with pipewire.
  # sound.enable = false;

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        # Enable = "Source,Sink,Media,Socket";
        # Shows battery charge of connected devices on supported
        # Bluetooth adapters. Defaults to 'false'.
        Experimental = true;
        # When enabled other devices can connect faster to us, however
        # the tradeoff is increased power consumption. Defaults to
        # 'false'.
        FastConnectable = true;
      };
      Policy = {
        # Enable all controllers when they are found. This includes
        # adapters present on start as well as adapters that are plugged
        # in later on. Defaults to 'true'.
        AutoEnable = true;
      };
    };
  };

  security = {
    # userland niceness
    rtkit.enable = true;
  };

  nixpkgs.config.permittedInsecurePackages = [
    "electron-39.8.10" # For bitwarden-desktop only waiting for https://github.com/bitwarden/clients/pull/20448
  ];

  xdg.portal.enable = true;
}
