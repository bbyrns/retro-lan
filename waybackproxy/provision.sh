#!/usr/bin/env bash
#
# provision.sh — waybackproxy (HTTP time machine for period-correct browsing)
#
# Idempotent. Run as root INSIDE the freshly created CT, with this service
# directory available (see README.md for the pct push one-liner).
#
# Clones upstream richardg867/WaybackProxy (GPLv3) at a pinned base commit,
# applies the local patches (paramstrip query-parameter fallbacks), sets up a
# venv (Debian 12 is PEP 668 externally-managed — system pip refuses to
# install; the venv is mandatory, not a preference), deploys the config, and
# smoke-tests an actual proxied request.
#
# Environment overrides:
#   SKIP_SMOKE_TEST=1   skip the final curl-through-the-proxy check

set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "ERROR: $*" >&2; exit 1; }

UPSTREAM_REPO="https://github.com/richardg867/WaybackProxy.git"
# Upstream commit the patches were generated against (see patches/BASE-COMMIT.txt).
BASE_COMMIT="b2aae73829b647d7cd09875af6e35ee20e9e9269"
INSTALL_DIR="/opt/waybackproxy"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq git python3 python3-venv curl

# --- source: clone at the pinned base, apply patches once -------------------
if [[ ! -d "$INSTALL_DIR/.git" ]]; then
    git clone "$UPSTREAM_REPO" "$INSTALL_DIR"
fi
cd "$INSTALL_DIR"
git rev-parse --verify -q "$BASE_COMMIT" >/dev/null \
    || die "base commit $BASE_COMMIT not found in upstream clone — see patches/BASE-COMMIT.txt"

if ! grep -q paramstrip waybackproxy.py; then
    git checkout -q "$BASE_COMMIT"
    git -c user.name=provision -c user.email=provision@localhost am "$HERE"/patches/00*.patch \
        || die "patch application failed (git am); resolve or update patches/"
fi

# --- venv (mandatory on Debian 12: PEP 668 externally-managed environment) --
if [[ ! -x venv/bin/python3 ]]; then
    python3 -m venv venv
fi
venv/bin/pip install -q -r requirements.txt

# --- config (deployment values live in config/, not in the git history) -----
install -m 644 "$HERE/config/config.json"    "$INSTALL_DIR/config.json"
install -m 644 "$HERE/config/paramstrip.txt" "$INSTALL_DIR/paramstrip.txt"
install -m 644 "$HERE/config/whitelist.txt"  "$INSTALL_DIR/whitelist.txt"

# --- service ----------------------------------------------------------------
install -m 644 "$HERE/systemd/waybackproxy.service" /etc/systemd/system/waybackproxy.service
systemctl daemon-reload
systemctl enable waybackproxy >/dev/null
systemctl restart waybackproxy

systemctl is-active --quiet waybackproxy \
    || { journalctl -u waybackproxy -n 20 --no-pager >&2 || true; die "waybackproxy.service failed to start"; }

# --- smoke test: fetch a real page through the proxy ------------------------
if [[ "${SKIP_SMOKE_TEST:-0}" != 1 ]]; then
    echo "smoke test: curl -x http://localhost:8888 http://www.yahoo.com/ ..."
    ok=0
    for _ in 1 2 3; do
        if body="$(curl -sf -m 30 -x http://localhost:8888 http://www.yahoo.com/ 2>/dev/null | head -c 400)" \
           && [[ -n "$body" ]]; then
            ok=1; break
        fi
        sleep 3
    done
    [[ "$ok" == 1 ]] || die "smoke test failed after 3 attempts: proxy is up but no page came back.
Likely archive.org unreachable/rate-limited from this network. Re-run later or set SKIP_SMOKE_TEST=1."
    echo "$body" | head -5
    echo "smoke test OK"
fi

echo "waybackproxy provisioned: listening on :8888 (journalctl -fu waybackproxy to watch requests)"
