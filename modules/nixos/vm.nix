{ config
, lib
, pkgs
, ...
}:
let
  cfg = config.modules.virtualisation;
  gpu = cfg.gpuPassthrough;

  /*
     Hands the discrete GPU back and forth between the host (amdgpu) and the
     guest (vfio-pci). Only used in "dynamic" mode: in "boot" mode the GPU is
     bound to vfio-pci by the kernel command line and never reaches the host.
  */
  gpuSwitch = pkgs.writeShellApplication {
    name = "gpu-switch";
    runtimeInputs = [ pkgs.coreutils pkgs.gnugrep pkgs.nftables pkgs.psmisc pkgs.systemd ];
    text = ''
      GPUS=(
      ${lib.concatStringsSep "\n" (map (dev: "  ${dev}") gpu.devices)}
      )

      HOLD_UNITS=(
      ${lib.concatStringsSep "\n" (map (unit: "  ${unit}") gpu.holdUnits)}
      )

      HOLD_USER_UNITS=(
      ${lib.concatStringsSep "\n" (map (unit: "  ${unit}") gpu.holdUserUnits)}
      )

      USER_NAME="${cfg.user}"




      log() { printf '[gpu-switch] %s\n' "$*" >&2; }

      driver_of() {
        local link="/sys/bus/pci/devices/$1/driver"
        local target
        if [ -e "$link" ]; then
          target=$(readlink -f "$link")
          printf '%s\n' "''${target##*/}"
        fi
      }

      stop_units() {
        local unit
        for unit in "''${HOLD_UNITS[@]}"; do
          if systemctl is-active --quiet "$unit"; then
            log "stopping $unit, it holds the GPU"
            systemctl stop "$unit"
          fi
        done

        for unit in "''${HOLD_USER_UNITS[@]}"; do
          if systemctl --machine="$USER_NAME@.host" --user is-active --quiet "$unit" 2>/dev/null; then
            log "stopping user unit $unit, it holds the GPU"
            systemctl --machine="$USER_NAME@.host" --user stop "$unit" || true
          fi
        done
      }

      # Steam is started by the shell in a transient scope (app-dms-steam-*.scope)
      # whose name changes on every launch, so it cannot be listed above like a
      # regular unit. Its CEF helpers open the discrete render node even though
      # the compositor renders on the iGPU, which blocks the hand-over. Match the
      # scope by pattern, and fall back to the helper name when Steam was started
      # outside the desktop shell.
      stop_steam() {
        local scope scopes
        scopes=$(systemctl --machine="$USER_NAME@.host" --user show \
          'app-dms-steam-*.scope' -p Id --value 2>/dev/null || true)
        while IFS= read -r scope; do
          [ -n "$scope" ] || continue
          log "stopping $scope, it holds the GPU"
          systemctl --machine="$USER_NAME@.host" --user stop "$scope" || true
        done <<< "$scopes"

        if pgrep -f steamwebhelper >/dev/null; then
          log "stopping the remaining Steam helpers, they hold the GPU"
          pkill -TERM -x steam 2>/dev/null || true
          pkill -TERM -f steamwebhelper 2>/dev/null || true
          sleep 1
          pkill -KILL -f steamwebhelper 2>/dev/null || true
        fi
      }

      # Tailscale rebuilds its netfilter rules and places its accept jump after
      # libvirt's LIBVIRT_FWI reject, so packets coming from the tailnet to a VM
      # network (10.20.N.0/24) are rejected before Tailscale sees them: the VM
      # becomes unreachable from other tailnet devices (Moonlight, Sunshine web
      # UI). Accept them once, in front of libvirt's chains. Idempotent on
      # purpose: tailscaled may rebuild the chain between two VM sessions, and
      # this runs again at every start.
      open_tailnet_forward() {
        nft list chain ip filter FORWARD >/dev/null 2>&1 || return 0
        if nft list chain ip filter FORWARD |
          grep -qF 'iifname "tailscale0" oifname "virbr*"'; then
          return 0
        fi
        log "opening the tailnet -> VM forward"
        nft insert rule ip filter FORWARD iifname "tailscale0" oifname "virbr*" accept || true
      }

      # The guest and the host paths are two separate invocations of this script,
      # so nothing can be remembered between them: restore every unit that the
      # system itself considers enabled.
      restore_units() {
        local unit
        for unit in "''${HOLD_UNITS[@]}"; do
          if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
            log "restarting $unit"
            systemctl start "$unit" || true
          fi
        done
        for unit in "''${HOLD_USER_UNITS[@]}"; do
          log "restarting user unit $unit"
          systemctl --machine="$USER_NAME@.host" --user start "$unit" || true
        done
      }

      # Anything still holding the render node (a game, a browser decoding
      # video, a compute job) would break the hand-over: name it instead of
      # yanking the device from under it.
      check_idle() {
        local dev node pids
        for dev in "''${GPUS[@]}"; do
          node="/dev/dri/by-path/pci-$dev-render"
          [ -e "$node" ] || continue
          pids=$(fuser "$node" 2>/dev/null || true)
          if [ -n "''${pids// /}" ]; then
            log "$node is still open by PID(s):$pids"
            log "close them first, or the VM cannot take the GPU"
            return 1
          fi
        done
      }

      to_guest() {
        local dev drv
        stop_units
        stop_steam
        open_tailnet_forward

        if ! check_idle; then
          restore_units
          return 1
        fi

        # A card that reaches D3cold cannot be woken by vfio ("stuck in D3"),
        # its BARs become unreadable and the option ROM disappears. Keep it
        # powered while the guest owns it.
        for dev in "''${GPUS[@]}"; do
          echo on > "/sys/bus/pci/devices/$dev/power/control" 2>/dev/null || true
          echo 0 > "/sys/bus/pci/devices/$dev/d3cold_allowed" 2>/dev/null || true
        done

        for dev in "''${GPUS[@]}"; do
          drv=$(driver_of "$dev")
          if [ -n "$drv" ] && [ "$drv" != vfio-pci ]; then
            log "unbinding $dev from $drv"
            if ! printf '%s' "$dev" > "/sys/bus/pci/drivers/$drv/unbind"; then
              log "cannot unbind $dev: a process still holds it (compositor, ROCm, ...)"
              restore_units
              return 1
            fi
          fi
        done

        for dev in "''${GPUS[@]}"; do
          printf 'vfio-pci' > "/sys/bus/pci/devices/$dev/driver_override"
          printf '%s' "$dev" > /sys/bus/pci/drivers/vfio-pci/bind
          log "$dev now belongs to the guest"
        done
      }

      to_host() {
        local dev drv pending=0

        for dev in "''${GPUS[@]}"; do
          if [ "$(driver_of "$dev")" = vfio-pci ]; then
            pending=1
          fi
        done

        if [ "$pending" -eq 0 ]; then
          log "GPU already owned by the host, nothing to do"
          return 0
        fi

        for dev in "''${GPUS[@]}"; do
          if [ "$(driver_of "$dev")" = vfio-pci ]; then
            printf '%s' "$dev" > /sys/bus/pci/drivers/vfio-pci/unbind
          fi
        done

        for dev in "''${GPUS[@]}"; do
          # driver_override must be cleared with a real write (a newline): an
          # empty redirection never reaches sysfs and leaves vfio-pci in place.
          if ! echo > "/sys/bus/pci/devices/$dev/driver_override"; then
            log "warning: could not clear the driver override of $dev"
          fi

          # The guest leaves the card in an unknown state: reset it, otherwise
          # amdgpu comes back on a GPU it cannot initialise.
          if ! echo 1 > "/sys/bus/pci/devices/$dev/reset" 2>/dev/null; then
            log "warning: reset of $dev failed, a reboot may be needed"
          fi
        done

        for dev in "''${GPUS[@]}"; do
          if ! printf '%s' "$dev" > /sys/bus/pci/drivers_probe; then
            log "warning: $dev was not re-probed, check dmesg"
          fi
        done

        # Last resort: a full rescan re-runs the normal driver matching.
        if [ "$(driver_of "''${GPUS[0]}")" = vfio-pci ]; then
          log "re-probe kept vfio-pci, forcing a bus rescan"
          printf '1' > /sys/bus/pci/rescan || true
        fi

        # The guest can leave the card mid-initialisation, and amdgpu's probe
        # then fails on the stale device ("ttm finalized" in dmesg) leaving no
        # driver at all. Hot-removing and re-scanning the bus re-enumerates it
        # from scratch, which is the only reset that works without a reboot.
        if [ -z "$(driver_of "''${GPUS[0]}")" ]; then
          log "no driver after re-probe, forcing a PCI hot-remove + rescan"
          printf '1' > "/sys/bus/pci/devices/''${GPUS[0]}/remove" || true
          sleep 2
          printf '1' > /sys/bus/pci/rescan || true
          sleep 2
        fi

        for dev in "''${GPUS[@]}"; do
          log "$dev now belongs to the host ($(driver_of "$dev" || echo 'no driver'))"
          echo auto > "/sys/bus/pci/devices/$dev/power/control" 2>/dev/null || true
          echo 1 > "/sys/bus/pci/devices/$dev/d3cold_allowed" 2>/dev/null || true
        done

        # Give back what we took: the AI stack, the fan daemon and the desktop
        # portal were only stopped because they held the card.
        restore_units
      }

      case "''${1:-status}" in
        guest) to_guest ;;
        host) to_host ;;
        status)
          for dev in "''${GPUS[@]}"; do
            printf '%s: %s\n' "$dev" "$(driver_of "$dev" || echo 'no driver')"
          done
          ;;
        *)
          log "usage: gpu-switch {guest|host|status}"
          exit 64
          ;;
      esac
    '';
  };

  # libvirt only tells us that the domain is about to start ("prepare") and
  # that it is gone ("release"). "stopped" covers a start that failed after the
  # hook already handed the GPU over, which would otherwise leave the host
  # without its card.
  #
  # Careful: libvirtd installs these hooks from a oneshot
  # (libvirtd-config.service) that only runs at boot, so activating a change to
  # a hook does not refresh /var/lib/libvirt/hooks/qemu.d on its own. Run
  # `systemctl start libvirtd-config` afterwards, otherwise libvirt keeps
  # executing the previous script.
  gpuHook = pkgs.writeShellScript "libvirt-gpu-hook" ''
    case "''${2:-}" in
      prepare) exec ${lib.getExe gpuSwitch} guest ;;
      release | stopped) exec ${lib.getExe gpuSwitch} host ;;
    esac
  '';

  # libvirt insists that the ivshmem backing file matches the size declared in
  # the domain XML, and Looking Glass needs to open it as a normal user.
  shmInit = pkgs.writeShellApplication {
    name = "looking-glass-shm";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      target=/dev/shm/looking-glass
      size=$(( ${toString cfg.shmSize} * 1024 * 1024 ))
      owner="${cfg.user}:libvirtd"

      # fs.protected_regular=2 forbids root from O_CREAT-opening a file owned by
      # another user in /dev/shm (sticky, world-writable), so only recreate the
      # buffer when its size or ownership is actually wrong. On a running VM the
      # file is already correct, and this becomes a no-op.
      if [ -f "$target" ] &&
        [ "$(stat -c %s "$target")" -eq "$size" ] &&
        [ "$(stat -c %U:%G "$target")" = "$owner" ]; then
        exit 0
      fi

      rm -f "$target"
      truncate -s "$size" "$target"
      chown "$owner" "$target"
      chmod 0660 "$target"
    '';
  };
