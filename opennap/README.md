# opennap

A working Napster for the LAN — four cooperating services in one unprivileged
CT (default 172.16.1.211), serving everything from the official Windows
Napster 2.0 betas to nap/WinMX-style clients, with the NAS music library
permanently online as a share.

## Architecture

```text
 Win98 + official Napster 2.0b       nap / WinMX / TekNap clients
 (HOSTS: metaserver name -> CT)               |
          |                                   |
          | :8876  metaserver                 | :8875  metaserver
          v        "go to CT:8890"            v        "go to CT:8888"
   +-------------+                            |
   |  napswap    |  <-- big-endian headers    |
   |   :8890     |                            |
   +------l------+                            |
          | little-endian headers             |
          v                                   v
   +--------------------------------------------------+
   |            opennap-ng 0.49.1 (patched)           |
   |              :8888  (+ :8889 stats)              |
   +------------------------^-------------------------+
                            |
              +-------------l--------------+
              | nap-client (nick: library) |--ro--> /mnt/nas/VINTAGE-MUZAK
              |  nap 1.5.4 patched, tmux   |
              +----------------------------+
```

- **opennap** — patched opennap-ng 0.49.1, the actual Napster server, `:8888`.
- **napmeta** — [scripts/metaserver.py](scripts/metaserver.py), the tiny
  "which server should I use" responder. `:8875` answers nap/WinMX-style
  clients and points them at `:8888`; `:8876` answers the official client and
  points it at `:8890` (napswap). Two ports because **the official client
  hardcodes metaserver behavior on 8876, not 8875** — the split is what lets
  each client family land on the right path automatically.
- **napswap** — [scripts/napswap.py](scripts/napswap.py), `:8890` → `:8888`.
  Exists because the official Napster client frames every protocol message
  with **big-endian** header shorts while opennap (and everything else)
  speaks **little-endian**; napswap swaps the two 16-bit header fields
  (length, type) in both directions and passes payloads untouched.
- **nap-client** — patched nap 1.5.4 in a tmux session under systemd, logged
  in as nick **`library`**, sharing the music mount read-only. This is how
  the NAS music library appears in every client's search results — the
  network is never empty.

## Source fixes (see also [patches/README.md](patches/README.md))

1. **opennap-ng: compile out `USE_INVALID_CLIENTS`** — via
   `./configure --disable-invalid-clients`. The stock config ships a
   client-string ban list whose defaults include `nap*`: **the server's own
   ban list rejects nap itself**, so the library client could never log in.
   (The reference build got the same result by commenting the `#define` out
   of the generated `src/config.h`, which is why this fix appears in no
   source diff.)
2. **opennap-ng: `patches/opennap-ng-0.49.1-version-check.patch`** — remove
   the `ISUSER` guard in the version_check handler so a **pre-login** type-4
   message gets a reply. The official client sends version_check before
   login completes; stock opennap silently ignores it and the client hangs
   forever at *"Checking version"*.
