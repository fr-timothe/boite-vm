# ==============================================================
# Name:    host/lib/image
# Goal:    Download the Ubuntu cloud image once and check its SHA-256.
# Exports: fetch_image
# Depends: lib/log.sh
# ==============================================================

IMAGE_CACHE=/var/lib/vz/template/boite-vm

# Prints the path of a verified cloud image for codename $1 (amd64).
# Downloads it when missing or when its checksum no longer matches.
fetch_image() {
  local codename="$1"
  local base="https://cloud-images.ubuntu.com/${codename}/current"
  local file="${codename}-server-cloudimg-amd64.img"
  local sums expected
  mkdir -p "$IMAGE_CACHE"
  sums=$(curl -fsSL "${base}/SHA256SUMS") || die "Cannot read ${base}/SHA256SUMS"
  expected=$(printf '%s\n' "$sums" | awk -v f="*${file}" '$2 == f { print $1 }')
  [ -n "$expected" ] || die "No checksum for ${file} in ${base}/SHA256SUMS"
  if [ -f "$IMAGE_CACHE/$file" ] && echo "${expected}  $IMAGE_CACHE/$file" | sha256sum -c --quiet - 2>/dev/null; then
    ok "Image already here: $IMAGE_CACHE/$file" >&2
  else
    info "Downloading ${file}" >&2
    curl -fL --progress-bar -o "$IMAGE_CACHE/$file.part" "${base}/${file}" || die "Download failed"
    echo "${expected}  $IMAGE_CACHE/$file.part" | sha256sum -c --quiet - || die "Checksum mismatch for ${file}"
    mv "$IMAGE_CACHE/$file.part" "$IMAGE_CACHE/$file"
    ok "Image checked (SHA-256)" >&2
  fi
  printf '%s\n' "$IMAGE_CACHE/$file"
}
