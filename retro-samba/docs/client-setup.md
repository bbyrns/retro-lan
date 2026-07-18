# Client setup: retro Windows → retro-samba

The server is `RETRO` (NetBIOS name) at your `SAMBA_IP` — 172.16.1.210 in the
examples below. Share: `\\RETRO\retro`, guest access, no credentials needed.

## Windows 98 / 98SE (and 95, same dialogs)

1. **Control Panel → Network**. You need these components:
   - *Client for Microsoft Networks*
   - your NIC's adapter
   - *TCP/IP* bound to that adapter
   (NetBEUI/IPX are unnecessary for this stack; TCP/IP alone is enough.)
2. **TCP/IP → Properties**:
   - *IP Address*: DHCP is fine if your LAN has it, static also fine.
   - *WINS Configuration*: **Enable WINS Resolution**, WINS server =
     `172.16.1.210` (this CT — it runs the WINS service). This gives clients
     point-to-point name lookup instead of relying on broadcasts, and makes
     browsing far more reliable across anything but the flattest networks.
3. **Identification tab**: workgroup must be `WORKGROUP` (matching the
   server's `workgroup =` setting) or browsing will look empty even when
   everything works.
4. Reboot (it's Win9x — it will insist anyway).
5. **Log in to Windows when prompted.** On 9x, pressing Esc/Cancel at the
   login box skips network initialization entirely — shares will be
   unreachable and nothing will say why. Any username with a blank password
   is fine for this guest-only server.

### Windows 3.11 (WfW)

Install the **TCP/IP-32 (Wolverine)** add-on, enable it in Network Setup, and
set the WINS server the same way. Browsing is flakier on 3.11; connecting
directly (`File Manager → Disk → Connect Network Drive`, path
`\\RETRO\RETRO`) is the dependable route.

### Windows 2000

Usually zero-config: TCP/IP + default settings find the share via broadcast
or WINS. Point its WINS entry at `172.16.1.210` too if it lives on another
subnet. Note that launching programs directly off the share depends on the
server's `acl allow execute always = yes` (see the module README).

## The diagnostic ladder

Work bottom-up; each rung isolates one layer. Run these in a DOS box:

```bat
REM 1. IP connectivity — cabling, addressing, subnet
ping 172.16.1.210

REM 2. SMB by IP — skips ALL name resolution; tests protocol + share + auth
net use x: \\172.16.1.210\retro

REM 3. SMB by name — adds NetBIOS/WINS resolution to the mix
net use y: \\RETRO\retro

REM 4. Browsing — Network Neighborhood
```

Interpretation:

- **1 fails** → network problem, nothing SMB-related. Fix first.
- **1 ok, 2 fails** → protocol/auth mismatch (server missing `NT1`/`lanman auth`?)
  or share config. Check `testparm` output and smbd logs on the server.
- **2 ok, 3 fails** → name resolution: WINS entry missing/wrong on the client,
  or `nmbd` not running on the server.
- **3 ok, 4 empty** → browse-master trouble. Give it time (a fresh election
  plus list propagation can take 10–15 minutes) and check for a contested
  election: repeated `WORKGROUP<1d>` queries with multiple responders in the
  server's nmbd logs every ~5 minutes means another box is fighting for the
  role — see "Browse master" in the module README for the countermeasure.

## Win98 caches failed connections (read before "it's still broken")

Windows 98 remembers a failed connection to a server — bad password attempt,
server was down, config mid-fix — and keeps failing *from cache* even after
the server side is fixed. You can fix the server, retry, still get the same
error, and wrongly conclude the fix didn't work.

Before drawing any conclusion after a server-side change, on the client:

1. Retry once with a **blank password** if a password prompt appears
   (guest server accepts it), and
2. Drop all cached connections:

   ```bat
   net use * /delete
   ```

3. If it still fails, **reboot the client**, then re-run the ladder from
   rung 2.

Only after a clean-slate retry counts as evidence that the server is at
fault.
