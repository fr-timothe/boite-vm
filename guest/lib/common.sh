# ==============================================================
# Name:    guest/lib/common
# Goal:    Helpers shared by the guest install steps.
# Exports: apt_install, as_boite, add_apt_source, keyring_ext, BOITE_USER, BOITE_HOME
# Depends: lib/log.sh
# ==============================================================

BOITE_USER=boite
BOITE_HOME=/home/boite
export DEBIAN_FRONTEND=noninteractive

# Installs Debian packages without questions.
apt_install() {
  apt-get install -y -q --no-install-recommends "$@" >/dev/null
}

# Runs shell command $1 as the boite user, in a login shell (its own HOME and PATH).
as_boite() {
  runuser -l "$BOITE_USER" -c "$1"
}

# Prints the keyring extension apt needs for key file $1: asc when it is
# ASCII-armored, gpg when binary (apt ignores a binary key named .asc).
keyring_ext() {
  if head -c 5 "$1" | grep -q -- '-----'; then echo asc; else echo gpg; fi
}

# Adds an apt source. $1: name, $2: key URL, $3: line after "deb [signed-by=...]".
add_apt_source() {
  local name="$1" key_url="$2" rest="$3" tmp key
  install -d -m 0755 /etc/apt/keyrings
  tmp=$(mktemp)
  curl -fsSL "$key_url" -o "$tmp"
  key="/etc/apt/keyrings/${name}.$(keyring_ext "$tmp")"
  rm -f "/etc/apt/keyrings/${name}.asc" "/etc/apt/keyrings/${name}.gpg"
  install -m 0644 "$tmp" "$key"
  rm -f "$tmp"
  printf 'deb [arch=%s signed-by=%s] %s\n' "$(dpkg --print-architecture)" "$key" "$rest" \
    > "/etc/apt/sources.list.d/${name}.list"
}
