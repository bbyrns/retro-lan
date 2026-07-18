# retro-lan

A reproducible backend for a vintage-Windows LAN, built as **three
unprivileged LXC containers on a modern Proxmox VE host**. Point a
Windows 3.11 / 95 / 98 / 2000 machine at it and it gets:

- **File sharing** that actually shows up in Network Neighborhood —
  Samba tuned for SMB1/NT1, guest access, WINS, and a browse-master
  election it wins on purpose ([retro-samba](retro-samba/))
- **Era-locked web browsing** — an HTTP proxy that serves the Internet
  Archive's copy of the web as of a date you pick; out of the box it is
  forever 2000-11-09 ([waybackproxy](waybackproxy/))
- **A working Napster ecosystem** — a patched opennap-ng server, the
  metaserver the official Napster 2.0 beta client expects to find, a
  byte-order proxy that makes that client actually work, and a resident
  headless client that keeps your own music library permanently shared
  ([opennap](opennap/))

Everything is provisioned by script from a single site config file. No
binaries and no third-party source trees are vendored: the third-party
programs are fetched from their canonical homes (checksum/commit-pinned),
patched, and built at provision time.

## Network diagram

```text
   Win3.11/9x/2000 clients                         modern clients (optional)
        │  SMB1/NT1, HTTP, Napster                       │ SMB3 works too
        └───────────────┬────────────────────────────────┘
                        │
              LAN  172.16.1.0/24  (yours will differ — retro-lan.env)
                        │
        ┌───────────────┼──────────────────────┐
        │ Proxmox VE host (vmbr0 bridge)       │
        │               │                      │
        │   ┌───────────┼───────────┐          │
        │   ▼           ▼           ▼          │
        │ CT 210      CT 211      CT 220       │
        │ retro-samba opennap     waybackproxy │
        │ :139/:445   :8888/:8890 :8888        │
        │   │           │ :8875/6  (HTTP proxy │
        │   │(rw)       │(ro)       → archive.org)
        │   └────┬──────┘                      │
        │        ▼ bind mounts (mp0)           │
        │  /mnt/pve-nfs/nas  (host NFS mount)  │
        └────────┼──────────────────────────────┘
                 ▼
          NAS / NFS server (172.16.1.198:/mnt/user/retro)
```

The host mounts the NAS export once and bind-mounts it into the CTs:
read-write into retro-samba (the `[retro]` share), read-only into opennap
(the music library the resident client shares). waybackproxy needs no
storage — just outbound HTTPS to archive.org.

## Prerequisites

- **Proxmox VE** host with a bridge on the LAN your retro machines live on
  (reference build: PVE 9; nothing used here is 9-specific and PVE 8 should
  work identically). All CTs are Debian 12, unprivileged.
- **NFS-capable NAS** (or any NFS export; an export local to the PVE host
  works too) with `all_squash`-style anonymous mapping — see
  [common/host-storage.md](common/host-storage.md) for why that makes
  unprivileged-CT UID mapping a non-issue.
- **Your LAN facts**: subnet, gateway (do **not** assume `.1`), free IPs and
  VMIDs for the three CTs, and the names of your Proxmox storage pools.
- Internet access from the CTs at provision time (SourceForge,
  archive.debian.org, GitHub, PyPI) and from waybackproxy at runtime
  (archive.org).
- A retro client to enjoy it with. Client-side setup lives in
  [retro-samba/docs/client-setup.md](retro-samba/docs/client-setup.md) and
  [opennap/docs/client-setup.md](opennap/docs/client-setup.md).

Read [CAVEATS.md](CAVEATS.md) before exposing any of this beyond an
isolated/trusted network segment. SMB1 + LANMAN auth is deliberately,
irreparably insecure.

## Quick start

```sh
# 0. on the PVE host
git clone <this repo> && cd retro-lan
cp retro-lan.env.example retro-lan.env
$EDITOR retro-lan.env        # subnet, gateway, IPs, VMIDs, storage pools, NFS

# 1. host storage: NFS mount + the bind-mount pattern
#    (one fstab line + mkdir; walk through common/host-storage.md)

# 2. each service: create the CT, push the module, run its provision.sh.
#    The exact three-command sequence is in each module README ("Deploy"):
#      common/create-ct.sh --vmid ... --mp ...   # create + start the CT
#      tar czf ... && pct push ...               # copy the module in
#      pct exec ... provision.sh                 # idempotent build/config/verify
```

