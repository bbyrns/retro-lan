#!/usr/bin/env python3
"""
Napster metaserver, retro-lan edition.

  8875 -> replies 172.16.1.211:8888  (real opennap server; nap, tooling)
  8876 -> replies 172.16.1.211:8890  (napswap proxy; official 2.0 beta
                                      client, which speaks big-endian
                                      headers and hits 8876 by default)
"""
import socket
import threading

ANSWERS = {
    8875: b"172.16.1.211:8888\n",
    8876: b"172.16.1.211:8890\n",
}


def serve(port, answer):
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("0.0.0.0", port))
    s.listen(5)
    while True:
        c, _ = s.accept()
        try:
            c.sendall(answer)
        except OSError:
            pass
        finally:
            c.close()


for p, a in ANSWERS.items():
    threading.Thread(target=serve, args=(p, a), daemon=True).start()
threading.Event().wait()
