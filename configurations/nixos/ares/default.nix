# See /modules/nixos/* for actual settings
# This file is just *top-level* configuration.
{ flake, ... }:
let
  inherit (flake) inputs;
  inherit (inputs) self;
in
{
  imports = [
    inputs.nixos-hardware.nixosModules.common-cpu-amd
    inputs.nixos-hardware.nixosModules.common-gpu-amd
    self.nixosModules.default
    self.nixosModules.gui
    self.nixosModules.syncthing
    self.nixosModules.games
    self.nixosModules.docker
    self.nixosModules.vpn
    self.nixosModules.ai
    self.nixosModules.sunshine
    self.nixosModules.no-suspend
    self.nixosModules.vm
    self.nixosModules.alloy
    {
      home-manager.sharedModules = [
        self.homeModules.dev
        self.homeModules.gui
        self.homeModules.ares
      ];
    }
    ./configuration.nix
  ];

  config = {
    modules.system.no-suspend.enable = true;

    # The desktop runs on the iGPU, so Steam (and every game it spawns) has to
    # be told to render on the RX 9070 XT through PRIME offload.
    modules.games.driPrime = "pci-0000_03_00_0";

    # Windows gaming guest: the RX 9070 XT is lent to it while it runs and
    # given back to the host (ROCm, Steam) when it stops. The host display
    # stays on the iGPU, which is also what Looking Glass renders on.
    modules.virtualisation = {
      enable = true;
      user = "floride";

      gpuPassthrough = {
        enable = true;
        mode = "dynamic";
        devices = [ "0000:03:00.0" ];
        vfioIds = [ "1002:7550" ];

        # The B850 EAGLE ICE IVRS declares three IVMD exclusion ranges covering
        # every device on buses 0-15 (flags 0x08). The kernel turns those into
        # IOMMU_RESV_DIRECT regions, so VFIO refuses any passthrough with
        # "Firmware has requested this device have a 1:1 IOMMU mapping".
        # IVRS.aml is the firmware table with those three flags byte cleared
        # (0x08 -> 0x00), which matches the effect of the upstream fix that is
        # still under review. Regenerate it after a BIOS update:
        #   pkexec cp /sys/firmware/acpi/tables/IVRS /tmp/IVRS.bin
        #   then clear bits 3 of the flags of each type 0x22 entry and fix the
        #   checksum (byte 9), as done in this repository.
        acpiTables = {
          IVRS = ./vm/IVRS.aml;
        };
        # Every unit listed here keeps a render node open, which makes the
        # unbind fail. whisper-server is a Vulkan build (it enumerates both
        # GPUs) and lactd polls the card for fan/clock control.
        holdUnits = [
          "llama-swap.service"
          "whisper-server.service"
          "lactd.service"
        ];

        # GNOME's portal enumerates every GPU for screencasting and keeps the
        # discrete render node open. It is a D-Bus/desktop unit, so it lives in
        # the user manager, not the system one. Sunshine is deliberately absent:
        # it renders nothing and encodes on the iGPU (wlgrab + VAAPI on the
        # secondary render node), so a stream keeps running while the guest owns
        # the discrete card.
        holdUserUnits = [
          "xdg-desktop-portal-gnome.service"
        ];
      };
    };
  };
}
