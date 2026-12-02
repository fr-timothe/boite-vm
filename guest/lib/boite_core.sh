# ==============================================================
# Name:    guest/lib/boite_core
# Goal:    Install Boite's Linux server core the way its in-app updater
#          expects, and run it as a systemd user service.
# Exports: latest_boite_tag, install_boite_core, render_unit, start_boite
# Depends: lib/log.sh, guest/lib/common.sh
# Source:  mtsu-dev/boite docs/server.md and
#          packages/core/src/platform/linux-server-update.ts (read 2026-12-02):
#          executable named boite-core, not a symlink, boite and ui/index.html
#          beside it, folder and parent writable, unit boite.service whose
#          ExecStart is that path, Restart=on-failure.
# ==============================================================

BOITE_REPO=mtsu-dev/boite
BOITE_DIR="$BOITE_HOME/.local/lib/boite"

# Prints the newest release tag of Boite (every release is a nightly so far).
latest_boite_tag() {
  curl -fsSL "https://api.github.com/repos/${BOITE_REPO}/releases?per_page=1" \
    | python3 -c 'import json, sys; print(json.load(sys.stdin)[0]["tag_name"])'
}

# Downloads release $1 (or the newest), checks its SHA-256 and installs it.
# Skips an existing install: the app updates it from then on.
install_boite_core() {
  local tag="${1:-}" version asset base tmp expected
  if [ -x "$BOITE_DIR/boite-core" ]; then
    ok "Boite core already installed: it updates from Settings, Machines and updates"
    return 0
  fi
  [ -n "$tag" ] || tag=$(latest_boite_tag) || die "Cannot read Boite's releases"
  version="${tag#v}"
  asset="boite-server_${version}_x64.zip"
  base="https://github.com/${BOITE_REPO}/releases/download/${tag}"
  info "Boite core ${version}"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/$asset" "$base/$asset" || die "Cannot download $asset"
  curl -fsSL -o "$tmp/SHA256SUMS.txt" "$base/SHA256SUMS.txt" || die "Cannot download SHA256SUMS.txt"
  expected=$(awk -v f="./$asset" '$2 == f { print $1 }' "$tmp/SHA256SUMS.txt")
  [ -n "$expected" ] || die "$asset is not in SHA256SUMS.txt"
  echo "$expected  $tmp/$asset" | sha256sum -c --quiet - || die "Checksum mismatch for $asset"
  unzip -q "$tmp/$asset" -d "$tmp/core"
  [ -f "$tmp/core/boite-core" ] && [ -f "$tmp/core/boite" ] && [ -f "$tmp/core/ui/index.html" ] \
    || die "$asset does not have the expected layout (boite-core, boite, ui/)"
  # The zip stores no Unix modes.
  chmod 755 "$tmp/core/boite-core" "$tmp/core/boite"
  install -d -o "$BOITE_USER" -g "$BOITE_USER" "$BOITE_HOME/.local" "$BOITE_HOME/.local/lib"
  mv "$tmp/core" "$BOITE_DIR"
  chown -R "$BOITE_USER:$BOITE_USER" "$BOITE_DIR"
  rm -rf "$tmp"
  ok "Boite core ${version} in ${BOITE_DIR} (checksum checked)"
}

# Prints the systemd user unit. $1 host, $2 port, $3 machine name, $4 public URL (may be empty).
render_unit() {
  local host="$1" port="$2" name="$3" public_url="$4"
  cat <<EOF
# Written by boite-vm. Template: mtsu-dev/boite docs/server.md.
[Unit]
Description=Boite core
After=network-online.target

[Service]
ExecStart=%h/.local/lib/boite/boite-core --host ${host} --port ${port}
Environment=PATH=%h/.local/bin:%h/.bun/bin:%h/.cargo/bin:/usr/local/bin:/usr/bin:/bin
Environment=BOITE_MACHINE_NAME=${name}
EOF
  [ -z "$public_url" ] || echo "Environment=BOITE_PUBLIC_URL=${public_url}"
  cat <<'EOF'
Restart=on-failure
RestartSec=5
KillMode=mixed
TimeoutStopSec=60

[Install]
WantedBy=default.target
EOF
}

# Writes the unit, keeps the user manager alive at boot and starts Boite.
start_boite() {
  local host="$1" port="$2" name="$3" public_url="$4" uid tries=0
  local unit_dir="$BOITE_HOME/.config/systemd/user"
  install -d -o "$BOITE_USER" -g "$BOITE_USER" "$BOITE_HOME/.config" "$BOITE_HOME/.config/systemd" "$unit_dir"
  render_unit "$host" "$port" "$name" "$public_url" > "$unit_dir/boite.service"
  chown "$BOITE_USER:$BOITE_USER" "$unit_dir/boite.service"
  loginctl enable-linger "$BOITE_USER"
  uid=$(id -u "$BOITE_USER")
  until systemctl is-active --quiet "user@${uid}.service"; do
    tries=$((tries + 1)); [ "$tries" -lt 30 ] || die "The user manager of ${BOITE_USER} did not start"
    sleep 1
  done
  systemctl --user -M "${BOITE_USER}@" daemon-reload
  systemctl --user -M "${BOITE_USER}@" enable --now boite.service
  ok "boite.service running on ${host}:${port}"
}
