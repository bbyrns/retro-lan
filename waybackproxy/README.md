# waybackproxy

[WaybackProxy](https://github.com/richardg867/WaybackProxy) — an HTTP proxy
that serves the Internet Archive's copy of the web as of a chosen date — with
local patches that make param-heavy sites (specifically the Napster client's
embedded IE browser) work. Point a retro browser's HTTP proxy at this CT on
port **8888** and it's forever 2000-11-09.

The CT uses **DHCP** by default (set `WAYBACK_IP` in `retro-lan.env` for
static). Runs as `nobody` under systemd, Python venv, no storage mounts.

## Distribution mechanism

Upstream is **GPLv3**, so redistribution either way is fine; this repo
prefers the lighter footprint: **clone upstream at a pinned commit + apply
`patches/` at provision time** (no vendored tree). The pin is
`b2aae73829b647d7cd09875af6e35ee20e9e9269` (`patches/BASE-COMMIT.txt`).

Patch status vs upstream, checked 2026-07-18: upstream `master` *is* the
pinned commit — no new upstream commits, and none of the patches below have
been merged upstream. If you bump the pin later, re-check (`git log
<pin>..upstream/master`, `git grep paramstrip upstream/master`) and drop any
patch that has landed.

## The patch set

Two commits (`git am`-able, applied in order by provision.sh):

**`0001-Add-paramstrip.txt-fallback-...`** — three of the four pieces:

1. **Availability-lookup fallback.** When the Wayback availability API is
   queried for a URL with a query string and finds nothing, retry with the
   query string stripped. Crawlers archived `page.asp`, not
   `page.asp?session=...` — without this, param'd URLs 404 even though the
   base page is archived.
2. **404-handler fallback.** When Wayback answers 403/404 and
   `guess_and_send_redirect` fails, a URL with params whose host matches the
   paramstrip list is 302-redirected to the stripped URL (logged `[r] [q]`).
3. **`paramstrip.txt` + `should_strip_params()`.** Glob patterns
   (`fnmatch`), one per line — `*.napster.com` matches subdomains and, via
   the same expansion trick as upstream's whitelist, the bare domain;
   `domain/path*` entries match host+path. Stripping is **opt-in per site**
   because plenty of archived URLs legitimately need their params
   (message boards, image scripts, redirect gateways).

**`0002-Apply-paramstrip-fallback-to-the-date-tolerance-...`** — the fourth:

4. **Same fallback in the DATE_TOLERANCE rejection path.** This is the one
   that makes the Napster client's embedded browser actually work: the
   client requests `home.html?02b103` (a version tag), whose only exact-URL
   capture is months outside tolerance, so the request died with a 412
   *before* the 404-path fallback could ever fire. With the patch, the
   tolerance rejection strips the params and lands on the intact,
   in-tolerance `home.html` snapshot. Without it the browser pane shows
   tolerance errors or wrong-era pages.

## config.json

JSON allows no comments, so they live here:

| Key | Value | Why |
|---|---|---|
| `DATE` | `20001109` | Target snapshot date (YYYYMMDD). This build's Napster-era pick. Changeable live via the settings page (below). |
| `DATE_TOLERANCE` | `365` | Days of drift allowed for assets around `DATE`. |
| `GEOCITIES_FIX` | `true` | Rewrites dead GeoCities URLs to the oocities.org mirror. |
| `QUICK_IMAGES` | **`false`** | See below — off on purpose. |
| `WAYBACK_API` | `true` | Use the availability API to find nearest snapshots (patch 1 hooks in here). |
| `SETTINGS_PAGE` | `true` | Browse to `http://web.archive.org` *through the proxy* from any client to change the date live. |
| `HOST`/`LISTEN_PORT` | `""` / `8888` | Bind everywhere on 8888. |

### Why QUICK_IMAGES is off, twice over

`QUICK_IMAGES` rewrites image URLs so clients fetch
`web.archive.org/web/<DATE>im_/...` **directly** instead of through the
proxy. Two separate reasons to keep it off here:

1. **It pins the era into the client's cache.** Those URLs have the snapshot
   date baked in, and IE caches them system-wide. Change the proxy date
   later and the client keeps showing the old era from cache. Worse, on
   Win9x that cache (`Content.IE5` + `index.dat`) **survives the "Delete
   Files" button** — truly clearing it means booting to DOS mode and
   `deltree` on `TEMPOR~1`. Off = every fetch goes through the proxy, so a
   date change takes effect immediately.
2. **Direct hits don't work well anyway.** Clients hammering archive.org
   directly can trip its rate limits, and modern archive.org wants HTTPS,
   which retro boxes can't negotiate. Proxied fetches keep archive.org
   traffic consolidated (and cacheable) in one place.

## Deploy

On the PVE host, from the repo root (after setting up `retro-lan.env`):

```sh
source retro-lan.env
./common/create-ct.sh \
    --vmid "$WAYBACK_VMID" --hostname "$WAYBACK_HOSTNAME" \
    --ip dhcp \
    --cores 1 --memory 256 --swap 0 --disk-gb 2 --nesting

tar czf /tmp/waybackproxy.tgz -C waybackproxy .
pct push "$WAYBACK_VMID" /tmp/waybackproxy.tgz /root/waybackproxy.tgz
pct exec "$WAYBACK_VMID" -- bash -c \
    'mkdir -p /root/waybackproxy && tar xzf /root/waybackproxy.tgz -C /root/waybackproxy && bash /root/waybackproxy/provision.sh'
```

(Static IP: replace `--ip dhcp` with `--ip "$WAYBACK_IP/$LAN_CIDR_BITS" --gw "$LAN_GATEWAY"`.)

`provision.sh` installs deps, clones at the pin, `git am`s the patches,
builds the venv (mandatory on Debian 12 — PEP 668 marks the system Python
externally-managed), deploys config + `paramstrip.txt` + `whitelist.txt`,
installs the unit, and gates on a real proxied request:

```sh
curl -x http://localhost:8888 http://www.yahoo.com/ | head
```

(Retried 3×; `SKIP_SMOKE_TEST=1` to skip, e.g. when archive.org is flaky.)

Re-running provision.sh is safe (clone/patch/venv steps are guarded), with
one converge-by-design effect: it re-installs `config/config.json`, so a
`DATE` changed live via the settings page reverts to the repo value.

## Client setup

**IE on Win9x/2000:** Tools → Internet Options → Connections → LAN Settings →
check *Use a proxy server*, address = this CT's IP, port = `8888`. (IE3/4:
View → Internet Options → Connection.) That's the whole setup:

