# ==============================================================
# Name:    host/lib/cloud_init
# Goal:    Write the cloud-init user-data that installs Boite at first boot.
# Exports: guest_args, render_user_data, yaml_quote, ensure_snippets, write_snippet
# Depends: lib/log.sh, host/lib/args.sh (option variables)
# ==============================================================

# Prints $1 as a single-quoted YAML scalar.
yaml_quote() { printf "'%s'" "${1//\'/\'\'}"; }

# Prints the boite-setup.sh arguments that match the host options.
guest_args() {
  local args="--mode $MODE --name $VM_NAME --port $PORT"
  if [ "$MODE" = friend ]; then
    args="$args --public-url $PUBLIC_URL --proxy-ip $PROXY_IP"
  elif [ -n "$PROXY_IP" ]; then
    args="$args --proxy-ip $PROXY_IP"
  fi
  [ "$WITH_REDROID" = 1 ] && args="$args --with-redroid"
  if [ "$WITH_FILES" = 1 ]; then
    args="$args --files-port $FILES_PORT"
    [ -z "$FILES_URL" ] || args="$args --files-url $FILES_URL"
  else
    args="$args --no-files"
  fi
  printf '%s\n' "$args"
}

# Prints the user-data document. $1: file holding the admin's public keys.
render_user_data() {
  local key_file="$1" key tarball
  tarball="https://codeload.github.com/${REPO}/tar.gz/${REF}"
  cat <<EOF
#cloud-config
hostname: ${VM_NAME}
manage_etc_hosts: true
ssh_pwauth: false
disable_root: true
users:
  - name: ${ADMIN_USER}
    groups: [sudo]
    shell: /bin/bash
    sudo: 'ALL=(ALL) NOPASSWD:ALL'
    lock_passwd: true
    ssh_authorized_keys:
EOF
  while IFS= read -r key || [ -n "$key" ]; do
    [[ "$key" =~ ^(ssh-|ecdsa-|sk-) ]] || continue
    printf '      - %s\n' "$(yaml_quote "$key")"
  done < "$key_file"
  cat <<EOF
package_update: true
packages: [qemu-guest-agent, curl, ca-certificates]
runcmd:
  - [systemctl, enable, --now, qemu-guest-agent]
  - [bash, -c, $(yaml_quote "set -o pipefail; mkdir -p /opt/boite-vm && curl -fsSL ${tarball} | tar -xz -C /opt/boite-vm --strip-components=1")]
  - [bash, -c, $(yaml_quote "bash /opt/boite-vm/guest/boite-setup.sh $(guest_args) > /var/log/boite-setup.log 2>&1")]
EOF
}

# Makes sure storage $1 accepts snippets; asks before changing it.
ensure_snippets() {
  local storage="$1" content
  if pvesm status --content snippets 2>/dev/null | awk 'NR > 1 { print $1 }' | grep -qx "$storage"; then
    return 0
  fi
  content=$(pvesh get "/storage/${storage}" --output-format json | sed -n 's/.*"content":"\([^"]*\)".*/\1/p')
  [ -n "$content" ] || die "Storage ${storage} not found (see --snippets)"
  warn "Storage ${storage} does not hold snippets (content: ${content})."
  confirm "Add 'snippets' to ${storage}? (pvesm set ${storage} --content ${content},snippets)" \
    || die "Cloud-init needs a snippets storage: enable it or pass --snippets <id>"
  pvesm set "$storage" --content "${content},snippets"
  ok "Snippets enabled on ${storage}"
}

# Writes the user-data snippet for VM $1 and prints its volume id.
write_snippet() {
  local vmid="$1" volid path
  volid="${SNIPPETS}:snippets/boite-vm-${vmid}.yaml"
  path=$(pvesm path "$volid") || die "Cannot resolve ${volid}"
  mkdir -p "$(dirname "$path")"
  render_user_data "$SSH_KEY_FILE" > "$path"
  chmod 600 "$path"
  printf '%s\n' "$volid"
}
