# ==============================================================
# Name:    host/lib/args
# Goal:    Defaults and command-line parsing of boite-vm.sh.
# Exports: set_defaults, parse_args, validate_args, usage
# Depends: lib/log.sh
# ==============================================================

# Prints the help text.
usage() {
  cat <<'EOF'
Usage: boite-vm.sh --ssh-key <file> [options]

Creates an Ubuntu VM on this Proxmox node that installs Boite at first boot.

VM
  --id <n>              VM ID (default: next free ID)
  --name <name>         VM and Boite machine name (default: boite)
  --cores <n>           CPU cores (default: 4)
  --memory <MiB>        RAM (default: 8192)
  --disk <size>         Root disk size (default: 64G)
  --storage <id>        Disk storage (default: local-lvm)
  --bridge <name>       Network bridge (default: vmbr0)
  --ip <cidr|dhcp>      Address, e.g. 192.168.1.222/24 (default: dhcp)
  --gw <address>        Gateway, required with a fixed --ip
  --dns "<a> <b>"       Resolvers (default: "1.1.1.1 1.0.0.1")
  --snippets <id>       Storage holding cloud-init snippets (default: local)
  --ubuntu <codename>   Ubuntu release (default: resolute, 26.04 LTS)

Access
  --ssh-key <file>      Public key(s) for the admin user (required)
  --admin-user <name>   Admin user with sudo (default: ubuntu)

Boite
  --mode owner|friend   owner: your own Boite; friend: someone else's,
                        locked by an admin policy (default: owner)
  --public-url <url>    HTTPS address of a reverse proxy (friend mode)
  --proxy-ip <address>  Only address allowed to reach Boite (friend mode) and the
                        file manager (owner mode: opens it to that proxy)
  --port <n>            Boite port (default: 7337)
  --with-redroid        Prepare Redroid (Android in Docker) for boite device

Files (FileBrowser Quantum, a web file manager on ~boite/files)
  --no-files            Do not install it
  --files-port <n>      Port (default: 8080; friend: reachable from --proxy-ip only)
  --files-url <url>     Its HTTPS address on the reverse proxy (share links)

Script
  --repo <owner/name>   Repo the guest fetches (default: fr-timothe/boite-vm)
  --ref <git ref>       Branch, tag or commit to fetch (default: main)
  --no-start            Create the VM without starting it
  --no-wait             Start it without waiting for the install
  -y, --yes             Answer yes to every question
  -h, --help            This help
EOF
}

# Sets every option to its default value.
set_defaults() {
  VM_ID=""; VM_NAME=""; CORES=4; MEMORY=8192; DISK=64G
  STORAGE=local-lvm; BRIDGE=vmbr0; IP=dhcp; GW=""; DNS="1.1.1.1 1.0.0.1"
  SNIPPETS=local; UBUNTU=resolute
  SSH_KEY_FILE=""; ADMIN_USER=ubuntu
  MODE=owner; PUBLIC_URL=""; PROXY_IP=""; PORT=7337; WITH_REDROID=0
  WITH_FILES=1; FILES_PORT=8080; FILES_URL=""
  REPO=fr-timothe/boite-vm; REF=main
  START=1; WAIT=1; ASSUME_YES=0
}

