#!/usr/bin/env bash
# ==============================================================
# Name:    boite-setup
# Goal:    Inside a fresh Ubuntu VM, as root: install the tools Boite's
#          agents use and Boite's server core. Run again to add what is
#          missing; the core then updates itself from the app.
# Depends: lib/log.sh, guest/lib/*.sh, guest/files/
# ==============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$ROOT/lib/log.sh"
. "$ROOT/guest/lib/common.sh"
. "$ROOT/guest/lib/base.sh"
. "$ROOT/guest/lib/repos.sh"
. "$ROOT/guest/lib/user_tools.sh"
. "$ROOT/guest/lib/boite_core.sh"
. "$ROOT/guest/lib/lockdown.sh"
. "$ROOT/guest/lib/redroid.sh"

STATE_DIR=/var/lib/boite-vm

usage() {
  cat <<'EOF'
Usage: boite-setup.sh [options]   (as root, in the VM)

  --mode owner|friend    owner: Docker, Tailscale, listens on 127.0.0.1
                         friend: no Docker, admin policy, firewall, listens
                         on 0.0.0.0 for a reverse proxy (default: owner)
  --name <name>          Machine name shown in Boite (default: hostname)
  --host <address>       Listen address (owner: 127.0.0.1, friend: 0.0.0.0;
                         the firewall lets only --proxy-ip in)
  --port <n>             Port (default: 7337)
  --public-url <url>     HTTPS address of the reverse proxy (friend)
  --proxy-ip <address>   Only address allowed to reach Boite (friend)
  --with-redroid         Prepare Redroid (needs Docker)
  --boite-version <tag>  Release to install (default: newest)
EOF
}

# Reads the options into variables; exits on a bad one.
parse_guest_args() {
  MODE=owner; NAME=$(hostname); HOST=""; PORT=7337; PUBLIC_URL=""; PROXY_IP=""
  WITH_REDROID=0; BOITE_TAG=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --mode) MODE="$2"; shift ;;
      --name) NAME="$2"; shift ;;
      --host) HOST="$2"; shift ;;
      --port) PORT="$2"; shift ;;
      --public-url) PUBLIC_URL="$2"; shift ;;
      --proxy-ip) PROXY_IP="$2"; shift ;;
      --with-redroid) WITH_REDROID=1 ;;
      --boite-version) BOITE_TAG="$2"; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "Unknown option: $1" ;;
    esac
    shift
  done
  [[ "$MODE" =~ ^(owner|friend)$ ]] || die "--mode is owner or friend"
  if [ "$MODE" = friend ]; then
    [ -n "$PUBLIC_URL" ] && [ -n "$PROXY_IP" ] \
      || die "friend mode needs --public-url and --proxy-ip"
    [ -n "$HOST" ] || HOST=0.0.0.0
  else
    [ -n "$HOST" ] || HOST=127.0.0.1
  fi
  return 0
}

# Prints what is left to do by hand.
next_steps() {
  # shellcheck disable=SC2088  # printed for the user, expanded by their shell
  local core="~/.local/lib/boite/boite-core"
  echo
  echo "Boite is installed. Next steps:"
  if [ "$MODE" = owner ]; then
    cat <<EOF
  1. Join your tailnet: sudo tailscale up (add --login-server <url> for Headscale).
  2. Desktop app: Settings, Machines and updates, Add a device, Copy link.
  3. In the VM: sudo -iu ${BOITE_USER} ${core} group join   (paste the link, then Ctrl+D)
  4. Sign Claude Code in from Boite: Settings, Providers.
EOF
  else
    cat <<EOF
  1. Reverse proxy: ${PUBLIC_URL} -> http://$(hostname -I | awk '{print $1}'):${PORT}, WebSockets on,
     Host and Origin headers kept. Never plain HTTP on the internet.
  2. Owner link for the friend (send it like a password, it works once):
     sudo -iu ${BOITE_USER} env BOITE_PUBLIC_URL=${PUBLIC_URL} ${core} pair --owner
     If the link shows another host, replace it with ${PUBLIC_URL}.
  3. The friend pastes it in the desktop app (Settings, Machines and updates)
     and signs their own agents in from Settings, Providers.
EOF
  fi
}

main() {
  [ "$(id -u)" = 0 ] || die "Run as root"
  [ "$(uname -m)" = x86_64 ] || die "Only x86_64 is supported"
  parse_guest_args "$@"
  mkdir -p "$STATE_DIR"
  rm -f "$STATE_DIR/setup.done" "$STATE_DIR/setup.failed"
  trap 'touch "$STATE_DIR/setup.failed"' ERR
  grep -q '^ID=ubuntu' /etc/os-release || warn "Not Ubuntu: written for Ubuntu 26.04, continuing"

  install_base
  create_boite_user
  harden_ssh
  install_node
  install_gh
  install_chrome
  install_desktop_deps
  if [ "$MODE" = owner ] || [ "$WITH_REDROID" = 1 ]; then install_docker; fi
  [ "$MODE" = friend ] && [ "$WITH_REDROID" = 1 ] \
    && warn "Docker in friend mode: the friend's agents get root and can edit /etc/boite/policy.json"
  [ "$MODE" = owner ] && install_tailscale
  install_user_tools
  [ "$WITH_REDROID" = 1 ] && install_redroid
  install_boite_core "$BOITE_TAG"
  if [ "$MODE" = friend ]; then
    write_policy
    firewall_friend "$PROXY_IP" "$PORT"
  fi
  start_boite "$HOST" "$PORT" "$NAME" "$PUBLIC_URL"

  touch "$STATE_DIR/setup.done"
  next_steps
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then main "$@"; fi
