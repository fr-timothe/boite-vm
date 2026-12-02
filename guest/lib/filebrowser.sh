# ==============================================================
# Name:    guest/lib/filebrowser
# Goal:    FileBrowser Quantum, a web file manager on ~boite/files, so
#          files can be dropped in the VM from a browser and read by
#          Boite's agents. Runs as the boite user, like Boite.
# Exports: FB_DEFAULT_TAG, install_filebrowser, render_fb_config,
#          render_fb_unit, start_filebrowser
# Depends: lib/log.sh, guest/lib/common.sh
# Source:  gtsteffaniak/filebrowser v2.1.0-stable (read 2026-12-02):
#          frontend/public/config.generated.yaml (config keys),
#          backend/cmd/kong.go (-c, user set --password from stdin),
#          backend/internal/state/bootstrap_admin_password.go (an empty
#          adminPassword is never reset at startup). Tried with the
#          Windows build: user set from stdin works before the first
#          start, and the first login then asks for a new password.
# ==============================================================

FB_REPO=gtsteffaniak/filebrowser
FB_DEFAULT_TAG=v2.1.0-stable
FB_ASSET=linux-amd64-filebrowser
FB_BIN=/usr/local/bin/filebrowser
FB_CONFIG="$BOITE_HOME/.config/filebrowser/config.yaml"
FB_DATA="$BOITE_HOME/.local/share/filebrowser"
FB_FILES="$BOITE_HOME/files"
FB_PASSWORD_FILE=/var/lib/boite-vm/filebrowser-admin-password

# Prints the SHA-256 GitHub records for the Linux asset of release $1.
fb_asset_sha256() {
  curl -fsSL "https://api.github.com/repos/${FB_REPO}/releases/tags/$1" \
    | python3 -c '
import json, sys
assets = json.load(sys.stdin)["assets"]
digest = next(a.get("digest") or "" for a in assets if a["name"] == sys.argv[1])
print(digest.removeprefix("sha256:"))' "$FB_ASSET"
}

# Installs release $1 in /usr/local/bin after checking its SHA-256.
# Skips it when that release is already there.
install_filebrowser() {
  local tag="$1" marker=/var/lib/boite-vm/filebrowser.tag expected tmp
  if [ -x "$FB_BIN" ] && [ "$(cat "$marker" 2>/dev/null)" = "$tag" ]; then
    ok "FileBrowser Quantum ${tag} already installed"
    return 0
  fi
  info "FileBrowser Quantum ${tag}"
  expected=$(fb_asset_sha256 "$tag") || die "Cannot read FileBrowser release ${tag}"
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || die "No SHA-256 published for ${FB_ASSET} in ${tag}"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/filebrowser" \
    "https://github.com/${FB_REPO}/releases/download/${tag}/${FB_ASSET}" \
    || die "Cannot download ${FB_ASSET}"
  echo "$expected  $tmp/filebrowser" | sha256sum -c --quiet - || die "Checksum mismatch for ${FB_ASSET}"
  install -m 0755 -o root -g root "$tmp/filebrowser" "$FB_BIN"
  rm -rf "$tmp"
  printf '%s\n' "$tag" > "$marker"
  ok "FileBrowser Quantum ${tag} in ${FB_BIN} (checksum checked)"
}

# Prints config.yaml. $1 listen address, $2 port, $3 machine name,
# $4 external URL (may be empty), $5 trusted proxy IP (may be empty).
render_fb_config() {
  local host="$1" port="$2" name="$3" url="$4" proxy="$5"
  cat <<EOF
# Written by boite-vm. Keys: gtsteffaniak/filebrowser
# frontend/public/config.generated.yaml (${FB_DEFAULT_TAG}).
server:
  sources:
    - path: "${FB_FILES}"
      name: "files"
      config:
        defaultEnabled: true
        defaultPermissions:
          view: true
          download: true
          modify: true
          delete: true
          create: true
          configured: true
  cacheDir: "${FB_DATA}/cache"
  database:
    path: "${FB_DATA}/database.sqlite"
http:
  listen: "${host}"
  port: ${port}
EOF
  [ -z "$url" ] || printf '  externalUrl: "%s"\n' "$url"
  if [ -n "$proxy" ]; then
    printf '  trustProxyHeaders: true\n  trustedProxies:\n    - "%s"\n' "$proxy"
  fi
  cat <<EOF
auth:
  methods:
    password:
      enabled: true
      adminUsername: "admin"
      minLength: 12
frontend:
  name: "Files ${name}"
EOF
}

# Prints the systemd user unit.
render_fb_unit() {
  cat <<'EOF'
# Written by boite-vm.
[Unit]
Description=FileBrowser Quantum
After=network-online.target

[Service]
ExecStart=/usr/local/bin/filebrowser -c %h/.config/filebrowser/config.yaml
WorkingDirectory=%h/.local/share/filebrowser
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
EOF
}

# Sets a random admin password the first time, without logging it, and
# keeps it in a root-only file for the admin to hand over.
fb_set_admin_password() {
  local password
  [ -f "$FB_DATA/database.sqlite" ] && return 0
  password=$(openssl rand -base64 18)
  printf '%s\n' "$password" \
    | runuser -u "$BOITE_USER" -- sh -c 'cd "$1" && "$2" -c "$3" user set admin --admin --password' \
      _ "$FB_DATA" "$FB_BIN" "$FB_CONFIG" >/dev/null 2>&1 \
    || die "Cannot set the FileBrowser admin password"
  install -m 0600 -o root -g root /dev/null "$FB_PASSWORD_FILE"
  printf '%s\n' "$password" > "$FB_PASSWORD_FILE"
  ok "FileBrowser admin password in ${FB_PASSWORD_FILE} (root only)"
}

# Writes the config and unit, sets the admin password and starts the
# service. Call after start_boite: it needs the boite user manager running.
# $1 listen address, $2 port, $3 machine name, $4 external URL, $5 proxy IP.
start_filebrowser() {
  local unit_dir="$BOITE_HOME/.config/systemd/user" d
  for d in "$BOITE_HOME/.config/filebrowser" "$BOITE_HOME/.local/share" "$FB_DATA" "$FB_FILES"; do
    install -d -o "$BOITE_USER" -g "$BOITE_USER" "$d"
  done
  render_fb_config "$@" > "$FB_CONFIG"
  render_fb_unit > "$unit_dir/filebrowser.service"
  chown "$BOITE_USER:$BOITE_USER" "$FB_CONFIG" "$unit_dir/filebrowser.service"
  fb_set_admin_password
  systemctl --user -M "${BOITE_USER}@" daemon-reload
  systemctl --user -M "${BOITE_USER}@" enable filebrowser.service
  # restart, not start: a run with new options rewrites the config.
  systemctl --user -M "${BOITE_USER}@" restart filebrowser.service
  ok "filebrowser.service running on ${1}:${2}, files in ${FB_FILES}"
}
