#!/usr/bin/env bash
# Post-boot configuration of a game VM, while it runs:
#   - no standby/hibernate: a stream is not user activity, so Windows would
#     hibernate after 15 minutes and the domain would power off
#   - a Sunshine config usable from the VM's own address: software encoder (the
#     AMF one hangs in the guest) and the CSRF origin for the web UI
#
# Usage: vm-prepare.sh <name>   (for the domain game-<name>)
set -euo pipefail

name=${1:?usage: vm-prepare.sh <name>}
domain="game-$name"

virsh() { command virsh -c qemu:///system "$@"; }

agent() {
  virsh qemu-agent-command "$domain" "$1" 2>/dev/null
}

printf 'waiting for the guest agent of %s\n' "$domain"
for _ in $(seq 1 60); do
  agent '{"execute":"guest-ping"}' | grep -q return && break
  sleep 5
done
agent '{"execute":"guest-ping"}' | grep -q return || {
  echo "guest agent not reachable, boot the VM first" >&2
  exit 1
}

ip=$(agent '{"execute":"guest-network-get-interfaces"}' |
  grep -oE '"ip-address":"10\.[0-9.]+"' | cut -d'"' -f4 | head -1)
[ -n "$ip" ] || {
  echo "no 10.x address in the guest" >&2
  exit 1
}

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

cat >"$tmp" <<EOF
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /hibernate off
\$conf = 'C:\\Program Files\\Sunshine\\config\\sunshine.conf'
\$lines = @(
  'encoder = software',
  'sw_preset = superfast',
  'csrf_allowed_origins = https://$ip:47990'
)
Set-Content -Path \$conf -Value \$lines -Encoding ASCII
Restart-Service SunshineService -Force
EOF

size=$(stat -c%s "$tmp")
b64=$(base64 -w0 "$tmp")

handle=$(agent '{"execute":"guest-file-open","arguments":{"path":"C:\\\\vm-prepare.ps1","mode":"w"}}' |
  grep -oE '[0-9]+' | head -1)
[ -n "$handle" ] || {
  echo "could not open C:\\vm-prepare.ps1 in the guest" >&2
  exit 1
}

agent "{\"execute\":\"guest-file-write\",\"arguments\":{\"handle\":$handle,\"buf-b64\":\"$b64\",\"count\":$size}}" >/dev/null
agent "{\"execute\":\"guest-file-close\",\"arguments\":{\"handle\":$handle}}" >/dev/null
agent '{"execute":"guest-exec","arguments":{"path":"C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe","arg":["-NoProfile","-ExecutionPolicy","Bypass","-File","C:\\vm-prepare.ps1"],"capture-output":true}}' >/dev/null

sleep 20

cat <<EOF
prepared $domain
  address : $ip (web UI: https://$ip:47990)
  power   : standby and hibernate disabled
  sunshine: software encoder, CSRF origin registered
EOF