Order doesn't matter much; opennap's README suggests pairing it with
waybackproxy (the official client's embedded browser pane needs the proxy).
Every `provision.sh` is idempotent — re-run it after a failure or to converge
config drift. `create-ct.sh` resolves and downloads the current Debian 12
template by itself; nothing hardcodes template filenames or storage pool
names.

## Modules

| Module | CT (default) | What it provides | Docs |
|---|---|---|---|
| [retro-samba](retro-samba/) | 210 · 172.16.1.210 | SMB1/NT1 guest share `\\RETRO\retro`, WINS, browse master | [why each setting](retro-samba/README.md) · [client setup](retro-samba/docs/client-setup.md) |
| [opennap](opennap/) | 211 · 172.16.1.211 | opennap-ng 0.49.1 (patched) `:8888`, metaserver `:8875/:8876`, napswap `:8890`, nap library client | [architecture + gotchas](opennap/README.md) · [patches](opennap/patches/README.md) · [client setup](opennap/docs/client-setup.md) |
| [waybackproxy](waybackproxy/) | 220 · DHCP | [WaybackProxy](https://github.com/richardg867/WaybackProxy) (patched) HTTP time machine `:8888` | [patch set + log guide](waybackproxy/README.md) |
| [common](common/) | — | `create-ct.sh` LXC helper, host storage pattern | [host-storage.md](common/host-storage.md) |

## Design decisions

**LXC instead of Docker.** Two of the three services are
broadcast-dependent: NetBIOS browsing, browse-master elections, and WINS
registration assume the server is a first-class layer-2 citizen of the same
subnet as the clients, and Napster data connections want a real, stable
address in both directions. A bridged LXC container *is* that citizen — it
has its own MAC on vmbr0, receives subnet broadcasts, and needs no port
mapping. Doing the same in Docker means macvlan gymnastics (and the classic
host↔container blind spot), published-port juggling for protocols that embed
IPs, and a NetBIOS stack fighting NAT. The containers here are pets with an
OS, not stateless app images — LXC matches what they are.

**Unprivileged CTs + host-side NFS bind mounts.** The CTs run services that
deliberately speak museum-grade protocols; unprivileged containers keep a
compromise contained (root inside is a nobody-UID outside). The catch:
unprivileged CTs can't mount NFS themselves. So the PVE host mounts the
export once and bind-mounts it in (`mp0:`), and `all_squash` on the NFS
server makes every access anonymous, which sidesteps UID-mapping entirely.
Full write-up: [common/host-storage.md](common/host-storage.md).

**Patches + pinned builds, no vendoring.** Each third-party program is
fetched pristine (md5- or commit-pinned) and patched at provision time. That
keeps the repo tiny and the licensing clean (see
[LICENSE-NOTES.md](LICENSE-NOTES.md)), and makes every local change
inspectable as a diff instead of buried in a vendored tree.

**One env file, loud failures.** Site-specific values live in
`retro-lan.env` (never committed); scripts source it and refuse to guess —
most famously the default gateway, because assuming `.1` is how a stack like
this "works on my machine" and nowhere else.

## Repo layout

```text
retro-lan.env.example   # single source of site-specific values (copy to retro-lan.env)
common/                 # create-ct.sh + the NFS/bind-mount storage pattern
CAVEATS.md              # read before deploying — security posture, archive.org etiquette
LICENSE, LICENSE-NOTES.md
<service>/              # retro-samba/, opennap/, waybackproxy/ — each:
├── provision.sh        #   idempotent in-CT setup (build, config, verify)
├── config/             #   sanitized configs / templates
├── systemd/            #   unit files (or a README saying why none)
├── patches/            #   source patches applied at provision time
├── docs/               #   client-side setup guides
└── README.md           #   what it does and *why* each setting exists
```

## License

Original content is [MIT](LICENSE). Patch files carry the licenses of the
programs they modify (GPLv2 for opennap-ng, GPLv3 for WaybackProxy, nap's
and TekNap's own permissive terms) — reasoning and per-component detail in
[LICENSE-NOTES.md](LICENSE-NOTES.md).
