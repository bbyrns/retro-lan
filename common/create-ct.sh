#!/usr/bin/env bash
#
# create-ct.sh — shared LXC creation helper for the retro-lan stack.
#
# Wraps `pct create` + `pct start` for Proxmox VE 8.x, Debian 12 template,
# unprivileged containers. Run on the PVE host as root.
#
# Usage:
#   create-ct.sh --vmid 210 --hostname samba-retro \
#       --ip 172.16.1.210/24 --gw 172.16.1.254 \
#       [--storage local-zfs] [--bridge vmbr0] \
#       [--cores 1] [--memory 512] [--swap 512] [--disk-gb 4] \
#       [--mp hostpath:ctpath[:ro]]... [--nesting] [--no-start]
#
#   --ip may be "dhcp" (then --gw must be omitted).
#   --mp is repeatable and becomes mp0, mp1, ... bind mounts.
#
# Defaults for --storage/--bridge come from retro-lan.env at the repo root.

set -euo pipefail

die() { echo "ERROR: $*" >&2; exit 1; }

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$REPO_ROOT/retro-lan.env"
if [[ -f "$ENV_FILE" ]]; then
    # shellcheck source=/dev/null
    source "$ENV_FILE"
else
    echo "note: $ENV_FILE not found (copy retro-lan.env.example); relying on flags only" >&2
fi

usage() { sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 1; }

VMID="" CT_HOSTNAME="" IP="" GW=""
STORAGE="${CT_STORAGE:-}"
BRIDGE="${LAN_BRIDGE:-vmbr0}"
CORES=1 MEMORY=512 SWAP=512 DISK_GB=4 NESTING=0 START=1
MPS=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --vmid)     VMID="$2"; shift 2 ;;
        --hostname) CT_HOSTNAME="$2"; shift 2 ;;
        --ip)       IP="$2"; shift 2 ;;
        --gw)       GW="$2"; shift 2 ;;
        --storage)  STORAGE="$2"; shift 2 ;;
        --bridge)   BRIDGE="$2"; shift 2 ;;
        --cores)    CORES="$2"; shift 2 ;;
        --memory)   MEMORY="$2"; shift 2 ;;
        --swap)     SWAP="$2"; shift 2 ;;
        --disk-gb)  DISK_GB="$2"; shift 2 ;;
        --mp)       MPS+=("$2"); shift 2 ;;
        --nesting)  NESTING=1; shift ;;
        --no-start) START=0; shift ;;
        -h|--help)  usage ;;
        *)          die "unknown flag: $1 (see --help)" ;;
    esac
done

[[ -n "$VMID" ]]        || die "--vmid is required"
[[ -n "$CT_HOSTNAME" ]] || die "--hostname is required"
[[ -n "$IP" ]]          || die "--ip is required (CIDR like 172.16.1.210/24, or 'dhcp')"
[[ -n "$STORAGE" ]]     || die "--storage is required (or set CT_STORAGE in retro-lan.env)"

if [[ "$IP" == "dhcp" ]]; then
    [[ -z "$GW" ]] || die "--gw makes no sense with --ip dhcp"
    NET0="name=eth0,bridge=${BRIDGE},ip=dhcp,type=veth"
else
    # Gateway is deliberately an explicit, required flag: assuming .1 is a
    # classic mistake (this LAN's gateway is .254). Check yours on a working
    # host, e.g.:  ip route | awk '/^default/{print $3}'
    [[ -n "$GW" ]] || die "--gw is required with a static --ip. Do NOT guess .1 — check your LAN's real gateway (ip route | awk '/^default/{print \$3}')"
    NET0="name=eth0,bridge=${BRIDGE},gw=${GW},ip=${IP},type=veth"
fi

command -v pct  >/dev/null || die "pct not found — run this on the Proxmox VE host"
command -v pveam >/dev/null || die "pveam not found — run this on the Proxmox VE host"

pct status "$VMID" >/dev/null 2>&1 && die "CT $VMID already exists"

# --- Resolve the Debian 12 template at runtime. Never hardcode the filename:
# the exact name (debian-12-standard_12.X-Y_amd64.tar.zst) changes over time.
TEMPLATE_STORAGE="${TEMPLATE_STORAGE:-local}"
pveam update >/dev/null 2>&1 || echo "warning: 'pveam update' failed; using cached template index" >&2
TMPL="$(pveam available --section system | awk '$2 ~ /^debian-12-standard/ {print $2}' | sort -V | tail -n1)"
[[ -n "$TMPL" ]] || die "no debian-12-standard template found in 'pveam available --section system'"

if ! pveam list "$TEMPLATE_STORAGE" | awk '{print $1}' | grep -qx "${TEMPLATE_STORAGE}:vztmpl/${TMPL}"; then
    echo "template ${TMPL} not on ${TEMPLATE_STORAGE}; downloading..."
    pveam download "$TEMPLATE_STORAGE" "$TMPL"
fi

args=(
    "$VMID" "${TEMPLATE_STORAGE}:vztmpl/${TMPL}"
    --hostname "$CT_HOSTNAME"
    --unprivileged 1
    --ostype debian
    --onboot 1
    --cores "$CORES"
    --memory "$MEMORY"
    --swap "$SWAP"
    --rootfs "${STORAGE}:${DISK_GB}"
    --net0 "$NET0"
)
[[ "$NESTING" == 1 ]] && args+=( --features nesting=1 )

i=0
for spec in ${MPS[@]+"${MPS[@]}"}; do
    hostpath="${spec%%:*}"
    rest="${spec#*:}"
    ctpath="${rest%%:*}"
    ro=""
    [[ "$rest" == *:ro ]] && ro=",ro=1"
    [[ -e "$hostpath" ]] || die "bind-mount source $hostpath does not exist on the host (see common/host-storage.md)"
    args+=( "--mp${i}" "${hostpath},mp=${ctpath}${ro}" )
    i=$((i + 1))
done

echo "creating CT $VMID ($CT_HOSTNAME) from $TMPL ..."
pct create "${args[@]}"

if [[ "$START" == 1 ]]; then
    pct start "$VMID"
    echo "CT $VMID started."
else
    echo "CT $VMID created (not started; --no-start)."
fi
