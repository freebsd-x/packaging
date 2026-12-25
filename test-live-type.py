#!/usr/bin/env python3
"""Type a line, then Enter, in a bhyve guest over VNC: HOST:PORT TEXT"""
import socket
import struct
import sys
import time


def recv(s, n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c:
            raise EOFError
        b += c
    return b


host, port = sys.argv[1].rsplit(":", 1)
s = socket.create_connection((host, int(port)), timeout=10)
recv(s, 12)
s.sendall(b"RFB 003.008\n")
recv(s, recv(s, 1)[0])
s.sendall(b"\x01")
recv(s, 4)
s.sendall(b"\x01")
recv(s, 4 + 16)
recv(s, struct.unpack(">I", recv(s, 4))[0])
for key in [ord(c) for c in sys.argv[2]] + [0xFF0D]:
    for down in (1, 0):
        s.sendall(struct.pack(">BBHI", 4, down, 0, key))
        time.sleep(0.08)
time.sleep(0.5)
