# License notes

**Short version:** everything original to this repo — provisioning scripts,
systemd units, configs, `metaserver.py`, `napswap.py`, and all documentation —
is **MIT** (see [LICENSE](LICENSE)). The files under `*/patches/` modify other
people's programs and carry those programs' licenses instead. The repo
distributes **no third-party source trees and no binaries**: every third-party
program is downloaded from its canonical home and built from pristine source
at provision time, with the patches applied locally by you.

## Why MIT works here (no copyleft contamination)

The GPL's obligations attach to *distributing* covered works or derivatives of
them. This repo's original content — shell scripts that orchestrate
`wget`/`git clone`/`configure`/`make`, standalone Python services that speak a
network protocol, config files, docs — links against nothing, embeds nothing,
and includes no third-party source, so none of it is a derivative work of the
GPL'd programs it installs. (This is the same reason a distro's packaging
scripts don't inherit the license of what they package.) Nothing forces the
repo as a whole to be GPL, and MIT keeps the original parts maximally
reusable.

The only files with third-party code in them are the patches, which quote
small context fragments of the programs they modify. They are marked as
license exceptions below rather than relicensed.

## Per-component status (verified from the actual sources, 2026-07-18)

| Component | Where it comes from | License (verified) | What this repo ships |
|---|---|---|---|
| opennap-ng 0.49.1 | SourceForge tarball, md5-pinned | **GPLv2** (`COPYING` in the tarball) | `opennap/patches/opennap-ng-0.49.1-version-check.patch` |
| nap 1.5.4 | archive.debian.org orig tarball, md5-pinned | **Not GPL** — custom permissive license, © 2000 Kevin Sullivan (zlib-style: free use/modification/redistribution; altered versions must be marked; credit must appear in docs; notice must be preserved) | `opennap/patches/nap-1.5.4-backslash-masquerade.patch`, `nap-1.5.4-ncurses-opaque.patch` |
| TekNap 1.3g | tarball (optional, not used by provision.sh) | **BSD-3-clause-style**, © 2000 Colten Edwards / portions © Jeremy Nelson | `opennap/patches/teknap-1.3g-build-fixes.patch` |
| WaybackProxy | `git clone` of richardg867/WaybackProxy at a pinned commit | **GPLv3** (`LICENSE` in the repo) | `waybackproxy/patches/0001-*.patch`, `0002-*.patch` |
| Samba, Python, Debian packages | Debian 12 apt | various (GPL et al.) | nothing — installed via apt, configured only |

Note the correction to a common assumption: **nap is not GPL.** Its license is
its own permissive text (see `COPYING` in `nap_1.5.4.orig.tar.gz`). That
changes nothing about the distribution approach here — it freely permits
redistribution of alterations — but its clause 1/2 credit requirements are why
this file and the module README name nap and its author explicitly. Consider
this the required credit: **nap is by Kevin Sullivan; the patched builds
produced by `opennap/provision.sh` are altered versions, not the original.**

## Why patches + build-from-source is the clean approach

- **No binaries are distributed**, so GPLv2 §3 / GPLv3 §6 "corresponding
  source" obligations for conveyed object code never arise. Users compile on
  their own machines from upstream-pristine, checksum-verified sources.
- **Patch files are the customary and safest form** for shipping modifications
  to copyleft code: each patch is plainly a modification *of* the named
  upstream work and is offered under that work's own license, satisfying
  GPLv2/GPLv3 for the opennap-ng and WaybackProxy patches and the
  "altered versions must be plainly marked" terms for nap and TekNap.
- **Pinned commits / md5-pinned tarballs** keep the patches applying to
  exactly the sources they were written against.

## Exceptions to the MIT grant (patch files)

- `opennap/patches/opennap-ng-0.49.1-version-check.patch` — GPLv2 (or later),
  as a modification of opennap-ng.
- `opennap/patches/nap-1.5.4-backslash-masquerade.patch`,
  `opennap/patches/nap-1.5.4-ncurses-opaque.patch` — under nap's license
  terms, as modifications of nap.
- `opennap/patches/teknap-1.3g-build-fixes.patch` — under TekNap's
  BSD-style terms, as a modification of TekNap.
- `waybackproxy/patches/0001-*.patch`, `0002-*.patch` — GPLv3, as
  modifications of WaybackProxy.

If a patch is ever merged upstream, it simply lives under that project's
license there, and gets dropped here.
