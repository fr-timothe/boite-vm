#!/usr/bin/env bash
# ==============================================================
# Name:    tests/run
# Goal:    Offline checks of the scripts' pure parts: syntax, option
#          parsing, the cloud-init user-data, the systemd unit and the
#          policy file. Runs on Linux and Git Bash; needs no Proxmox.
# ==============================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0; FAIL=0
# First Python that runs (skips the Windows Store stub).
PY=""
for c in python3 python py; do
  if command -v "$c" >/dev/null && "$c" -c 'pass' >/dev/null 2>&1; then PY="$c"; break; fi
done
[ -n "$PY" ] || { echo "Python 3 needed"; exit 1; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

# Records one check. $1: name, $2: 0 for pass.
check() {
  if [ "$2" = 0 ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL: $1"; fi
}

# Passes when command "$@" fails (used for options that must be refused).
refuses() { ! ( "$@" ) >/dev/null 2>&1; }

# --- syntax and line endings -----------------------------------------
while IFS= read -r f; do
  bash -n "$f"; check "bash -n $f" $?
  ! grep -q $'\r' "$f"; check "no CRLF in $f" $?
done < <(find "$ROOT" -name '*.sh' -not -path '*/.git/*')

# --- host options ------------------------------------------------------
echo 'ssh-ed25519 AAAAC3Nza test@pc' > "$TMP/key.pub"
host_env() {
  # shellcheck source=/dev/null
  . "$ROOT/lib/log.sh"; . "$ROOT/host/lib/args.sh"; . "$ROOT/host/lib/cloud_init.sh"
  set_defaults; parse_args "$@"; validate_args
}
( host_env --ssh-key "$TMP/key.pub" ); check "owner defaults validate" $?
( host_env --ssh-key "$TMP/key.pub"; [ "$VM_NAME" = boite ] && [ "$IP" = dhcp ] && [ "$DNS" = "1.1.1.1 1.0.0.1" ] )
check "defaults: name boite, dhcp, Cloudflare DNS" $?
refuses host_env; check "refuses no --ssh-key" $?
refuses host_env --ssh-key "$TMP/key.pub" --ip 192.168.1.230/24; check "refuses fixed ip without gw" $?
refuses host_env --ssh-key "$TMP/key.pub" --mode friend --ip 192.168.1.230/24 --gw 192.168.1.254
check "refuses friend without public url and proxy" $?
refuses host_env --ssh-key "$TMP/key.pub" --mode friend --public-url https://a.example --proxy-ip 10.0.0.1
check "refuses friend on dhcp" $?
refuses host_env --ssh-key "$TMP/key.pub" --admin-user boite; check "refuses admin user boite" $?
refuses host_env --ssh-key "$TMP/key.pub" --name Bad_Name; check "refuses bad name" $?
refuses host_env --ssh-key "$TMP/key.pub" --disk 64; check "refuses disk without G" $?
refuses host_env --ssh-key "$TMP/key.pub" --bogus; check "refuses unknown flag" $?
FRIEND=(--ssh-key "$TMP/key.pub" --mode friend --name boite-alex --ip 192.168.1.230/24 --gw 192.168.1.254
  --public-url https://boite-alex.example.org --proxy-ip 192.168.1.210 --ref v1.0.0)
( host_env "${FRIEND[@]}" ); check "friend options validate" $?
refuses host_env --ssh-key "$TMP/key.pub" --files-port 7337; check "refuses files port equal to Boite port" $?
refuses host_env --ssh-key "$TMP/key.pub" --files-url http://files.example; check "refuses plain-http files url" $?
( host_env --ssh-key "$TMP/key.pub" --no-files --files-port 7337 ); check "--no-files skips the port clash" $?
( host_env --ssh-key "$TMP/key.pub"; [ "$(guest_args)" = "--mode owner --name boite --port 7337 --files-port 8080" ] )
check "guest args install files by default" $?
( host_env --ssh-key "$TMP/key.pub" --no-files; guest_args | grep -q -- '--no-files$' ); check "guest args pass --no-files" $?
( host_env "${FRIEND[@]}" --files-url https://files-alex.example.org; guest_args | grep -q -- '--files-port 8080 --files-url https://files-alex.example.org$' )
check "guest args pass --files-url" $?
OWNER_PROXY=(--ssh-key "$TMP/key.pub" --ip 192.168.1.222/24 --gw 192.168.1.254 --proxy-ip 192.168.1.210)
( host_env "${OWNER_PROXY[@]}"; [ "$(guest_args)" = "--mode owner --name boite --port 7337 --proxy-ip 192.168.1.210 --files-port 8080" ] )
check "owner --proxy-ip reaches the guest" $?
refuses host_env --ssh-key "$TMP/key.pub" --proxy-ip 192.168.1.210; check "refuses owner --proxy-ip on dhcp" $?
refuses host_env "${OWNER_PROXY[@]}" --no-files; check "refuses owner --proxy-ip with --no-files" $?

# --- cloud-init user-data ---------------------------------------------
( host_env "${FRIEND[@]}" --with-redroid; render_user_data "$TMP/key.pub" ) > "$TMP/user-data.yaml"
head -1 "$TMP/user-data.yaml" | grep -qx '#cloud-config'; check "user-data header" $?
grep -q "codeload.github.com/fr-timothe/boite-vm/tar.gz/v1.0.0" "$TMP/user-data.yaml"; check "user-data fetches the ref" $?
grep -q -- "--mode friend --name boite-alex --port 7337 --public-url https://boite-alex.example.org --proxy-ip 192.168.1.210 --with-redroid" "$TMP/user-data.yaml"
check "user-data passes guest options" $?
grep -q "      - 'ssh-ed25519 AAAAC3Nza test@pc'" "$TMP/user-data.yaml"; check "user-data holds the key" $?
( . "$ROOT/host/lib/cloud_init.sh"; [ "$(yaml_quote "it's")" = "'it''s'" ] ); check "yaml_quote doubles quotes" $?
if "$PY" -c 'import yaml' 2>/dev/null; then
  "$PY" - "$TMP/user-data.yaml" <<'EOF'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
assert d["users"][0]["name"] == "ubuntu"
assert d["users"][0]["ssh_authorized_keys"] == ["ssh-ed25519 AAAAC3Nza test@pc"]
assert all(isinstance(c, list) for c in d["runcmd"])
EOF
  check "user-data is valid YAML" $?
else
  echo "skip: PyYAML missing, YAML not parsed"
fi

# --- guest options and unit -------------------------------------------
guest_env() { . "$ROOT/guest/boite-setup.sh"; parse_guest_args "$@"; }
( guest_env; [ "$HOST" = 127.0.0.1 ] && [ "$MODE" = owner ] ); check "guest owner listens on loopback" $?
( guest_env --mode friend --public-url https://x.example --proxy-ip 192.168.1.210; [ "$HOST" = 0.0.0.0 ] )
check "guest friend listens on 0.0.0.0" $?
refuses guest_env --mode friend --public-url https://x.example; check "guest friend needs proxy ip" $?
( . "$ROOT/lib/log.sh"; . "$ROOT/guest/lib/common.sh"; . "$ROOT/guest/lib/boite_core.sh"
  render_unit 127.0.0.1 7337 boite "" ) > "$TMP/owner.service"
grep -qx 'ExecStart=%h/.local/lib/boite/boite-core --host 127.0.0.1 --port 7337' "$TMP/owner.service"; check "unit ExecStart" $?
grep -qx 'Restart=on-failure' "$TMP/owner.service"; check "unit Restart=on-failure (self-update)" $?
grep -qx 'KillMode=mixed' "$TMP/owner.service"; check "unit KillMode=mixed" $?
! grep -q BOITE_PUBLIC_URL "$TMP/owner.service"; check "owner unit has no public URL" $?
( . "$ROOT/lib/log.sh"; . "$ROOT/guest/lib/common.sh"; . "$ROOT/guest/lib/boite_core.sh"
  render_unit 0.0.0.0 7337 boite-alex https://x.example ) > "$TMP/friend.service"
grep -qx 'Environment=BOITE_PUBLIC_URL=https://x.example' "$TMP/friend.service"; check "friend unit has public URL" $?

# --- file manager -----------------------------------------------------
( guest_env; [ "$WITH_FILES" = 1 ] && [ "$FILES_HOST" = 127.0.0.1 ] && [ "$FILES_PORT" = 8080 ] )
check "guest owner files on loopback:8080" $?
( guest_env --mode friend --public-url https://x.example --proxy-ip 192.168.1.210; [ "$FILES_HOST" = 0.0.0.0 ] )
check "guest friend files on 0.0.0.0" $?
refuses guest_env --files-port 7337; check "guest refuses files port equal to Boite port" $?
( guest_env --proxy-ip 192.168.1.210; [ "$HOST" = 127.0.0.1 ] && [ "$FILES_HOST" = 0.0.0.0 ] )
check "guest owner with proxy: Boite on loopback, files on 0.0.0.0" $?
( . "$ROOT/lib/log.sh"; . "$ROOT/guest/lib/common.sh"; . "$ROOT/guest/lib/lockdown.sh"
  render_files_nft 192.168.1.210 8080 ) > "$TMP/files.nft"
grep -qx '    tcp dport 8080 ip saddr 192.168.1.210 accept' "$TMP/files.nft" \
  && grep -qx '    tcp dport 8080 drop' "$TMP/files.nft" && grep -qx '    iifname "lo" accept' "$TMP/files.nft"
check "owner nft table: proxy and loopback in, rest dropped" $?
! grep -q 'flush ruleset' "$TMP/files.nft"; check "owner nft table leaves other rules alone" $?
fb_env() { . "$ROOT/lib/log.sh"; . "$ROOT/guest/lib/common.sh"; . "$ROOT/guest/lib/filebrowser.sh"; }
( fb_env; render_fb_config 0.0.0.0 8080 boite-alex https://files-alex.example.org 192.168.1.210 ) > "$TMP/fb-friend.yaml"
( fb_env; render_fb_config 127.0.0.1 8080 boite "" "" ) > "$TMP/fb-owner.yaml"
grep -q '^    - path: "/home/boite/files"$' "$TMP/fb-owner.yaml"; check "files source is ~boite/files" $?
! grep -q 'adminPassword' "$TMP/fb-owner.yaml"; check "no admin password in the config" $?
! grep -q 'trustProxyHeaders' "$TMP/fb-owner.yaml"; check "owner config trusts no proxy" $?
grep -q '^    - "192.168.1.210"$' "$TMP/fb-friend.yaml"; check "friend config trusts the proxy only" $?
grep -q '^  externalUrl: "https://files-alex.example.org"$' "$TMP/fb-friend.yaml"; check "friend config has the external URL" $?
if "$PY" -c 'import yaml' 2>/dev/null; then
  "$PY" - "$TMP/fb-friend.yaml" <<'EOF'
import sys, yaml
d = yaml.safe_load(open(sys.argv[1]))
assert d["http"] == {"listen": "0.0.0.0", "port": 8080, "externalUrl": "https://files-alex.example.org",
                     "trustProxyHeaders": True, "trustedProxies": ["192.168.1.210"]}
assert d["server"]["database"]["path"] == "/home/boite/.local/share/filebrowser/database.sqlite"
assert d["auth"]["methods"]["password"]["adminUsername"] == "admin"
EOF
  check "file manager config is valid YAML" $?
fi
( fb_env; render_fb_unit ) > "$TMP/filebrowser.service"
grep -qx 'ExecStart=/usr/local/bin/filebrowser -c %h/.config/filebrowser/config.yaml' "$TMP/filebrowser.service"
check "file manager unit ExecStart" $?

# --- apt keys ------------------------------------------------------------
echo '-----BEGIN PGP PUBLIC KEY BLOCK-----' > "$TMP/armored.key"
printf '\231\002\r\004' > "$TMP/binary.key"
( . "$ROOT/lib/log.sh"; . "$ROOT/guest/lib/common.sh"; [ "$(keyring_ext "$TMP/armored.key")" = asc ] )
check "armored apt key is named .asc" $?
( . "$ROOT/lib/log.sh"; . "$ROOT/guest/lib/common.sh"; [ "$(keyring_ext "$TMP/binary.key")" = gpg ] )
check "binary apt key (GitHub CLI) is named .gpg" $?

# --- files -------------------------------------------------------------
"$PY" -m json.tool "$ROOT/guest/files/policy-friend.json" >/dev/null; check "policy is valid JSON" $?

echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" = 0 ]
