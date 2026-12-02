# ==============================================================
# Name:    guest/lib/common
# Goal:    Helpers shared by the guest install steps.
# Exports: apt_install, as_boite, add_apt_source, BOITE_USER, BOITE_HOME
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

# Adds an apt source. $1: name, $2: key URL, $3: line after "deb [signed-by=...]".
add_apt_source() {
  local name="$1" key_url="$2" rest="$3" key="/etc/apt/keyrings/$1.asc"
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL "$key_url" -o "$key"
  chmod a+r "$key"
  printf 'deb [arch=%s signed-by=%s] %s\n' "$(dpkg --print-architecture)" "$key" "$rest" \
    > "/etc/apt/sources.list.d/${name}.list"
}
