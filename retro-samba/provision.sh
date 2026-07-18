#!/usr/bin/env bash
#
# provision.sh — retro-samba (SMB1/NT1 file server for Win 3.11 – Win2000)
#
# Idempotent. Run as root INSIDE the freshly created CT, with this service
# directory available (see README.md for the pct push one-liner).
#
# Environment overrides (defaults match the reference build):
#   SHARE_PATH   path the [retro] share serves; normally the mp0 bind mount
#                target from the CT config                     [/shares/nas]
#   LAN_SUBNET   CIDR allowed by `hosts allow`                 [172.16.1.0/24]

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "ERROR: $*" >&2; exit 1; }

export SHARE_PATH="${SHARE_PATH:-/shares/nas}"
export LAN_SUBNET="${LAN_SUBNET:-172.16.1.0/24}"

TEMPLATE="$HERE/config/smb.conf.template"
[[ -f "$TEMPLATE" ]] || die "config/smb.conf.template not found next to this script"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq samba gettext-base   # gettext-base provides envsubst

# Share directory: normally already present as the mp0 bind mount; creating it
# is harmless and covers local-disk setups.
mkdir -p "$SHARE_PATH"
if ! mountpoint -q "$SHARE_PATH"; then
    echo "note: $SHARE_PATH is not a mount point — serving CT-local disk." \
         "For NAS-backed storage see common/host-storage.md" >&2
fi

# Deploy config, substituting ONLY the two site variables (an unrestricted
# envsubst would eat any stray $ in the config).
# shellcheck disable=SC2016  # the single-quoted $VARs are envsubst's filter list, not shell expansion
envsubst '$SHARE_PATH $LAN_SUBNET' < "$TEMPLATE" > /etc/samba/smb.conf.staged

# Gate on testparm BEFORE the config goes live.
testparm -s /etc/samba/smb.conf.staged >/dev/null 2>&1 \
    || { testparm -s /etc/samba/smb.conf.staged >&2 || true; die "testparm rejected the generated smb.conf"; }
mv /etc/samba/smb.conf.staged /etc/samba/smb.conf

# BOTH daemons, always: smbd serves files, nmbd does NetBIOS name resolution,
# WINS, and the browse-master role. With nmbd missing, shares still work by IP
# but browsing/name lookup fails silently on retro clients.
systemctl enable smbd nmbd >/dev/null
systemctl restart smbd nmbd

echo "retro-samba provisioned:"
echo "  [retro] -> $SHARE_PATH, guest access, allowed from $LAN_SUBNET"
echo "  smbd + nmbd running; WINS server at this CT's IP"
