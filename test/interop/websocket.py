# the interop WebSocket (RFC 6455): the frames both ends of it speak, and a client that
# prints ok once an upstream behind hedge has echoed what it was sent and closed
#
# usage: websocket.py <port> <host> <path> [root certificate]
import base64
import hashlib
import os
import socket
import ssl
import struct
import sys

TEXT, BINARY, CLOSE, PING, PONG = 1, 2, 8, 9, 10


def accept(key):
    guid = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
    return base64.b64encode(hashlib.sha1((key + guid).encode()).digest()).decode()


def send(out, kind, data, masked):
    head = bytes([0x80 | kind])
    flag = 0x80 if masked else 0
    if len(data) < 126:
        head += bytes([flag | len(data)])
    elif len(data) < 65536:
        head += bytes([flag | 126]) + struct.pack("!H", len(data))
    else:
        head += bytes([flag | 127]) + struct.pack("!Q", len(data))
    if masked:
        mask = os.urandom(4)
        head += mask
        data = bytes(b ^ mask[i % 4] for i, b in enumerate(data))
    out.write(head + data)
    out.flush()


def receive(source):
    kind, length = source.read(2)
    masked, length = length & 0x80, length & 0x7F
    if length == 126:
        length = struct.unpack("!H", source.read(2))[0]
    elif length == 127:
        length = struct.unpack("!Q", source.read(8))[0]
    mask = source.read(4) if masked else bytes(4)
    data = source.read(length)
    return kind & 15, bytes(b ^ mask[i % 4] for i, b in enumerate(data))


# the upstream's side: speaks first, answers pings, and echoes until it is asked to close
def echo(source, out):
    send(out, TEXT, b"hello", False)
    while True:
        kind, data = receive(source)
        send(out, PONG if kind == PING else kind, data, False)
        if kind == CLOSE:
            return


def main(port, host, path, root=None):
    raw = socket.create_connection(("127.0.0.1", int(port)), 10)
    if root:
        raw = ssl.create_default_context(cafile=root).wrap_socket(raw, server_hostname=host)
    stream = raw.makefile("rwb")
    key = base64.b64encode(os.urandom(16)).decode()
    stream.write((f"GET {path} HTTP/1.1\r\nHost: {host}\r\nConnection: Upgrade\r\n"
                  "Upgrade: websocket\r\nSec-WebSocket-Version: 13\r\n"
                  f"Sec-WebSocket-Key: {key}\r\n\r\n").encode())
    stream.flush()
    head = []
    while line := stream.readline().strip():
        head.append(line.decode().lower())
    assert head[0].startswith("http/1.1 101 "), head[0]
    assert f"sec-websocket-accept: {accept(key)}".lower() in head, "wrong accept"

    assert receive(stream) == (TEXT, b"hello"), "nothing said first"
    for kind, data in [(TEXT, b"short"), (BINARY, os.urandom(300)), (BINARY, os.urandom(100000))]:
        send(stream, kind, data, True)
        assert receive(stream) == (kind, data), f"{len(data)} bytes came back changed"
    send(stream, PING, b"there?", True)
    assert receive(stream) == (PONG, b"there?"), "no pong"
    send(stream, CLOSE, struct.pack("!H", 1000), True)
    assert receive(stream) == (CLOSE, struct.pack("!H", 1000)), "no close"
    assert stream.read(1) == b"", "no end"
    print("ok")


if __name__ == "__main__":
    main(*sys.argv[1:])
