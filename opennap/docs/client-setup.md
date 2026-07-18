# Client setup: Napster clients → the opennap CT

Server CT: `OPENNAP_IP` — 172.16.1.211 in the examples. Ports that matter:

| Port | Who connects | What it is |
|---|---|---|
| 8875 | nap, WinMX, TekNap, Napigator-style tools | metaserver → answers `172.16.1.211:8888` |
| 8876 | official Napster 2.0 betas (hardcoded) | metaserver → answers `172.16.1.211:8890` |
| 8888 | anything that can take a direct server address | the opennap server itself |
| 8890 | official client only (sent there by 8876) | napswap byte-order proxy → 8888 |
| 6699+ | peers, both directions | client↔client transfer data connections |

## Official Napster 2.0b10.3 on Windows 98

The client finds its metaserver by **resolving a hostname** — it must
resolve to the CT. No DNS server on the LAN knows `napster.com`, so use the
HOSTS file:

1. Open a DOS box and edit `C:\WINDOWS\HOSTS` (note: no extension):

   ```text
   172.16.1.211    server.napster.com
   ```

2. **The `.txt` trap:** if you use Notepad it silently saves
   `HOSTS.txt`, which Windows ignores, and nothing works with no error
   message. Save with quotes ("HOSTS") or use `edit` in the DOS box; verify
   with `dir C:\WINDOWS\HOSTS*` — the entry must show `HOSTS`, not
   `HOSTS TXT` / `HOSTS.txt`.
3. Install and start the client. It resolves the name, hits port **8876**,
   gets pointed at napswap (`:8890`), and logs in. Any nick/password works —
   the server auto-registers it (first login *sets* that nick's password;
   don't lose it).
4. The client's home pane is an embedded IE window pointed at napster.com —
   it renders only if IE's proxy is set to the
   [waybackproxy](../../waybackproxy/) CT (Tools → Internet Options →
   Connections → LAN Settings in IE affects the embedded pane too).

## WinMX / nap / TekNap-style clients

Two equally good options:

- **Metaserver:** point the client's server/network config at
  `172.16.1.211:8875`; it will be handed the real server address.
- **Direct:** give it `172.16.1.211:8888` as an OpenNap-type server
  (WinMX: Networks → OpenNap → Add, host `172.16.1.211`, port `8888`).

No HOSTS entry needed — these clients accept IPs directly. The Linux `nap`
client needs `servers=172.16.1.211:8888` **and** `nometa=1` together in
`~/.nap/napconf` (see the module README for why).

## Verification walkthrough

Work through these in order on a fresh client; each step proves a layer.

1. **Connect.** Client reports logged in; server MOTD appears (console
   clients show it directly, the official client shows the connection state
   in its status bar). Failure here → HOSTS/.txt trap (official), wrong
   port, or — if it worked before — opennap's silent IP ban: `systemctl
   restart opennap` on the CT and retry.
2. **Search.** Search for any artist you know is in the music library.
   Results should list files offered by nick **`library`**, paths shown as
   `\1\<file>` or `/1/<file>` — that's nap's path masquerade, not
   corruption. Zero results while the library nick is online → check the
   `no_share_level` gotcha (did someone promote `library` to Elite?) and
   that the music mount is present in the CT (`ls /mnt/nas/VINTAGE-MUZAK`).
3. **Chat.** Join a channel (`/join #Mainroom` on console clients; channel
   list in the official client) and say something from two clients —
   confirms bidirectional non-transfer traffic through napswap for the
   official client.
4. **Download.** Pick a search result from `library` and download it.
   Transfer runs on a 6699-range data connection directly to the CT.
5. **Confirm the save.** The file must land in the client's save directory
   with a sane name and open/play correctly. This step specifically
   exercises the backslash-masquerade patch: an *unpatched* server-side nap
   advertises `/1/...` paths, the official client builds `c:\MUSIC\/1/...`,
   and the save fails after the transfer — so a download that *completes
   and saves* proves the patched client is doing its job.

A second retro box repeating steps 1–5 also proves client↔client transfers
(download something the first box shares).