3. **nap: `patches/nap-1.5.4-backslash-masquerade.patch`** — in `library.c`,
   convert the masqueraded share name to backslashes after `masquerade()`.
   nap advertises Unix-style paths; the 2.0-beta client concatenates its save
   directory and produces `c:\MUSIC\/1/...`, and the download save fails
   (`CreateFile` error). Safe for other clients: stock nap's receive side
   (`scmds.c`) already normalizes `\` back to `/`.

Both builds need
`CFLAGS='-O2 -fcommon -Wno-implicit-function-declaration -Wno-implicit-int -Wno-int-conversion -Wno-incompatible-pointer-types'`
— early-2000s C hits gcc≥10's stricter defaults otherwise. provision.sh
applies these (taken verbatim from the reference build's `config.status`),
plus one behavior-neutral build patch (`nap-1.5.4-ncurses-opaque.patch`) for
distros whose ncurses hides WINDOW internals. Both builds are verified on
gcc 13 / Debian-12-era autotools: patched opennap-ng and nap compile clean
from the pristine tarballs with exactly the provision.sh recipe.

**Not a bug, a landmine:** nap *masquerades* all share paths as `/1/<file>`
by design. Wire captures and client transfer windows will never show real
directory names — that's the masquerade working, not path corruption. Don't
chase that ghost. (The backslash patch operates on exactly these masqueraded
names.)

## Configuration, with reasons

### How the config is actually applied — a landmine

opennap-ng 0.49.1 reads **exactly one** config file:
`<prefix>/share/opennap-ng/opennap-config.txt` (`FILENAME_CONFIG` in
`src/opennap.h`). A file named plain `config` in that directory is **silently
ignored** — classic drscholl opennap used that name, opennap-ng doesn't. The
reference box fell into exactly this trap: its hand-written `config` was never
read and the live server actually ran on the stock sample's defaults
(discovered when a test server ignored a port override placed in `config`).

provision.sh therefore appends
[config/opennap-ng/opennap-config-overrides.txt](config/opennap-ng/opennap-config-overrides.txt)
to the installed `opennap-config.txt` between markers (idempotently): the
parser is last-value-wins — verified empirically — so appended values
override the sample defaults. It also comments out the sample's
`invalid_clients` line (that variable doesn't exist in this
`--disable-invalid-clients` build and logs an error at startup).

### opennap server settings — [config/opennap-ng/opennap-config-overrides.txt](config/opennap-ng/opennap-config-overrides.txt)

| Setting | Why |
|---|---|
| `registered_only off`, `auto_register on` | Zero-friction LAN: any client logs straight in and gets an account created for it. |
| `max_connections 64`, `max_shared 200000`, `max_results 500`, `eject_when_full off` | Public-server training wheels removed — one "user" (the library) legitimately shares tens of thousands of files and must not be ejected for it. |
| `max_clones 32` | **All official-client traffic arrives via napswap on the same host**, so every 2.0-beta client plus the resident nap-client presents the same source IP to opennap. The default `max_clones 3` mysteriously locks out the third-ish concurrent client. |

Users file: `/opt/opennap/share/opennap-ng/opennap-users.txt` (mode 600,
owner `nap`). The repo ships a **format template only**
([config/opennap-ng/opennap-users.txt.template](config/opennap-ng/opennap-users.txt.template))
— never real hashes.

> ⚠️ The users db `make install` puts there contains a **default admin
> account — nick `Elite`, password `elite`** — which would be live on every
> fresh install. provision.sh replaces it with an empty db (just the
> `:version 1` header; the file must exist — opennap exits at startup
> without it) and leaves any db that already has real accounts alone.

### Users, passwords, and the Elite promotion

Create accounts by using them: with `auto_register on`, the first login of a
nick creates it at level `User`. To make an admin:

1. Log in once from any client with your admin nick + password.
2. `systemctl stop opennap` — **SIGTERM is what makes opennap dump the user
   database to disk**; Ctrl-C or `kill -9` loses it (see gotchas).
3. Edit `/opt/opennap/share/opennap-ng/opennap-users.txt`: on your nick's
   line, change the level field `User` → `Elite`.
4. `systemctl start opennap`.

Hashes are `1,<salt>,<digest>` strings. The source ships `src/mkpass.c`
(`mkpass PASSWORD` prints a pasteable hash; `mkpass -c 'HASH' PASSWORD`
verifies) but the default Makefile doesn't build it — auto-register plus the
offline edit above covers normal use without it.

> ### ⚠️ CRITICAL: the sharing nick must stay level `User`
>
> opennap's `no_share_level` (default 4 = Elite) makes high-level users
> **exempt from filesharing**: their `add_file` messages are silently
> dropped. Promote `library` to Elite and it logs in fine, looks fine, and
> shares **0 files with no error anywhere**. Elite is for the admin nick
> only; the nick that shares the music library must remain `User`.

### nap client — [config/napconf](config/napconf)

| Setting | Why |
|---|---|
| `servers=<CT_IP>:8888` **and** `nometa=1`, together | `servers=` alone is ignored/overwritten: without `nometa=1`, nap asks its default metaserver first — gotnap.com, dead for two decades — and hangs/fails before ever reading the list. The pair must be set together. |
| `autorestart=1` | systemd restarts the tmux wrapper if nap *exits*, but a dropped server connection leaves nap running disconnected; this makes nap itself reconnect. |
| `user=library`, `pass=` | Placeholder password in the repo — set your own; auto_register registers whatever the first login presents. |
| `upload=/mnt/nas/VINTAGE-MUZAK` | The read-only music bind mount (templated by provision.sh from `MUSIC_DIR`). |

### systemd units — [systemd/](systemd/)

`opennap.service` (runs as `nap`), `napmeta.service`, `napswap.service`
(`After=opennap`), `nap-client.service` (tmux wrapper, `Type=forking`,
`RequiresMountsFor=/mnt/nas` so it waits for the music mount). provision.sh
enables **all four** — the reference build accidentally left `opennap`
disabled and it only survived until the next reboot.

## Operational gotchas (each one cost real debugging time)

- **Silent IP bans from the internal ban list (ibl).** opennap bans IPs on
  its own after failed logins or rapid reconnects, and tells no one. If a
  client that worked yesterday suddenly can't connect: `systemctl restart
  opennap` *first* — a restart clears the ibl — and only then start debugging.
- **The user database only dumps on SIGTERM.** Registrations and level edits
  live in memory; `systemctl stop`/`restart` (SIGTERM) writes them out,
  Ctrl-C in a foreground session or `kill -9` discards them. Always stop via
  systemctl.
- **Win98 HOSTS file: no `.txt` extension.** The official client resolves
  the metaserver **by name**, so `C:\WINDOWS\HOSTS` must map that name to
  this CT — and Notepad silently saves `HOSTS.txt`, which Windows ignores.
  Details in [docs/client-setup.md](docs/client-setup.md).
- **Pair with the [waybackproxy](../waybackproxy/) module.** The official
  client embeds an IE browser pane pointed at napster.com; it needs the
  proxy *and its paramstrip patch* to render the archived home page instead
  of errors (the client appends `?02b103`-style version tags that defeat
  exact-URL snapshot lookup).

## Deploy

On the PVE host, from the repo root (after setting up `retro-lan.env` and
host storage):

```sh
source retro-lan.env
./common/create-ct.sh \
    --vmid "$OPENNAP_VMID" --hostname "$OPENNAP_HOSTNAME" \
    --ip "$OPENNAP_IP/$LAN_CIDR_BITS" --gw "$LAN_GATEWAY" \
    --cores 2 --memory 512 --disk-gb 8 --nesting \
    --mp "$HOST_NFS_MOUNTPOINT:/mnt/nas:ro"

