# boite-vm

One command on a Proxmox VE node creates an Ubuntu 26.04 LTS VM that installs
[Boite](https://github.com/mtsu-dev/boite)'s Linux server core at first boot,
with the tools Boite's agents use. Two modes:

- **owner**: your own Boite machine, reached over your tailnet.
- **friend**: one VM per friend. Each friend owns their Boite, their threads
  and their sign-ins; an admin policy and a firewall keep the VM off your LAN.

> **Status: not yet run on a real Proxmox node.** The offline tests pass
> (see [Tests](#tests)); the points under [Not verified](#not-verified) are open.

## Quick start

On the Proxmox node, as root:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/fr-timothe/boite-vm/main/install.sh)" _ \
  --ssh-key ~/.ssh/authorized_keys
```

The script shows the plan and asks before it creates anything. Then it:

1. downloads the Ubuntu cloud image and checks its SHA-256;
2. writes a cloud-init snippet (keys-only SSH, no root login, no password);
3. creates the VM (q35, UEFI, VirtIO, guest agent) and starts it;
4. waits for the guest's install to finish (`/var/lib/boite-vm/setup.done`)
   and prints the next steps.

The guest's log is `/var/log/boite-setup.log`.

To pin a version, pass `--ref <tag>` and fetch `install.sh` from the same tag
(or set `BOITE_VM_REF`).

### Owner VM

```bash
... _ --ssh-key ~/.ssh/authorized_keys \
  --id 222 --name boite --ip 192.168.1.222/24 --gw 192.168.1.1   --proxy-ip 192.168.1.210 --files-url https://files.example.org
```

Boite listens on `127.0.0.1:7337`. `--proxy-ip` is optional in owner mode: it
opens the file manager to that reverse proxy (without it, the file manager
stays on `127.0.0.1`). Next steps, printed at the end:

1. `sudo tailscale up` (add `--login-server <url>` for Headscale).
2. Desktop app: Settings, Machines and updates, Add a device, Copy link.
3. In the VM: `sudo -iu boite /home/boite/.local/lib/boite/boite-core group join`,
   paste the link, then Ctrl+D.
4. Sign Claude Code in from Boite: Settings, Providers.
5. Files: a reverse-proxy route, `https://files.example.org` to
   `http://<vm-ip>:8080`, and the first password (see
   [File manager](#file-manager)).

### Friend VM

```bash
... _ --ssh-key ~/.ssh/authorized_keys \
  --mode friend --id 230 --name boite-alex \
  --ip 192.168.1.230/24 --gw 192.168.1.1 \
  --public-url https://boite-alex.example.org --proxy-ip 192.168.1.210
```

Friend mode needs a fixed IP, an HTTPS address and the IP of the reverse proxy
that serves it. Boite listens on `0.0.0.0:7337`; the firewall lets only the
proxy in. Next steps:

1. Reverse proxy: `https://boite-alex.example.org` to `http://<vm-ip>:7337`,
   WebSockets on, `Host` and `Origin` headers kept. Never plain HTTP on the
   internet.
2. Make the friend's owner link (it works once; send it like a password):
   `sudo -iu boite env BOITE_PUBLIC_URL=https://boite-alex.example.org /home/boite/.local/lib/boite/boite-core pair --owner`
3. The friend pastes it in their desktop app (Settings, Machines and updates)
   and signs their own agents in.
4. File manager: a second reverse-proxy route, e.g.
   `https://files-alex.example.org` to `http://<vm-ip>:8080` (pass it as
   `--files-url` for share links). Send the friend the first password:
   `sudo cat /var/lib/boite-vm/filebrowser-admin-password`.

The friend never gets SSH: you keep the admin account.

### File manager

Each VM gets [FileBrowser Quantum](https://github.com/gtsteffaniak/filebrowser)
(the maintained fork of File Browser, which is archived), so files can be
dropped in from a browser. It serves `~boite/files`, where Boite's agents read
them, and runs as the user `boite` (`filebrowser.service`, systemd user unit).

- Binary: `/usr/local/bin/filebrowser`, release `v2.1.0-stable` by default,
  checked against the SHA-256 GitHub records for it. It does not update
  itself: run `guest/boite-setup.sh --files-version <tag>` again.
- Config: `~boite/.config/filebrowser/config.yaml`; database and cache:
  `~boite/.local/share/filebrowser/`.
- Login: user `admin`. Setup sets a random first password, never logged,
  kept root-only in `/var/lib/boite-vm/filebrowser-admin-password`. The
  first login asks for a new one.
- Owner mode without `--proxy-ip` listens on `127.0.0.1`. With it, it listens
  on `0.0.0.0` and an nftables table of its own (`inet boite_files`, loaded by
  `boite-files-firewall.service`) lets only the proxy and loopback reach the
  port. No ufw in owner mode: Docker and Tailscale keep their rules.
- Friend mode listens on `0.0.0.0`; ufw lets only `--proxy-ip` in, and the
  config trusts forwarded headers from that address only.
- `--no-files` skips it.

## Options

`host/boite-vm.sh --help`:

| Option | Default | Meaning |
|---|---|---|
| `--ssh-key <file>` | required | Public key(s) for the admin user |
| `--id <n>` | next free | VM ID |
| `--name <name>` | `boite` | VM, hostname and Boite machine name |
| `--cores`, `--memory`, `--disk` | `4`, `8192`, `64G` | Size |
| `--storage`, `--bridge` | `local-lvm`, `vmbr0` | Disk storage, network bridge |
| `--ip <cidr\|dhcp>`, `--gw` | `dhcp` | Address; `--gw` needed with a fixed IP |
| `--dns "<a> <b>"` | `1.1.1.1 1.0.0.1` | Resolvers |
| `--snippets <id>` | `local` | Storage for the cloud-init snippet (asks before enabling snippets on it) |
| `--ubuntu <codename>` | `resolute` | Ubuntu release |
| `--admin-user <name>` | `ubuntu` | Admin user with sudo |
| `--mode owner\|friend` | `owner` | See above |
| `--public-url`, `--proxy-ip` | | Friend mode; `--proxy-ip` alone in owner mode opens the file manager to the proxy |
| `--port <n>` | `7337` | Boite port |
| `--with-redroid` | off | Prepare Redroid (Android in Docker) for `boite device` |
| `--no-files`, `--files-port`, `--files-url` | on, `8080` | [File manager](#file-manager) |
| `--repo`, `--ref` | `fr-timothe/boite-vm`, `main` | What the guest fetches |
| `--no-start`, `--no-wait`, `-y` | | Script behaviour |

The guest script also runs alone, as root, in any Ubuntu 26.04 x86_64 machine:
`guest/boite-setup.sh --help`. Run it again to add what is missing.

## What the VM gets

| | Owner | Friend |
|---|---|---|
| Boite core, systemd user unit `boite.service`, linger | yes | yes |
| Node.js 24, Bun, Rust, Python 3, build tools, ffmpeg, ripgrep, jq | yes | yes |
| GitHub CLI, Claude Code (native installer) | yes | yes |
| Google Chrome, Xvfb, openbox (for `boite browser` and `boite desktop`) | yes | yes |
| Docker Engine and Compose | yes | with `--with-redroid` |
| Tailscale (`boite` is operator, login stays manual) | yes | no |
| FileBrowser Quantum on `~boite/files` | `127.0.0.1:8080`, or proxy only with `--proxy-ip` | `0.0.0.0:8080`, proxy only |
| Admin policy `/etc/boite/policy.json` | no | yes |
| ufw: inbound SSH from the LAN, Boite and files from the proxy; no outbound to private ranges | no | yes |

Boite runs as the user `boite` (no password, no sudo) from
`~boite/.local/lib/boite/`, the layout its self-update needs: the core then
updates itself from the app.

## Security notes

- **The owner of a Boite core sees every thread and runs on its sign-ins.**
  That is why each friend gets a VM, not a device on yours.
- **Friend VMs can still reach the internet** and anything you publish there.
  The in-VM ufw rules block private ranges, but a friend with root could lift
  them. Add the Proxmox firewall on the VM's NIC (same rules) or a separate
  VLAN for a real boundary.
- **Docker is root.** With `--with-redroid` in friend mode the friend's agents
  can edit `/etc/boite/policy.json`. The script warns about it.
- The friend policy turns off analytics, issue reports and Tailscale Serve.
  It leaves `network.groups` alone (see below).
- No secret goes in this repo or in the snippet. The snippet holds public keys
  only and is `chmod 600`.
- The ISP router must forward only TCP 80/443 to the reverse proxy; the VM
  needs no other inbound port.

## Not verified

- Nothing has run on a real Proxmox node yet.
- `binder_linux` on Ubuntu 26.04's cloud kernel (`linux-image-virtual`): the
  script falls back to `linux-modules-extra-$(uname -r)`.
- The `qm guest exec` output format the wait loop greps (`"exitcode" : 0`).
- Whether `pair --owner` and Add machine need `network.groups` on, which is
  why the friend policy does not turn it off.
- That the core binds to `0.0.0.0` behind ufw and serves a proxied HTTPS
  origin as expected.
- The owner-mode nftables table: written by hand, checked
  at install time by `nft -c`, never loaded on a real VM yet.
- FileBrowser Quantum on Linux: the config and the admin password step were
  tried with its Windows build only. Running `user set` while the service
  runs was not tried.
- Boite releases are all nightlies so far (latest read:
  v2.0.0-nightly.20261130.1).

## Tests

```bash
bash tests/run.sh
```

Offline: `bash -n` and line endings of every script, option parsing, the
cloud-init user-data and the file manager config (parsed as YAML when PyYAML
is present), the systemd units and the policy file. ShellCheck (`.shellcheckrc`) passes at warning level.

## Layout

```
install.sh              one-line entry: fetch the repo at a ref, run the host script
host/boite-vm.sh        Proxmox side: image, snippet, VM, wait
host/lib/               args, image, cloud-init, qm helpers
guest/boite-setup.sh    VM side: tools, Boite core, policy, firewall
guest/lib/              one file per install step
guest/files/            friend policy, Redroid compose and module confs
lib/log.sh              shared output helpers
tests/run.sh            offline checks
```

## License

MIT, see [LICENSE](LICENSE). Third-party software the scripts install:
[CREDITS.md](CREDITS.md).
