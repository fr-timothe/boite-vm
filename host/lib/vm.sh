# ==============================================================
# Name:    host/lib/vm
# Goal:    Create, start and watch the VM with qm.
# Exports: pick_vmid, create_vm, wait_for_setup
# Depends: lib/log.sh, host/lib/args.sh (option variables)
# ==============================================================

# Prints the VM ID to use: --id when given and free, else the next free one.
pick_vmid() {
  if [ -n "$VM_ID" ]; then
    if qm status "$VM_ID" >/dev/null 2>&1 || pct status "$VM_ID" >/dev/null 2>&1; then
      die "ID ${VM_ID} is already used"
    fi
    printf '%s\n' "$VM_ID"
  else
    pvesh get /cluster/nextid
  fi
}

# Prints the ipconfig0 value for qm.
ipconfig_value() {
  if [ "$IP" = dhcp ]; then printf 'ip=dhcp\n'; else printf 'ip=%s,gw=%s\n' "$IP" "$GW"; fi
}

# Creates VM $1 from image $2 with user-data volume $3.
create_vm() {
  local vmid="$1" image="$2" snippet="$3" tags="boite-vm;${MODE}"
  info "Creating VM ${vmid} (${VM_NAME})"
  qm create "$vmid" --name "$VM_NAME" --tags "$tags" --ostype l26 \
    --machine q35 --bios ovmf --cpu host --cores "$CORES" --memory "$MEMORY" \
    --net0 "virtio,bridge=${BRIDGE}" --scsihw virtio-scsi-single \
    --efidisk0 "${STORAGE}:1,efitype=4m,pre-enrolled-keys=0" \
    --scsi0 "${STORAGE}:0,import-from=${image},discard=on,iothread=1" \
    --ide2 "${STORAGE}:cloudinit" --boot order=scsi0 \
    --serial0 socket --vga serial0 --agent enabled=1 --onboot 1 >/dev/null
  qm resize "$vmid" scsi0 "$DISK" >/dev/null
  qm set "$vmid" --cicustom "user=${snippet}" --ipconfig0 "$(ipconfig_value)" \
    --nameserver "$DNS" >/dev/null
  ok "VM ${vmid} created (disk ${DISK}, ${CORES} cores, ${MEMORY} MiB)"
}

# Returns 0 when file $2 exists in VM $1 (through the guest agent).
# qm guest exec prints the command's result as JSON: read its exit code.
guest_has_file() {
  qm guest exec "$1" -- test -f "$2" 2>/dev/null | grep -Eq '"exitcode"[[:space:]]*:[[:space:]]*0([^0-9]|$)'
}

# Waits for the guest install of VM $1 to end; returns 1 on failure or timeout.
wait_for_setup() {
  local vmid="$1" waited=0 limit=3600
  info "Waiting for the install in the VM (up to $((limit / 60)) min; Ctrl+C stops waiting, not the install)"
  until qm agent "$vmid" ping >/dev/null 2>&1; do
    sleep 10; waited=$((waited + 10))
    [ "$waited" -lt "$limit" ] || { warn "No guest agent after ${limit}s"; return 1; }
  done
  ok "Guest agent answers"
  while [ "$waited" -lt "$limit" ]; do
    if guest_has_file "$vmid" /var/lib/boite-vm/setup.done; then
      ok "Install finished"
      return 0
    fi
    if guest_has_file "$vmid" /var/lib/boite-vm/setup.failed; then
      warn "Install failed: read /var/log/boite-setup.log in the VM"
      return 1
    fi
    sleep 20; waited=$((waited + 20))
  done
  warn "Still installing after ${limit}s: read /var/log/boite-setup.log in the VM"
  return 1
}
