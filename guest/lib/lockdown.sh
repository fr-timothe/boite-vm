# ==============================================================
# Name:    guest/lib/lockdown
# Goal:    Friend mode: Boite admin policy and a firewall that keeps the
#          VM away from the LAN. Owner mode: the file manager port for
#          the reverse proxy only.
# Exports: write_policy, firewall_friend, lan_of, render_files_nft,
#          firewall_owner_files
# Depends: lib/log.sh, guest/lib/common.sh
# ==============================================================

POLICY_SRC="$(dirname "${BASH_SOURCE[0]}")/../files/policy-friend.json"

# Installs /etc/boite/policy.json, root-owned: the boite user cannot change it.
# A bad file makes Boite fail closed (no agent allowed), so it is checked first.
write_policy() {
  python3 -m json.tool "$POLICY_SRC" >/dev/null || die "policy-friend.json is not valid JSON"
  install -d -m 0755 /etc/boite
  install -m 0644 -o root -g root "$POLICY_SRC" /etc/boite/policy.json
  ok "Admin policy in /etc/boite/policy.json"
}

# Prints the network (CIDR) of the interface that holds the default route.
lan_of() {
  local dev cidr
  dev=$(ip -4 route show default | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }')
  cidr=$(ip -o -4 addr show dev "$dev" scope global | awk '{ print $4; exit }')
  python3 -c 'import ipaddress, sys; print(ipaddress.ip_interface(sys.argv[1]).network)' "$cidr"
}

# In: SSH from the LAN, Boite from the proxy only. Out: internet only, no
# private ranges (box, PCs, other guests). Replies to allowed inbound
# connections still pass: ufw accepts established traffic first.
# $1 proxy IP, $2 Boite port, $3 file manager port (empty: none).
firewall_friend() {
  local proxy_ip="$1" port="$2" files_port="${3:-}" lan net
  lan=$(lan_of)
  ufw --force reset >/dev/null
  ufw default deny incoming >/dev/null
  ufw default allow outgoing >/dev/null
  ufw allow from "$lan" to any port 22 proto tcp comment 'admin SSH' >/dev/null
  ufw allow from "$proxy_ip" to any port "$port" proto tcp comment 'Boite via reverse proxy' >/dev/null
  if [ -n "$files_port" ]; then
    ufw allow from "$proxy_ip" to any port "$files_port" proto tcp comment 'files via reverse proxy' >/dev/null
  fi
  for net in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 100.64.0.0/10 169.254.0.0/16; do
    ufw deny out to "$net" comment 'no private ranges' >/dev/null
  done
  ufw --force enable >/dev/null
  ok "Firewall: in SSH from ${lan}, Boite${files_port:+ and files} from ${proxy_ip}; out to the internet only"
}

# Owner mode: no ufw (it would get in the way of Docker and Tailscale), only
# a table of its own that keeps port $2 for proxy $1 and loopback. It never
# flushes the ruleset, so Docker's rules stay.
render_files_nft() {
  local proxy_ip="$1" port="$2"
  cat <<EOF
# Written by boite-vm: file manager port reachable from the reverse proxy only.
table inet boite_files {}
delete table inet boite_files
table inet boite_files {
  chain input {
    type filter hook input priority 0; policy accept;
    iifname "lo" accept
    tcp dport ${port} ip saddr ${proxy_ip} accept
    tcp dport ${port} drop
  }
}
EOF
}

# Installs the table above and a unit that loads it at every boot.
firewall_owner_files() {
  local proxy_ip="$1" port="$2"
  command -v nft >/dev/null || apt_install nftables
  install -d -m 0755 /etc/boite-vm
  render_files_nft "$proxy_ip" "$port" > /etc/boite-vm/files.nft
  nft -c -f /etc/boite-vm/files.nft || die "/etc/boite-vm/files.nft does not parse"
  cat > /etc/systemd/system/boite-files-firewall.service <<'EOF'
# Written by boite-vm.
[Unit]
Description=File manager port for the reverse proxy only (boite-vm)
Before=network-pre.target
Wants=network-pre.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/boite-vm/files.nft
ExecStop=/usr/sbin/nft delete table inet boite_files

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable boite-files-firewall.service >/dev/null 2>&1
  systemctl restart boite-files-firewall.service
  ok "Firewall: files port ${port} from ${proxy_ip} only (nftables table boite_files)"
}