tar czf /tmp/opennap.tgz -C opennap .
pct push "$OPENNAP_VMID" /tmp/opennap.tgz /root/opennap.tgz
pct exec "$OPENNAP_VMID" -- bash -c \
    "mkdir -p /root/opennap && tar xzf /root/opennap.tgz -C /root/opennap && OPENNAP_IP=$OPENNAP_IP bash /root/opennap/provision.sh"
```

provision.sh downloads the pristine tarballs (SourceForge / Debian archive,
md5-pinned; if a mirror dies, drop the tarball into the CT's
`/usr/local/src/` and re-run), builds and installs both programs, deploys
configs and units, and verifies all four services are active.

## Files

- `provision.sh` — idempotent in-CT build + install + verify
- `config/opennap-ng/opennap-config-overrides.txt` — server settings, appended to the one config file opennap-ng actually reads (documented above)
- `config/opennap-ng/opennap-users.txt.template` — users-file format reference (placeholders only)
- `config/napconf` — nap client config (`library` user; password is a placeholder)
- `scripts/metaserver.py`, `scripts/napswap.py` — the two Python services (IP templated in by provision.sh)
- `patches/` — source patches + the configure-flag note ([patches/README.md](patches/README.md))
- `systemd/` — `opennap`, `napmeta`, `napswap`, `nap-client` units
- `docs/client-setup.md` — Win98 official-client setup, WinMX/nap setup, verification walkthrough
