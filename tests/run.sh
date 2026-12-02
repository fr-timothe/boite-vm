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

# --- files -------------------------------------------------------------
"$PY" -m json.tool "$ROOT/guest/files/policy-friend.json" >/dev/null; check "policy is valid JSON" $?

echo "passed: $PASS, failed: $FAIL"
[ "$FAIL" = 0 ]
