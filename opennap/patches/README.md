# Patches — and one fix that is a configure flag

Applied by `provision.sh` (`patch -p1` from each source root):

- `opennap-ng-0.49.1-version-check.patch` — remove the `ISUSER` guard in the
  version_check handler (official 2.0-beta client hangs at "Checking version"
  otherwise). See the module README for the full story.
- `nap-1.5.4-backslash-masquerade.patch` — backslash the masqueraded share
  paths so the official client can save downloads.
- `nap-1.5.4-ncurses-opaque.patch` — behavior-neutral build fix: use
  `mvwin()`/`getmaxy()` instead of poking WINDOW internals, which no longer
  compile against ncurses packages built with opaque curses (e.g. Ubuntu
  24.04's). Harmless on Debian 12's classic headers.
- `teknap-1.3g-build-fixes.patch` — optional, not used by provision.sh;
  modern-toolchain fixes for the reference build's TekNap experiments
  (token-paste macro, tparm extern, two un-statics, and a broken
  `__GNUC_MINOR__` version check that breaks linking against glibc ≥ 2.38).
  Runtime note: TekNap has a real startup buffer overflow that glibc's
  `_FORTIFY_SOURCE` turns into an abort. Debian's gcc doesn't enable fortify
  by default, so Debian-built TekNap runs (verified: connects, logs in, and
  auto-registers against the patched server); on distros that enable it by
  default (e.g. Ubuntu), build with `make CC='gcc -U_FORTIFY_SOURCE'`.

**Not a patch:** disabling `USE_INVALID_CLIENTS` (the client-string ban list
that rejects nap itself) is done with upstream's own
`./configure --disable-invalid-clients` flag. The reference build achieved
the identical result by commenting the `#define` out of the generated
`src/config.h` after configure — which is why it never showed up as a source
diff in the extraction. The configure flag is the reproducible form.
