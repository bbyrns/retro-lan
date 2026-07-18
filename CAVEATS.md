# Caveats — read before deploying

## 1. SMB1/LANMAN is deliberately, unfixably insecure

retro-samba exists to speak to clients that predate modern security:
`server min protocol = NT1`, `lanman auth = yes`, `ntlm auth = yes`. That
re-enables protocols with **no meaningful signing or encryption** and
password hashing (LANMAN) that has been trivially crackable for decades.
This is not a misconfiguration to be hardened later — it is the entire
point of the module, and it cannot be made safe while still serving a
Windows 98 box.

Treat the whole stack accordingly:

- **Strongly recommended: an isolated VLAN / network segment** for the retro
  machines and these CTs, with no route to anything you care about. The
  config's `hosts allow` pin to your subnet is a seatbelt, not isolation.
- Never expose ports 139/445 (or any of this) to the internet or to an
  untrusted LAN. The guest share is writable by design — anyone who can
  reach it can read, plant, or destroy files on that NAS export.
- Assume the retro clients themselves are compromised-by-default (unpatched
  OSes with era-appropriate holes) and place them on the same isolated
  segment.
- The opennap CT's music mount is read-only (`ro=1` bind mount) precisely so
  the sharing side can't be used to modify the library.

## 2. The Wayback proxy depends on archive.org's goodwill

Every page a retro browser loads through waybackproxy is fetched from the
Internet Archive — a donation-funded library, not a CDN for your LAN party.

- **Don't hammer it.** A handful of hobbyist browsers is fine; don't point a
  room full of machines at it for load tests, crawlers, or download rips.
- Keep `QUICK_IMAGES` off (the shipped default): it consolidates all
  archive.org traffic through the one proxy instead of letting every client
  hit the archive directly (and it avoids a nasty Win9x cache trap —
  see the module README).
- Expect slowness and occasional failures; the provision smoke test retries
  and can be skipped (`SKIP_SMOKE_TEST=1`) when the archive is having a day.
- If this project gives you joy, [donate to the Internet Archive](https://archive.org/donate).

## 3. The Napster stack shares *your* library on *your* LAN

The opennap module runs a private server whose one resident client shares
**your own music collection** with **your own machines** on **your own
network**. That is the designed and documented use. What you connect to it,
what you share, and who can reach your LAN are your responsibility under
your local law; this repo takes no position on — and provides no help
with — any other use.

## 4. Smaller sharp edges

- **Era-appropriate C.** opennap-ng, nap, and TekNap are early-2000s
  codebases built with warnings suppressed (`-fcommon`, `-Wno-*`). They are
  memory-unsafe programs from a gentler time; see caveat 1's network-
  isolation advice.
- **Anonymous-write share.** `force user = nobody` + guest access means no
  audit trail of who wrote what. Snapshots/backups of the NAS export are
  your undo button.
- **opennap state is RAM-first.** User registrations only hit disk on
  SIGTERM (`systemctl stop/restart`). A crash or `kill -9` silently loses
  accounts registered since the last clean stop (details and other gotchas
  in [opennap/README.md](opennap/README.md)).
- **No POST, no HTTPS through the proxy.** waybackproxy implements GET
  only — era forms won't submit, and nothing tunnels TLS (retro browsers
  couldn't use modern TLS anyway).
