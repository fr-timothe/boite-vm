#!/usr/bin/env bash
# ==============================================================
# Name:    install
# Goal:    One-line entry on a Proxmox node: fetch this repo at a ref
#          into a temp folder and run host/boite-vm.sh with the arguments.
# Usage:   bash -c "$(curl -fsSL https://raw.githubusercontent.com/fr-timothe/boite-vm/main/install.sh)" _ --ssh-key ~/.ssh/authorized_keys
# ==============================================================
set -euo pipefail

REPO="${BOITE_VM_REPO:-fr-timothe/boite-vm}"
REF="${BOITE_VM_REF:-main}"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
curl -fsSL "https://codeload.github.com/${REPO}/tar.gz/${REF}" | tar -xz -C "$dir" --strip-components=1
bash "$dir/host/boite-vm.sh" --repo "$REPO" --ref "$REF" "$@"
