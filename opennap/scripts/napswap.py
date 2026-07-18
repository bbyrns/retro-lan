#!/usr/bin/env python3
"""
napswap — byte-order adapter for the official Napster client (2.0 betas).

The official client frames protocol messages with BIG-endian header shorts;
opennap-ng (and nap/WinMX) use LITTLE-endian. This proxy sits on PROXY_PORT,
forwards to the real server on SERVER_ADDR, and swaps the two 16-bit header
fields (length, type) in BOTH directions. Payload bytes pass through
untouched (they're text; endian-neutral).

Framing assumption (verify once against doc/napster-protocol.txt):
every message is exactly  <len:2><type:2><payload:len bytes> .

Point only the official client here — via the metaserver's 8876 listener
replying with this proxy's port. Everything else keeps talking to the
server directly.
"""
import socket
import struct
import threading

PROXY_PORT = 8890
SERVER_ADDR = ("127.0.0.1", 8888)


def recv_exact(sock, n):
    """Read exactly n bytes or return None on EOF/reset."""
    buf = b""
    while len(buf) < n:
        try:
            chunk = sock.recv(n - len(buf))
        except OSError:
            return None
        if not chunk:
            return None
        buf += chunk
    return buf


def pump(src, dst, src_order, dst_order, tag):
    """Read framed messages from src (src_order endian headers),
    write to dst with dst_order endian headers."""
    try:
        while True:
            hdr = recv_exact(src, 4)
            if hdr is None:
                break
            length, mtype = struct.unpack(src_order + "HH", hdr)
            payload = b""
            if length:
                payload = recv_exact(src, length)
                if payload is None:
                    break
            # uncomment to trace:
            # print(f"{tag}: type={mtype} len={length} {payload[:60]!r}")
            dst.sendall(struct.pack(dst_order + "HH", length, mtype) + payload)
    except OSError:
        pass
    finally:
        for s in (src, dst):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            s.close()


def handle(client):
    try:
        server = socket.create_connection(SERVER_ADDR, timeout=10)
        server.settimeout(None)
    except OSError:
        client.close()
        return
    # client speaks big-endian ('>'), server speaks little-endian ('<')
    threading.Thread(target=pump, args=(client, server, ">", "<", "c->s"),
                     daemon=True).start()
    threading.Thread(target=pump, args=(server, client, "<", ">", "s->c"),
                     daemon=True).start()


def main():
    ls = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ls.bind(("0.0.0.0", PROXY_PORT))
    ls.listen(5)
    print(f"napswap: listening on {PROXY_PORT}, forwarding to {SERVER_ADDR}")
    while True:
        c, addr = ls.accept()
        c.settimeout(None)
        threading.Thread(target=handle, args=(c,), daemon=True).start()


if __name__ == "__main__":
    main()
