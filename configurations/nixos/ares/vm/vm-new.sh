#!/usr/bin/env bash
# Create a game VM from the frozen game-base template:
#   - a qcow2 overlay of /var/lib/libvirt/images/game-base.qcow2
#   - an isolated NAT network of its own (egress only, no forwarded port)
#   - a domain rendered from game-vm.xml.in, with the saved NVRAM template
#
# Usage: vm-new.sh <name> [--dry-run]
#   <name> is used as game-<name> for the domain and the network.
#
# The VM is only defined: start it with `virsh -c qemu:///system start game-<name>`.
set -euo pipefail

BASE=/var/lib/libvirt/images/game-base.qcow2
NVRAM_TEMPLATE=/var/lib/libvirt/images/game-base_VARS.template.fd
VMS_DIR=/var/lib/libvirt/images
HERE=$(cd -- "$(dirname -- "$0")" && pwd)
TEMPLATE=$HERE/game-vm.xml.in

die() {
  printf 'vm-new: %s\n' "$*" >&2
  exit 1
}

[ $# -ge 1 ] || die "usage: vm-new.sh <name> [--dry-run]"
name=$1
dry_run=0
[ "${2:-}" = "--dry-run" ] && dry_run=1

[[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] ||
  die "name must use lowercase letters, digits and dashes only"

domain="game-$name"
disk="$VMS_DIR/$domain.qcow2"
nvram="/var/lib/libvirt/qemu/nvram/${domain}_VARS.fd"

[ -f "$BASE" ] || die "missing template $BASE"
[ -f "$NVRAM_TEMPLATE" ] || die "missing NVRAM template $NVRAM_TEMPLATE"
[ -f "$TEMPLATE" ] || die "missing $TEMPLATE"

virsh() { command virsh -c qemu:///system "$@"; }
qemu_img() { nix shell nixpkgs#qemu -c qemu-img "$@"; }

virsh dominfo "$domain" >/dev/null 2>&1 && die "domain $domain already exists"
virsh net-info "$domain" >/dev/null 2>&1 && die "network $domain already exists"

# First free 10.20.N.0/24, so every VM gets its own L2 segment and its own
# firewall/NAT rules. Guests never see each other.
used=$(
  for net in $(virsh net-list --all --name); do
    virsh net-dumpxml "$net" 2>/dev/null | grep -oE '10\.20\.[0-9]+\.1' || true
  done | cut -d. -f3 | sort -u
)
octet=
for n in $(seq 10 250); do
  if ! grep -qx "$n" <<<"$used"; then
    octet=$n
    break
  fi
done
[ -n "$octet" ] || die "no free 10.20.N.0/24 subnet left"

uuid=$(cat /proc/sys/kernel/random/uuid)

render_domain() {
  sed -e "s|@NAME@|$domain|g" \
    -e "s|@UUID@|$uuid|g" \
    -e "s|@NETWORK@|$domain|g" \
    -e "s|@DISK@|$disk|g" \
    -e "s|@NVRAM@|$nvram|g" \
    "$TEMPLATE"
}

render_network() {
  cat <<EOF
<network>
  <name>$domain</name>
  <forward mode='nat'/>
  <ip address='10.20.$octet.1' netmask='255.255.255.0'>
    <dhcp>
      <range start='10.20.$octet.101' end='10.20.$octet.199'/>
    </dhcp>
  </ip>
</network>
EOF
}

if [ "$dry_run" -eq 1 ]; then
  printf '== network %s (10.20.%s.0/24) ==\n' "$domain" "$octet"
  render_network
  printf '\n== domain %s (%s) ==\n' "$domain" "$uuid"
  render_domain
  exit 0
fi

printf '== overlay %s\n' "$disk"
qemu_img create -f qcow2 -F qcow2 -b "$BASE" "$disk"

net_xml=$(mktemp)
trap 'rm -f "$net_xml"' EXIT
render_network >"$net_xml"
virsh net-define "$net_xml" >/dev/null

dom_xml=$(mktemp)
trap 'rm -f "$net_xml" "$dom_xml"' EXIT
render_domain >"$dom_xml"
virsh define "$dom_xml" >/dev/null

# Pin the address the guest will get: the Sunshine CSRF origin is built from it,
# and a lease that moves between boots would break the web UI. libvirt assigns
# the MAC when the domain is defined, so the reservation is added to the network
# afterwards, which requires its uuid (net-define refuses a second network with
# the same name but no uuid).
mac=$(virsh dumpxml "$domain" | grep -oE "mac address='[^']+'" | head -1 | cut -d"'" -f2)
net_uuid=$(virsh net-dumpxml "$domain" | grep -oE '<uuid>[^<]+' | cut -d'>' -f2)
if [ -n "$mac" ] && [ -n "$net_uuid" ]; then
  net_pinned=$(mktemp)
  render_network |
    sed -e "s|  <forward|  <uuid>$net_uuid</uuid>\n  <forward|" \
      -e "s|      <range|      <host mac='$mac' ip='10.20.$octet.100'/>\n      <range|" >"$net_pinned"
  virsh net-destroy "$domain" >/dev/null 2>&1 || true
  virsh net-define "$net_pinned" >/dev/null
  virsh net-start "$domain" >/dev/null
  virsh net-autostart "$domain" >/dev/null
  rm -f "$net_pinned"
else
  echo "warning: could not pin the address (mac='$mac' uuid='$net_uuid')" >&2
fi

cat <<EOF

Created $domain
  disk    : $disk ($(du -h "$disk" | cut -f1), backing game-base.qcow2)
  network : $domain, NAT 10.20.$octet.0/24, no forwarded port
  address : 10.20.$octet.100 (DHCP reservation on $mac)

Start it with:
  virsh -c qemu:///system start $domain

Then, once Windows is up, configure the guest (no sleep, Sunshine usable):
  just vm-prepare <name>

The host client connects with:
  lg

Per-VM identity: Sunshine keeps its own CA in the guest, and no pairing is
inherited from the template, so every VM is paired once.
EOF
