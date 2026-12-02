# ==============================================================
# Name:    guest/lib/base
# Goal:    Base packages, the boite user and SSH hardening.
# Exports: install_base, create_boite_user, harden_ssh
# Depends: lib/log.sh, guest/lib/common.sh
# ==============================================================

# Installs the packages every mode needs.
install_base() {
  info "Base packages"
  apt-get update -q >/dev/null
  apt_install git curl ca-certificates gnupg jq unzip ripgrep build-essential \
    pkg-config python3 python3-venv ffmpeg ufw
  ok "Base packages"
}

# Creates the boite user: no password, no sudo, its own home.
create_boite_user() {
  if id "$BOITE_USER" >/dev/null 2>&1; then
    ok "User ${BOITE_USER} exists"
  else
    useradd --create-home --shell /bin/bash "$BOITE_USER"
    passwd -l "$BOITE_USER" >/dev/null
    ok "User ${BOITE_USER} created (no password, no sudo)"
  fi
  # npm -g installs into the user's prefix, so agent updates need no root.
  as_boite 'mkdir -p ~/.local/bin ~/.local/lib && echo "prefix=${HOME}/.local" > ~/.npmrc'
}

# Turns off SSH passwords and root login, once some account has a key.
harden_ssh() {
  if ! compgen -G '/home/*/.ssh/authorized_keys' >/dev/null; then
    warn "No authorized_keys found: SSH left as is, to avoid a lockout"
    return 0
  fi
  cat > /etc/ssh/sshd_config.d/10-boite-vm.conf <<'EOF'
# Written by boite-vm: keys only, no root.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
EOF
  systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
  ok "SSH: keys only, no root login"
}
