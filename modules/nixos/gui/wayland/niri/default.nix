{
  config,
  lib,
  pkgs,
  flake,
  ...
}: let
  cfg = config.modules.gui.wayland.niri;
in {
  options.modules.gui.wayland.niri.enable = lib.mkEnableOption "Niri Wayland compositor";

  config = lib.mkIf cfg.enable {
    services.gnome.gnome-keyring.enable = true;

    nixpkgs.overlays = [
      # Build niri (and everything it links) against the system nixpkgs, so the
      # compositor uses the same glibc/Mesa as /run/opengl-driver (a mismatched
      # build cannot open the DRM devices and leaves the session with no UI).
      flake.inputs.niri.overlays.niri

      # niri-flake still requires libdisplay-info 0.2, which nixpkgs 26.11
      # removed in favour of 0.3, so the 0.2 recipe is re-added here.
      (_final: prev: {
        libdisplay-info_0_2 = prev.callPackage
          (import (prev.path + "/pkgs/by-name/li/libdisplay-info/generic.nix") {
            version = "0.2.0";
            hash = "sha256-6xmWBrPHghjok43eIDGeshpUEQTuwWLXNHg7CnBUt3Q=";
          })
          {};
      })
    ];

    # Make sure niri is available in the display manager (SDDM)
    services.displayManager.sessionPackages = [pkgs.niri-unstable];

    programs.niri = {
      enable = true;
      package = pkgs.niri-unstable;
    };

    xdg.portal = {
      enable = true;
      extraPortals = with pkgs; [
        xdg-desktop-portal-gtk
        xdg-desktop-portal-gnome
      ];
      config.niri = {
        default = lib.mkForce ["gtk" "gnome"];
        "org.freedesktop.impl.portal.FileChooser" = lib.mkForce ["gtk"];
        "org.freedesktop.impl.portal.ScreenCast" = lib.mkForce ["gnome"];
        "org.freedesktop.impl.portal.Screenshot" = lib.mkForce ["gnome"];
        "org.freedesktop.impl.portal.Secret" = lib.mkForce ["gnome"];
      };
    };
  };
}
