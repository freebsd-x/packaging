#!/usr/bin/env python3
"""In a bhyve guest over VNC. HOST:PORT TEXT: type a line, then Enter.
-f HOST:PORT: fill in the pages of a computer's first start (screen 1280x800): Sam, "trythis8"."""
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


first = sys.argv[1] == "-f"
if first:
    del sys.argv[1]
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


def keys(text):
    for key in [0xFF09 if c == "\t" else 0xFF0D if c == "\n" else ord(c) for c in text]:
        for down in (1, 0):
            s.sendall(struct.pack(">BBHI", 4, down, 0, key))
            time.sleep(0.08)


def press_next():                    # (the button at the bottom right of the pages' column)
    for buttons in (0, 1, 0):
        s.sendall(struct.pack(">BBHH", 5, buttons, 960, 748))
        time.sleep(0.3)
    time.sleep(3)


if first:
    press_next()                     # the language and the keys
    keys("Sam\t\ttrythis8\ttrythis8")
    time.sleep(1)
    press_next()
    press_next()                     # the time zone; then the account is made
    time.sleep(10)
    press_next()                     # "Sign in": the sign-in screen comes
    time.sleep(12)
else:
    keys(sys.argv[2] + "\n")
time.sleep(0.5)
