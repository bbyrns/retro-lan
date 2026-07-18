#!/usr/bin/env bash
#
# provision.sh — opennap (opennap-ng server + metaserver + napswap + nap client)
#
# Idempotent. Run as root INSIDE the freshly created CT, with this service
# directory available (see README.md for the pct push one-liner).
#
# Builds from source:
#   opennap-ng 0.49.1 -> /opt/opennap  (--disable-invalid-clients + version-check patch)
#   nap 1.5.4         -> /opt/nap      (backslash-masquerade patch)
# Installs:
#   metaserver.py (:8875/:8876), napswap.py (:8890), nap client config for the
#   "library" sharing user, and four systemd units (all enabled).
#
# Environment overrides (defaults match the reference build):
#   OPENNAP_IP    IP this CT is reachable at (baked into metaserver replies
#                 and the nap client's server list)   [172.16.1.211]
#   MUSIC_DIR     directory the nap client shares     [/mnt/nas/VINTAGE-MUZAK]

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "ERROR: $*" >&2; exit 1; }

OPENNAP_IP="${OPENNAP_IP:-172.16.1.211}"
MUSIC_DIR="${MUSIC_DIR:-/mnt/nas/VINTAGE-MUZAK}"

SRC=/usr/local/src
OPENNAP_NG_URL="https://downloads.sourceforge.net/project/opennap-ng/opennap-ng/0.49.1/opennap-ng-0.49.1-src.tar.gz"
OPENNAP_NG_MD5="c1effb02e286b71ab3c3cfbb90a7e32d"
NAP_URL="http://archive.debian.org/debian/pool/main/n/nap/nap_1.5.4.orig.tar.gz"
NAP_MD5="535dce2c5c554b5ac58f7345a54791d6"

# Early-2000s C on a modern compiler: -fcommon un-breaks the multiply-defined
# tentative definitions gcc>=10 rejects, and the -Wno-* keep ancient K&R-isms
# from being fatal. Taken verbatim from the reference build's config.status.
BUILD_CFLAGS='-O2 -fcommon -Wno-implicit-function-declaration -Wno-implicit-int -Wno-int-conversion -Wno-incompatible-pointer-types'

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq build-essential wget ca-certificates patch tmux python3 zlib1g-dev libncurses-dev

id nap >/dev/null 2>&1 || useradd -m -s /bin/bash nap

fetch() { # fetch <url> <md5> <dest>
    local url="$1" md5="$2" dest="$3"
    if [[ ! -f "$dest" ]]; then
        wget -q -O "$dest" "$url" || die "download failed: $url (find a mirror and place the tarball at $dest)"
    fi
    echo "$md5  $dest" | md5sum -c --quiet - || die "checksum mismatch for $dest (expected md5 $md5)"
}

mkdir -p "$SRC"

# --- opennap-ng 0.49.1 -> /opt/opennap --------------------------------------
if [[ ! -x /opt/opennap/sbin/opennap ]]; then
    fetch "$OPENNAP_NG_URL" "$OPENNAP_NG_MD5" "$SRC/opennap-ng-0.49.1-src.tar.gz"
    rm -rf "$SRC/opennap-ng-0.49.1"
    tar -C "$SRC" -xzf "$SRC/opennap-ng-0.49.1-src.tar.gz"
    cd "$SRC/opennap-ng-0.49.1"
    patch -p1 < "$HERE/patches/opennap-ng-0.49.1-version-check.patch"
    # --disable-invalid-clients: the stock invalid_clients ban list matches
    # "nap*" — it rejects our own sharing client. See patches/README.md.
    ./configure --prefix=/opt/opennap --disable-invalid-clients CFLAGS="$BUILD_CFLAGS"
    make -j"$(nproc)"
    make install
fi

# --- nap 1.5.4 -> /opt/nap --------------------------------------------------
if [[ ! -x /opt/nap/bin/nap ]]; then
    fetch "$NAP_URL" "$NAP_MD5" "$SRC/nap_1.5.4.orig.tar.gz"
    rm -rf "$SRC/nap-1.5.4.orig"
    tar -C "$SRC" -xzf "$SRC/nap_1.5.4.orig.tar.gz"
    cd "$SRC/nap-1.5.4.orig"
    patch -p1 < "$HERE/patches/nap-1.5.4-backslash-masquerade.patch"
    # Behavior-neutral build fix; required where ncurses is built with opaque
    # WINDOW (e.g. Ubuntu 24.04), harmless on Debian 12's classic headers.
    patch -p1 < "$HERE/patches/nap-1.5.4-ncurses-opaque.patch"
    ./configure --prefix=/opt/nap CFLAGS="$BUILD_CFLAGS"
    make -j"$(nproc)"
    make install