in
{
  options.modules.virtualisation = {
    enable = lib.mkEnableOption "libvirt, Looking Glass and the Windows gaming VM plumbing";

    user = lib.mkOption {
      type = lib.types.str;
      description = "User that owns the Looking Glass device and shared memory file.";
    };

    shmSize = lib.mkOption {
      type = lib.types.ints.positive;
      default = 256;
      description = ''
        Size in MiB of the ivshmem buffer shared with Looking Glass, exposed as
        /dev/shm/looking-glass. Must match the ivshmem size of the domain.
        128 MiB covers 1440p, 256 MiB 4K.
      '';
    };

    gpuPassthrough = {
      enable = lib.mkEnableOption "handing the discrete GPU over to the guest";

      mode = lib.mkOption {
        type = lib.types.enum [ "dynamic" "boot" ];
        default = "dynamic";
        description = ''
          dynamic: the GPU stays on the host (amdgpu) and a libvirt hook moves
          it to vfio-pci when the VM starts, then back when it stops.
          boot: the GPU is bound to vfio-pci by the kernel, the host never
          sees it (needed when a process keeps the render node open).
        '';
      };

      devices = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "PCI addresses of the GPU and its audio function, e.g. 0000:03:00.0.";
      };

      vfioIds = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "vendor:device IDs of the passed-through functions, used in boot mode only.";
      };

      holdUnits = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "systemd units that must be stopped before the GPU can be unbound.";
      };

      holdUserUnits = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = ''
          systemd units of the owning user (systemd --user) that must be stopped
          before the GPU can be unbound. Desktop portals are the usual suspects:
          xdg-desktop-portal-gnome enumerates every GPU and keeps the render
          node open for its lifetime.
        '';
      };

      acpiTables = lib.mkOption {
        type = lib.types.attrsOf lib.types.path;
        default = { };
        example = {
          IVRS = ./IVRS.aml;
        };
        description = ''
          ACPI tables injected through the initrd, overriding the firmware ones
          (requires CONFIG_ACPI_TABLE_UPGRADE). The attribute name is the table
          signature and becomes the file name the kernel looks for, so it must
          be exact. Our use case: some AMD boards declare IVMD exclusion ranges
          that the kernel turns into IOMMU_RESV_DIRECT regions covering every
          bus, which makes VFIO refuse any passthrough ("Firmware has requested
          this device have a 1:1 IOMMU mapping"). Clearing the exclusion bit on
          those entries turns them back into plain reserved ranges, matching the
          upstream fix that is still under review.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    programs.virt-manager.enable = true;
    virtualisation.spiceUSBRedirection.enable = true;
    virtualisation.libvirtd = {
      enable = true;
      qemu = {
        package = pkgs.qemu_kvm;
        runAsRoot = true;
        swtpm.enable = true;
      };
    };

    environment.systemPackages = with pkgs; [
      looking-glass-client
      # One command, so nobody ever has to remember which buffer to open:
      # the domain exposes its ivshmem as /dev/shm/looking-glass.
      (writeShellScriptBin "lg" ''
        exec ${lib.getExe looking-glass-client} -f /dev/shm/looking-glass -F "$@"
      '')
    ] ++ lib.optionals gpu.enable [ gpuSwitch ];

    # libvirt ships this directory as root-only, so `qemu-img` or dropping an
    # ISO in it needs sudo for nothing. Group-writable to libvirtd is enough:
    # qemu itself runs as root here.
    systemd.tmpfiles.rules = [
      "d /var/lib/libvirt/images 0770 root libvirtd -"
    ];

    systemd.services.looking-glass-shm = {
      description = "Looking Glass shared memory buffer";
      wantedBy = [ "multi-user.target" ];
      before = [ "libvirtd.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = lib.getExe shmInit;
      };
    };

    boot.kernelModules =
      lib.optionals gpu.enable [ "vfio" "vfio_iommu_type1" "vfio_pci" ];

    # Firmware tables replaced at boot by the patched copies above.
    boot.initrd.prepend =
      lib.optional (gpu.acpiTables != { }) (
        toString (pkgs.runCommand "acpi-table-override-initrd"
          {
            nativeBuildInputs = [ pkgs.cpio ];
          } ''
          mkdir -p root/kernel/firmware/acpi
          ${lib.concatStringsSep "\n" (
            lib.mapAttrsToList (
              signature: table:
              "install -m 0644 ${table} root/kernel/firmware/acpi/${signature}.aml"
            )
            gpu.acpiTables
          )}
          cd root
          find . -print0 | cpio --null -o -H newc --quiet > $out
        '')
      );
    boot.extraModprobeConfig = ''
      options kvm ignore_msrs=1 report_ignored_msrs=0
    '';

    virtualisation.libvirtd.qemu.verbatimConfig = ''
      cgroup_device_acl = [
          "/dev/null", "/dev/full", "/dev/zero",
          "/dev/random", "/dev/urandom",
          "/dev/ptmx", "/dev/kvm"
      ]
    '';

    # Dynamic hand-over: libvirt drives the switch through its hooks.
    virtualisation.libvirtd.hooks.qemu = lib.mkIf (gpu.enable && gpu.mode == "dynamic") {
      gpu-passthrough = gpuHook;
    };

    boot.kernelParams =
      lib.optionals gpu.enable [ "iommu=pt" ]
      ++ lib.optionals (gpu.enable && gpu.mode == "boot") [
        "vfio-pci.ids=${lib.concatStringsSep "," gpu.vfioIds}"
      ];
    boot.initrd.kernelModules =
      lib.optionals (gpu.enable && gpu.mode == "boot") [ "vfio" "vfio_iommu_type1" "vfio_pci" ];
  };
}