- **DNS is irrelevant in proxy mode.** The client sends the full URL to the
  proxy and never resolves names itself — retro boxes need no DNS config,
  and dead domains resolve "fine" because they never resolve at all.
- **Only GET is implemented.** No POST (forms won't submit), no CONNECT (no
  HTTPS tunneling — which retro-era browsers couldn't use meaningfully
  anyway). Browsing, images, downloads all work.

## Reading the log

`journalctl -fu waybackproxy`. Markers:

| Marker | Meaning |
|---|---|
| `[>]` | Request being fetched from the archive (`[>] [byp]` = whitelist bypass to the live web, `[>] [QI]` = quick-images direct URL) |
| `[r]` | Redirect sent to the client (`[r] [g]` = GeoCities fix, **`[r] [q]` = param-strip fallback**) |
| `[!]` | Trouble: availability API failure, upstream 4xx/5xx, or a `...is outside the configured tolerance...` rejection |
| `[f]` / `[-]` | Date fix-up on an asset / startup lines |

**Worked example — a healthy param strip** (the Napster client opening its
browser pane):

```text
[>] http://home.napster.com/home.html?02b103
[!] 20011025120000 is outside the configured tolerance of 365 days
[r] [q] http://home.napster.com/home.html
[>] http://home.napster.com/home.html
```

Line 1: exact URL requested; its only capture is Oct 2001. Line 2: that's
outside tolerance of 2000-11-09 — patch 4's territory. Line 3: host matches
`*.napster.com` in paramstrip.txt, so instead of a 412 error page the client
gets a 302 to the stripped URL. Line 4: the client re-requests the base
page, which has an in-tolerance snapshot, and renders it. If you see the
`[!]` line but *no* `[r] [q]` after it, the host isn't matching
paramstrip.txt — check the pattern.

## Files

- `config/config.json` — deployment config (documented above)
- `config/paramstrip.txt` — opt-in site list for query-param stripping
- `config/whitelist.txt` — sites passed through to the live web (FrogFind, 68k.news, …)
- `patches/` — the two commits vs the pinned upstream base, `git am`-able
- `systemd/waybackproxy.service` — runs the venv python as `nobody`
- `provision.sh` — idempotent in-CT setup + smoke test
