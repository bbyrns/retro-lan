# retro-samba

Samba file server for **legacy SMB1/NT1 clients** — Windows 3.11, 95, 98SE,
and 2000 — running in an unprivileged LXC (default CT 210, 172.16.1.210).
One guest share `[retro]` at `/shares/nas`, backed by NAS storage bind-mounted
from the Proxmox host ([../common/host-storage.md](../common/host-storage.md)).

The config ([config/smb.conf.template](config/smb.conf.template)) is taken from
a working build. Most of its value is in *why* each setting is there:

## Why these settings

### Protocol and authentication

```conf
server min protocol = NT1
ntlm auth = yes
lanman auth = yes
```

Modern Samba ships with everything Win9x speaks **disabled**: the default
minimum protocol is SMB2 (which no 9x/NT4 client has), and LANMAN/NTLMv1
authentication are off. These three lines re-enable the old world.

**Tradeoff, stated plainly:** this deliberately weakens authentication and
transport security. SMB1 has no signing/encryption story worth the name, and
LANMAN hashes are trivially crackable. Run this on an isolated or trusted LAN
segment only — the config also pins `hosts allow` to your subnet as a
seatbelt, not a substitute.

Note what is *not* set: `server max protocol` stays at the default (SMB3).
Samba negotiates per client, so the same share serves a Windows 98 box over
SMB1 and a modern client over SMB3 simultaneously — handy for e.g. Clonezilla
(`vers=` negotiation) imaging machines from the same share the retro clients
use.

### Browse master: winning the election on purpose

```conf
os level = 255
preferred master = yes
local master = yes
domain master = yes
wins support = yes
```

Network Neighborhood is populated by a **browse master** elected among all
NetBIOS speakers on the subnet. Any other Samba server or NAS on the LAN
contests that election (Samba's default `os level` is 20), and when the wrong
box wins — one that doesn't know about your retro clients, or vanishes into
power-saving — Network Neighborhood turns *intermittently empty*. Symptoms
come and go with election timing, which makes it maddening to debug.

This config ends the argument: maximum `os level`, force elections on start
(`preferred master`), claim both local and domain master roles, and act as
the WINS server so clients can do point-to-point name lookup instead of
broadcasts.

**Countermeasure for every *other* SMB server on the subnet** (NAS, Linux
boxes, etc.) — make them concede:

```conf
local master = no
preferred master = no
domain master = no
os level = 0
```

or, if they only serve modern clients: `disable netbios = yes` (NetBIOS is
irrelevant to SMB2+, which connects directly over 445).

**Diagnostic signature of a contested election:** `nmbd` logs showing
repeated `WORKGROUP<1d>` name queries with *multiple* responders, recurring
roughly every 5 minutes (elections re-trigger continuously). One healthy
master = one responder, then silence.

### Running programs from the share

```conf
acl allow execute always = yes
```

NT-family clients (Windows 2000 and later) request `FILE_EXECUTE` when
launching a binary. Files copied onto the share land as `0644` on the POSIX
side — no execute bit — so launching an `.exe` fails with *access denied*
while copying/reading the very same file works fine. This setting tells Samba
to grant `FILE_EXECUTE` regardless of the POSIX mode. Essential on any share
you run installers or games from.

### Guest access

```conf
security = user
map to guest = Bad User
guest ok = yes          # on the share
force user = nobody
```

This share is **guest-only by design**: any username, any password (or none)
maps to the guest account, and all file access happens as `nobody`. That
sidesteps the Win9x password-encryption dance entirely — no
`EnablePlainTextPassword` registry edits, no per-client account matching, no
smbpasswd database at all (the reference system had zero Samba users).

`lanman auth = yes` stays on regardless, so if you *do* add authenticated
users (below), Win9x clients can still log in with their LANMAN-hashed
passwords.

### Two daemons, not one

`provision.sh` enables **both `smbd` and `nmbd`**. smbd serves files; nmbd
does NetBIOS name registration, WINS, and the browse-master role. If nmbd
isn't running, connecting by IP still works, so everything *looks* fine in
quick tests — but name resolution and browsing fail silently on the retro
clients. (No custom units: the stock Debian ones are used, see
[systemd/README.md](systemd/README.md).)

## Optional: authenticated users

The shipped config needs no accounts. If you want per-user shares instead,
create your own credentials (never commit them):

```sh
adduser --no-create-home --disabled-login alice   # POSIX account to map to
smbpasswd -a alice                                 # sets the SMB password
```

then set `guest ok = no` on the share (and drop `force user` if you want real
ownership). Keep `lanman auth = yes` or Win9x clients won't authenticate.

## Deploy

On the PVE host, from the repo root (after setting up `retro-lan.env` and
host storage):

```sh
source retro-lan.env
./common/create-ct.sh \
    --vmid "$SAMBA_VMID" --hostname "$SAMBA_HOSTNAME" \
    --ip "$SAMBA_IP/$LAN_CIDR_BITS" --gw "$LAN_GATEWAY" \
    --cores 1 --memory 512 --disk-gb 4 \
    --mp "$HOST_NFS_MOUNTPOINT:/shares/nas"

tar czf /tmp/retro-samba.tgz -C retro-samba .
pct push "$SAMBA_VMID" /tmp/retro-samba.tgz /root/retro-samba.tgz
pct exec "$SAMBA_VMID" -- bash -c \
    'mkdir -p /root/retro-samba && tar xzf /root/retro-samba.tgz -C /root/retro-samba && bash /root/retro-samba/provision.sh'
```

`provision.sh` is idempotent: installs samba, renders the config with
`envsubst` (`SHARE_PATH`, `LAN_SUBNET` — override via environment), creates
the share directory, gates on `testparm`, and enables/restarts both daemons.

## Client setup & troubleshooting

See [docs/client-setup.md](docs/client-setup.md): Win98 TCP/IP + WINS
configuration, the ping → `net use` → Network Neighborhood diagnostic ladder,
and the Win98 failed-connection cache quirk that makes server-side fixes look
broken.

## Files

- `config/smb.conf.template` — the whole configuration (envsubst: `${SHARE_PATH}`, `${LAN_SUBNET}`)
- `provision.sh` — idempotent in-CT setup
- `docs/client-setup.md` — client-side guide
- `systemd/` — intentionally no custom units (stock Debian smbd/nmbd)
