# Windows game VMs on ares

Three kinds of domains live here:

| What | Where | Purpose |
|---|---|---|
| `windows11.xml` | this directory | the personal Windows 11 VM (Steam, accounts) |
| `game-base` | `/var/lib/libvirt/images/game-base.qcow2` | frozen template, never booted directly |
| `game-<name>` | one qcow2 overlay per game | disposable copies of the template |

## The template

`game-base.qcow2` (500 GiB virtual, ~32 GiB real) is a Windows 11 install with:

- virtio guest tools (network, balloon, QEMU guest agent), Spice agent
- AMD Adrenalin driver (RX 9070 XT), resolution through **CRU**: 1920x1080@60
- Looking Glass host (ivshmem), Sunshine, LibreWolf (fresh profile)
- one **local** account, no Microsoft account, no Steam

It is frozen read-only (`chmod 444`) and its NVRAM is kept as
`game-base_VARS.template.fd`; the `game-base` domain is undefined. Booting the
base directly would modify the template, so don't.

No sysprep: every clone shares the same machine name and SID. Fine for a
throwaway local VM; it would not be acceptable for a machine joined to a domain
or managed by an organisation.

## Creating a VM

```sh
just vm-new eldenring          # overlay + NAT network + domain (not started)
virsh -c qemu:///system start game-eldenring
just vm-prepare eldenring      # once Windows is up: no sleep, Sunshine usable
lg                             # Looking Glass client on the host
```

`vm-new` refuses a name that already exists, picks the first free
`10.20.N.0/24` for the VM's own network and pins the guest to
`10.20.N.100` with a DHCP reservation (the Sunshine CSRF origin is built from
that address). Every VM gets its own L2 segment: guests cannot see each
other, and `forward mode='nat'` only allows egress — no port is ever forwarded
into a guest.

`vm-prepare` disables standby and hibernation inside the guest (a stream is
not user activity, so Windows would hibernate after 15 minutes and the domain
would power off), and writes a Sunshine config with the software encoder and
the CSRF origin for the VM's own address.

Each clone's overlay only stores what it writes (the template is the backing
file), so a game VM costs the size of its game, not 32 GiB again.

## Things that bite

- **Windows sleeps after 15 minutes of "inactivity"** — and a running stream
  does not count as activity. The guest then hibernates (S4) and the domain
  powers off, which looks like a random shutdown. `vm-prepare` disables
  standby and hibernation; on an older clone, apply it or run
  `powercfg /change standby-timeout-ac 0` + `powercfg /hibernate off`.
- **Sunshine's AMF encoder hangs in the guest** (the process stops on
  `AMF via D3D11` and stops listening). `vm-prepare` forces the software
  encoder (`encoder = software`, `sw_preset = superfast`); the 9950X3D handles
  it. Revisit AMF after a driver update.
- **Sunshine web UI needs a CSRF origin** when reached from the VM's address
  rather than localhost; `vm-prepare` writes
  `csrf_allowed_origins = https://10.20.N.100:47990`.
- **libvirtd can fail with `status=243/CREDENTIALS`** ("Failed to unseal
  secret using TPM2"), usually after an update changed the PCRs the secrets
  key is sealed to. Every domain disappears from virt-manager until it is
  fixed: `rm /var/lib/libvirt/secrets/secrets-encryption-key`, then
  `systemctl reset-failed libvirtd-config libvirtd libvirtd.socket` and
  `systemctl start libvirtd.socket libvirtd`. libvirt regenerates the key.
- **A VM must be started through libvirt** for the hook to run. If QEMU is
  launched some other way (or libvirtd was down when it started), the GPU is
  not rebound and Windows comes up with Code 43: stop the domain and start it
  again, never reboot the guest.
- **Reaching a VM from another tailnet device needs an explicit forward.**
  Tailscale rebuilds its netfilter rules and its accept jump ends up *after*
  libvirt's `LIBVIRT_FWI` reject, so Moonlight and the Sunshine web UI silently
  stop working from the tailnet. `gpu-switch` (same hook as the GPU hand-over)
  inserts `iifname "tailscale0" oifname "virbr*" accept` at the top of
  `FORWARD` at every VM start, in front of libvirt's chains.
- **The GPU is exclusive.** One VM with the 9070 XT at a time. The libvirt hook
  (`modules/nixos/vm.nix`) stops llama-swap, whisper, lactd, the GNOME portal
  and Steam before handing the card over, then gives it back.
- **After an AMD driver install or a GPU crash, stop and start the domain.**
  A guest reboot does not reset the physical card; only the stop/start cycle
  rebinds `vfio-pci` and re-probes `amdgpu`, which is what makes Code 43 go
  away.
- **libvirtd installs hooks from a oneshot** (`libvirtd-config.service`) that
  only runs at boot: after activating a hook change, run
  `systemctl start libvirtd-config` or the old script keeps being used.
- **No Secure Boot.** The Looking Glass ivshmem driver is not WHQL-signed, so
  anti-cheats that require Secure Boot (Valorant/Vanguard, FACEIT) will refuse
  to run.
- **Sunshine identity is per clone.** The template ships no
  `sunshine_state.json` and no `credentials/`, so each VM generates its own CA
  and unique id on first boot. Pair every VM once from Moonlight; never pair
  on the template itself.
- The clone's Sunshine is only reachable from the host, at its DHCP address on
  `10.20.N.0/24` (`virsh net-dhcp-leases game-<name>`). Forwarding it to the
  LAN or the internet is a deliberate act, not a default.
