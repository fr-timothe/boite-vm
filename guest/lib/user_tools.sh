# ==============================================================
# Name:    guest/lib/user_tools
# Goal:    Tools installed in the boite user's home: Bun, Rust, Claude Code.
# Exports: install_user_tools
# Depends: lib/log.sh, guest/lib/common.sh
# ==============================================================

# Installs Bun, rustup and Claude Code for the boite user; skips what is there.
install_user_tools() {
  info "Bun, Rust and Claude Code for ${BOITE_USER}"
  as_boite 'command -v bun >/dev/null || [ -x ~/.bun/bin/bun ] || curl -fsSL https://bun.sh/install | bash >/dev/null'
  as_boite '[ -x ~/.cargo/bin/rustup ] || curl -fsSL https://sh.rustup.rs | sh -s -- -y >/dev/null'
  # Boite does not install Claude Code on Linux (docs: supported-agents.md).
  as_boite '[ -x ~/.local/bin/claude ] || curl -fsSL https://claude.ai/install.sh | bash >/dev/null'
  ok "bun, rustup, claude in ${BOITE_HOME}"
}
