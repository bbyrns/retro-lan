# Host-side storage: NFS → bind mount → unprivileged CT

**The problem:** unprivileged LXC containers cannot mount NFS themselves
(no `CAP_SYS_ADMIN` in the initial user namespace, and the NFS client is a
kernel-side mount). Giving the CTs that ability would defeat the point of
running them unprivileged.

**The pattern:** the Proxmox host mounts the NFS export once, and each
container gets the directory bind-mounted in via an `mpN:` line in its config.
UID mapping is handled on the NFS server side with `all_squash` (every access
maps to a single anonymous UID on the export), so the shifted UIDs of the
unprivileged containers never need to line up with anything.

```text
NAS (NFS server, all_squash)          Proxmox VE host                 containers
172.16.1.198:/mnt/user/retro  ─NFS→  /mnt/pve-nfs/nas  ─bind(mp0)→  CT 210 /shares/nas   (rw)
                                                       ─bind(mp0)→  CT 211 /mnt/nas      (ro)
```

## 1. Host mounts the NFS export

`/etc/fstab` on the PVE host (actual working entry from the reference build):

```fstab
172.16.1.198:/mnt/user/retro  /mnt/pve-nfs/nas  nfs  vers=3,rw,hard,noatime,x-systemd.automount,x-systemd.mount-timeout=10  0  0
```

Notes:

- `x-systemd.automount` means boot doesn't hang if the NAS is down, and the
  mount comes up on first access.
- `hard` is deliberate: file-serving CTs should block rather than see I/O
  errors when the NAS blips.
- Create the mountpoint first: `mkdir -p /mnt/pve-nfs/nas && systemctl daemon-reload && mount /mnt/pve-nfs/nas`.

## 2. Bind mounts into the CTs

Actual `mp0:` lines from the reference build's CT configs (`/etc/pve/lxc/<vmid>.conf`):

```conf
# CT 210 (retro-samba) — read-write; Samba serves this to the retro clients
mp0: /mnt/pve-nfs/nas,mp=/shares/nas

# CT 211 (opennap) — read-only; the nap client only *shares* the music library
mp0: /mnt/pve-nfs/nas,mp=/mnt/nas,ro=1
```

`common/create-ct.sh` generates these with its repeatable `--mp` flag:

```sh
--mp /mnt/pve-nfs/nas:/shares/nas        # rw (CT 210)
--mp /mnt/pve-nfs/nas:/mnt/nas:ro       # ro (CT 211)
```

## 3. UID mapping (why this Just Works)

Inside an unprivileged CT, root is a shifted host UID (e.g. 100000). Nothing
inside the CT can own files on the NFS export as a "real" user. With
`all_squash` (unRAID exports do this by default; on a stock Linux NFS server
add `all_squash,anonuid=99,anongid=100` or similar to the export), every
request — from the host or from any CT — is squashed to the same anonymous
user, so ownership is uniform and no `lxc.idmap` gymnastics are needed.

Consequences to keep in mind:

- Per-user permissions on the share are meaningless — fine for this stack
  (the Samba share is guest-only, `force user = nobody`).
- Read-only enforcement for CT 211 comes from the `ro=1` bind mount, not from
  NFS or file modes.
- The CT-side mountpoint (`/shares/nas`, `/mnt/nas`) is created automatically
  by `pct` when the CT starts; services that depend on it should still guard
  with `RequiresMountsFor=` in their unit (see `opennap/systemd/nap-client.service`).