# Reads the command line into the option variables; exits on an unknown flag.
parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --id) VM_ID="$2"; shift ;;
      --name) VM_NAME="$2"; shift ;;
      --cores) CORES="$2"; shift ;;
      --memory) MEMORY="$2"; shift ;;
      --disk) DISK="$2"; shift ;;
      --storage) STORAGE="$2"; shift ;;
      --bridge) BRIDGE="$2"; shift ;;
      --ip) IP="$2"; shift ;;
      --gw) GW="$2"; shift ;;
      --dns) DNS="$2"; shift ;;
      --snippets) SNIPPETS="$2"; shift ;;
      --ubuntu) UBUNTU="$2"; shift ;;
      --ssh-key) SSH_KEY_FILE="$2"; shift ;;
      --admin-user) ADMIN_USER="$2"; shift ;;
      --mode) MODE="$2"; shift ;;
      --public-url) PUBLIC_URL="$2"; shift ;;
      --proxy-ip) PROXY_IP="$2"; shift ;;
      --port) PORT="$2"; shift ;;
      --with-redroid) WITH_REDROID=1 ;;
      --no-files) WITH_FILES=0 ;;
      --files-port) FILES_PORT="$2"; shift ;;
      --files-url) FILES_URL="$2"; shift ;;
      --repo) REPO="$2"; shift ;;
      --ref) REF="$2"; shift ;;
      --no-start) START=0; WAIT=0 ;;
      --no-wait) WAIT=0 ;;
      -y|--yes) ASSUME_YES=1 ;;
      -h|--help) usage; exit 0 ;;
      *) die "Unknown option: $1 (see --help)" ;;
    esac
    shift
  done
  [ -n "$VM_NAME" ] || VM_NAME=boite
}

# Checks option values that need no Proxmox; exits on the first bad one.
validate_args() {
  [ -n "$SSH_KEY_FILE" ] || die "--ssh-key is required: without it nobody can log in"
  [ -r "$SSH_KEY_FILE" ] || die "Cannot read $SSH_KEY_FILE"
  grep -qE '^(ssh-|ecdsa-|sk-)' "$SSH_KEY_FILE" || die "$SSH_KEY_FILE holds no public SSH key"
  [[ "$MODE" =~ ^(owner|friend)$ ]] || die "--mode is owner or friend"
  [[ "$VM_NAME" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || die "--name: lowercase letters, digits and dashes"
  [[ "$ADMIN_USER" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || die "--admin-user is not a valid user name"
  [ "$ADMIN_USER" != boite ] || die "--admin-user cannot be boite: that user runs Boite without sudo"
  [[ "$CORES" =~ ^[0-9]+$ && "$MEMORY" =~ ^[0-9]+$ && "$PORT" =~ ^[0-9]+$ ]] || die "--cores, --memory and --port are numbers"
  [[ "$DISK" =~ ^[0-9]+G$ ]] || die "--disk is a size in G, e.g. 64G"
  [ -z "$VM_ID" ] || [[ "$VM_ID" =~ ^[0-9]+$ ]] || die "--id is a number"
  if [ "$IP" != dhcp ]; then
    [[ "$IP" =~ ^[0-9.]+/[0-9]+$ ]] || die "--ip is dhcp or an IPv4 CIDR such as 192.168.1.222/24"
    [ -n "$GW" ] || die "--gw is required with a fixed --ip"
  fi
  [[ "$REF" =~ ^[A-Za-z0-9._/-]+$ ]] || die "--ref has unexpected characters"
  [[ "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "--repo is owner/name"
  [[ "$FILES_PORT" =~ ^[0-9]+$ ]] || die "--files-port is a number"
  [ "$WITH_FILES" = 0 ] || [ "$FILES_PORT" != "$PORT" ] || die "--files-port must differ from --port"
  [ -z "$FILES_URL" ] || [[ "$FILES_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] \
    || die "--files-url is https://<host>"
  if [ "$MODE" = friend ]; then
    [[ "$PUBLIC_URL" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || die "friend mode needs --public-url https://<host>"
    [[ "$PROXY_IP" =~ ^[0-9.]+$ ]] || die "friend mode needs --proxy-ip, the reverse proxy's address"
    [ "$IP" != dhcp ] || die "friend mode needs a fixed --ip: the reverse proxy points at it"
  elif [ -n "$PROXY_IP" ]; then
    [[ "$PROXY_IP" =~ ^[0-9.]+$ ]] || die "--proxy-ip is an IPv4 address"
    [ "$WITH_FILES" = 1 ] || die "--proxy-ip in owner mode opens the file manager: drop --no-files"
    [ "$IP" != dhcp ] || die "--proxy-ip needs a fixed --ip: the reverse proxy points at it"
  fi
  return 0
}