fi

# --- opennap server config --------------------------------------------------
# opennap-ng reads EXACTLY ONE config file: opennap-config.txt (a file named
# `config` is silently ignored — see README.md). `make install` put the stock
# sample there; apply our settings by appending an override block, since the
# parser is last-value-wins. The users file is runtime state: auto_register
# is on, so accounts create themselves on first login (see README.md for
# promoting the admin nick to Elite).
CFG=/opt/opennap/share/opennap-ng/opennap-config.txt
[[ -f "$CFG" ]] || die "$CFG missing — did make install run?"
# The sample sets variables this build doesn't have (invalid_clients is
# compiled out) or ships broken (valid_clients with no value); comment them
# so startup logs stay clean.
sed -i -e 's/^invalid_clients /#invalid_clients /' -e 's/^valid_clients[[:space:]]*$/#valid_clients/' "$CFG"
sed -i '/^# === retro-lan overrides ===$/,/^# === end retro-lan overrides ===$/d' "$CFG"
{
    echo "# === retro-lan overrides ==="
    cat "$HERE/config/opennap-ng/opennap-config-overrides.txt"
    echo "# === end retro-lan overrides ==="
} >> "$CFG"
# The tarball's `make install` ships a users db containing a DEFAULT ADMIN
# ACCOUNT — nick "Elite", password "elite" — live on every fresh install.
# Replace it with an empty db; never touch one that already has real accounts.
# (An empty file still needs the :version header: opennap exits at startup if
# the users db is missing or unreadable.)
USERS=/opt/opennap/share/opennap-ng/opennap-users.txt
if [[ ! -f "$USERS" ]] || grep -qx 'Elite elite unknown Elite 0 0 0' "$USERS"; then
    echo ":version 1" > "$USERS"
fi
chmod 600 "$USERS"

chown -R nap:nap /opt/opennap/share/opennap-ng

# --- metaserver + napswap ---------------------------------------------------
# metaserver.py replies with this CT's address; bake in OPENNAP_IP.
sed "s/172\.16\.1\.211/${OPENNAP_IP}/g" "$HERE/scripts/metaserver.py" > /opt/opennap/metaserver.py
install -m 644 "$HERE/scripts/napswap.py" /opt/opennap/napswap.py

# --- nap sharing client (user "library") ------------------------------------
install -d -o nap -g nap /home/nap/.nap /home/nap/downloads /home/nap/downloads/incomplete
if [[ ! -f /home/nap/.nap/napconf ]]; then
    sed -e "s/172\.16\.1\.211/${OPENNAP_IP}/g" \
        -e "s|^upload=.*|upload=${MUSIC_DIR}|" \
        "$HERE/config/napconf" > /home/nap/.nap/napconf
    chown nap:nap /home/nap/.nap/napconf
else
    echo "keeping existing /home/nap/.nap/napconf"
fi

if [[ ! -d "$MUSIC_DIR" ]]; then
    echo "warning: $MUSIC_DIR missing — is the ro mp0 bind mount configured? (common/host-storage.md)" >&2
fi

# --- systemd units ----------------------------------------------------------
for u in opennap napmeta napswap nap-client; do
    install -m 644 "$HERE/systemd/$u.service" "/etc/systemd/system/$u.service"
done
systemctl daemon-reload
# Enable ALL FOUR. (On the reference build opennap.service was accidentally
# left disabled and only survived until the next reboot — don't repeat that.)
systemctl enable opennap napmeta napswap nap-client >/dev/null
systemctl restart opennap napmeta napswap nap-client

for u in opennap napmeta napswap nap-client; do
    systemctl is-active --quiet "$u" || { journalctl -u "$u" -n 15 --no-pager >&2 || true; die "$u.service failed to start"; }
done

echo "opennap provisioned:"
echo "  opennap    :8888 (+:8889 stats)   metaserver :8875 (nap/WinMX) / :8876 (official client)"
echo "  napswap    :8890                  nap client  tmux session 'nap-client', data :6699"
echo
echo "next: register your admin nick (log in once from any client), then promote"
echo "it to Elite — see README.md 'Users, passwords, and the Elite promotion'."
echo "ALWAYS stop the server with systemctl (SIGTERM dumps the user database)."
