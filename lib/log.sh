# ==============================================================
# Name:    log
# Goal:    Shared output helpers for the host and guest scripts.
# Exports: info, ok, warn, die, confirm
# ==============================================================

# Prints a step that starts.
info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# Prints a step that ended well.
ok() { printf '\033[1;32m ok\033[0m %s\n' "$*"; }

# Prints a warning on stderr; never stops the script.
warn() { printf '\033[1;33m !!\033[0m %s\n' "$*" >&2; }

# Prints an error on stderr and exits with status 1.
die() { printf '\033[1;31mERR\033[0m %s\n' "$*" >&2; exit 1; }

# Asks a yes/no question; returns 0 on yes. ASSUME_YES=1 answers yes.
confirm() {
  [ "${ASSUME_YES:-0}" = 1 ] && return 0
  local reply
  read -r -p "$* [y/N] " reply || return 1
  [[ "$reply" =~ ^[Yy]$ ]]
}
