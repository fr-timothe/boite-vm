# ==============================================================
# Name:    guest/lib/repos
# Goal:    Tools from their vendors' apt repositories or installers.
# Exports: install_docker, install_node, install_gh, install_chrome,
#          install_desktop_deps, install_tailscale
# Depends: lib/log.sh, guest/lib/common.sh
# ==============================================================

# Docker Engine and Compose from download.docker.com; boite joins the docker group.
install_docker() {
  info "Docker"
  local codename
  codename=$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
  add_apt_source docker https://download.docker.com/linux/ubuntu/gpg \
    "https://download.docker.com/linux/ubuntu ${codename} stable"
  apt-get update -q >/dev/null
  apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  usermod -aG docker "$BOITE_USER"
  ok "Docker (${BOITE_USER} in the docker group: root-equivalent in this VM)"
}

# Node.js 24 from NodeSource (same major as the user's PCs).
install_node() {
  info "Node.js 24"
  curl -fsSL https://deb.nodesource.com/setup_24.x | bash - >/dev/null
  apt_install nodejs
  ok "Node.js $(node --version)"
}

# GitHub CLI from cli.github.com.
install_gh() {
  info "GitHub CLI"
  add_apt_source github-cli https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    "https://cli.github.com/packages stable main"
  apt-get update -q >/dev/null
  apt_install gh
  ok "gh $(gh --version | head -1 | awk '{print $3}')"
}

# Google Chrome for boite browser (its .deb also adds Google's apt repo).
install_chrome() {
  info "Google Chrome"
  local deb=/tmp/google-chrome-stable_current_amd64.deb
  curl -fsSL -o "$deb" https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
  apt-get install -y -q "$deb" >/dev/null
  rm -f "$deb"
  ok "$(google-chrome --version)"
}

# Packages of boite desktop's private display (Xvfb, openbox, D-Bus, AT-SPI).
install_desktop_deps() {
  info "Virtual desktop packages"
  apt_install xvfb dbus-daemon at-spi2-core openbox
  ok "Virtual desktop packages"
}

# Tailscale; boite may run `tailscale serve` (operator). Login stays manual.
install_tailscale() {
  info "Tailscale"
  curl -fsSL https://tailscale.com/install.sh | sh >/dev/null
  tailscale set --operator="$BOITE_USER" 2>/dev/null \
    || warn "tailscale set --operator failed: run it after tailscale up"
  ok "Tailscale $(tailscale version | head -1)"
}
