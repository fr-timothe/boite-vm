# ==============================================================
# Name:    guest/lib/redroid
# Goal:    Prepare Redroid (Android in Docker) for boite device:
#          binder module, adb, scrcpy and the compose file.
# Exports: install_redroid
# Depends: lib/log.sh, guest/lib/common.sh
# ==============================================================

REDROID_FILES="$(dirname "${BASH_SOURCE[0]}")/../files/redroid"

# Loads binder_linux (installing linux-modules-extra if it is missing there),
# keeps it at boot and copies the compose file to ~boite/redroid. Does not
# start Android: it holds RAM while it runs.
install_redroid() {
  info "Redroid"
  install -m 0644 "$REDROID_FILES/binder.conf" /etc/modprobe.d/binder.conf
  install -m 0644 "$REDROID_FILES/modules-load.conf" /etc/modules-load.d/binder.conf
  if ! modprobe binder_linux devices=binder,hwbinder,vndbinder 2>/dev/null; then
    info "binder_linux not in the base modules: installing linux-modules-extra-$(uname -r)"
    apt_install "linux-modules-extra-$(uname -r)"
    modprobe binder_linux devices=binder,hwbinder,vndbinder || die "binder_linux still missing"
  fi
  ls /dev/binder /dev/hwbinder /dev/vndbinder >/dev/null 2>&1 \
    || warn "binder devices not under /dev: check binderfs (redroid-doc)"
  apt_install adb scrcpy
  install -d -o "$BOITE_USER" -g "$BOITE_USER" "$BOITE_HOME/redroid"
  install -m 0644 -o "$BOITE_USER" -g "$BOITE_USER" "$REDROID_FILES/compose.yaml" "$BOITE_HOME/redroid/compose.yaml"
  ok "Redroid ready: cd ~/redroid && docker compose up -d, then adb connect 127.0.0.1:5555"
}
