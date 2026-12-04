#!/usr/bin/env bash
# ==============================================================
# Name:    boite-vm
# Goal:    Create an Ubuntu VM on a Proxmox node that installs Boite
#          at first boot (cloud-init runs guest/boite-setup.sh).
# Depends: lib/log.sh, host/lib/{args,image,cloud_init,vm}.sh
# ==============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/lib/log.sh"
. "$ROOT/host/lib/args.sh"
. "$ROOT/host/lib/image.sh"
. "$ROOT/host/lib/cloud_init.sh"
. "$ROOT/host/lib/vm.sh"

# Stops unless this is a Proxmox node run as root.
check_host() {
  [ "$(id -u)" = 0 ] || die "Run as root on the Proxmox node"
  if ! command -v qm >/dev/null || ! command -v pvesm >/dev/null; then
    die "qm and pvesm not found: this is not a Proxmox node"
  fi
  pvesm status | awk 'NR > 1 { print $1 }' | grep -qx "$STORAGE" || die "Storage ${STORAGE} not found (see --storage)"
  ip link show "$BRIDGE" >/dev/null 2>&1 || die "Bridge ${BRIDGE} not found (see --bridge)"
}

# Prints the plan and asks before creating anything.
show_plan() {
  local vmid="$1"
  cat <<EOF

  VM ${vmid} "${VM_NAME}" (Ubuntu ${UBUNTU}, ${MODE} mode)
  ${CORES} cores, ${MEMORY} MiB, ${DISK} on ${STORAGE}, ${BRIDGE}, ip ${IP}${GW:+ gw ${GW}}
  Admin user ${ADMIN_USER} (sudo, SSH key only); Boite runs as user boite (no sudo)
  Guest script: github.com/${REPO} at ${REF}
EOF
  [ "$MODE" = friend ] && echo "  Boite on ${IP%/*}:${PORT}, reachable from ${PROXY_IP} only, public URL ${PUBLIC_URL}"
  [ "$WITH_REDROID" = 1 ] && echo "  Redroid prepared (Docker, binder, adb)"
  if [ "$WITH_FILES" = 1 ]; then
    echo "  File manager (FileBrowser Quantum) on port ${FILES_PORT}${PROXY_IP:+, from ${PROXY_IP} only}${FILES_URL:+, ${FILES_URL}}"
  fi
  echo
  confirm "Create it?" || die "Stopped, nothing created"
}

main() {
  set_defaults
  parse_args "$@"
  validate_args
  check_host
  local vmid image snippet
  vmid=$(pick_vmid)
  show_plan "$vmid"
  image=$(fetch_image "$UBUNTU")
  ensure_snippets "$SNIPPETS"
  snippet=$(write_snippet "$vmid")
  create_vm "$vmid" "$image" "$snippet"
  if [ "$START" = 1 ]; then
    qm start "$vmid"
    ok "VM ${vmid} started"
    if [ "$WAIT" = 1 ]; then wait_for_setup "$vmid" || exit 1; fi
  fi
  cat <<EOF

Next: ssh ${ADMIN_USER}@<vm address>, then read /var/log/boite-setup.log.
Its last lines say how to link Boite (group join or pairing link).
EOF
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
