# Credits

This repo holds only scripts. They download and install the software below
from its publishers, at install time; none of it is copied here. Each keeps
its own license and terms: read them before you use it.

| Software | Publisher | Fetched from |
|---|---|---|
| Boite server core | mtsu-dev | GitHub releases of `mtsu-dev/boite` |
| Ubuntu 26.04 LTS cloud image | Canonical | cloud-images.ubuntu.com |
| Node.js 24 | OpenJS Foundation, packaged by NodeSource | deb.nodesource.com |
| Bun | Oven | bun.sh |
| Rust toolchain (rustup) | Rust Foundation | sh.rustup.rs |
| Claude Code | Anthropic | claude.ai/install.sh |
| GitHub CLI | GitHub | cli.github.com |
| Google Chrome | Google | dl.google.com |
| Docker Engine and Compose | Docker | download.docker.com |
| Tailscale | Tailscale | tailscale.com/install.sh |
| FileBrowser Quantum (Apache-2.0) | gtsteffaniak | GitHub releases of `gtsteffaniak/filebrowser` |
| Redroid image | remote-android | Docker Hub `redroid/redroid` |
| adb, scrcpy, Xvfb, openbox, ufw and other packages | their projects, packaged by Ubuntu | Ubuntu archive |

The Redroid compose file and module settings follow
[remote-android/redroid-doc](https://github.com/remote-android/redroid-doc).
The systemd unit follows Boite's `docs/server.md`.
