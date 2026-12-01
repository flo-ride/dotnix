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
lg                             # Looking Glass client on the host
```

`vm-new` refuses a name that already exists and picks the first free
`10.20.N.0/24` for the VM's own network. Every VM gets its own L2 segment:
guests cannot see each other, and `forward mode='nat'` only allows egress — no
port is ever forwarded into a guest.

Each clone's overlay only stores what it writes (the template is the backing
file), so a game VM costs the size of its game, not 32 GiB again.

## Things that bite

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
