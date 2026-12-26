# the interop WebSocket (RFC 6455): the frames both ends of it speak, and a client that
# prints ok once an upstream behind hedge has echoed what it was sent and closed, over a
# connection of its own or, with --h2, over a stream of HTTP/2 (RFC 8441)
#
# usage: websocket.py [--h2] <port> <host> <path> [root certificate]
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


# opens a WebSocket by an HTTP/1.1 upgrade, and returns what reads and writes its bytes
def upgrade(raw, host, path):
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
    return stream


# the one stream of an HTTP/2 connection, opened by an extended CONNECT
class Stream:
    DATA, HEADERS, RESET, SETTINGS, PING, GOAWAY, WINDOW = 0, 1, 3, 4, 6, 7, 8

    def __init__(self, raw, host, path):
        self.wire = raw.makefile("rwb")
        self.got, self.ended, self.head, self.offered = b"", False, None, False
        # what may be sent on the connection and on the stream
        self.room, self.initial = [65535, 65535], 65535
        self.wire.write(b"PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n")
        self.frame(self.SETTINGS, 0, 0, b"")
        while not self.offered:
            self.turn()
        fields = [(":method", "CONNECT"), (":protocol", "websocket"), (":path", path),
                  (":scheme", "https" if isinstance(raw, ssl.SSLSocket) else "http"),
                  (":authority", host), ("sec-websocket-version", "13")]
        # literals that no table keeps
        self.frame(self.HEADERS, 4, 1, b"".join(
            bytes([0, len(name)]) + name.encode() + bytes([len(value)]) + value.encode()
            for name, value in fields))
        while self.head is None:
            self.turn()
        assert self.head[0] == 0x88, "not answered 200"

    def frame(self, kind, flags, stream, data):
        self.wire.write(struct.pack("!I", len(data))[1:] + struct.pack("!BBI", kind, flags, stream)
                        + data)
        self.wire.flush()

    def turn(self):
        length = int.from_bytes(self.wire.read(3), "big")
        kind, flags, stream = struct.unpack("!BBI", self.wire.read(6))
        data = self.wire.read(length)
        assert kind not in (self.RESET, self.GOAWAY), f"broken off: {data.hex()}"
        if kind == self.SETTINGS and not flags & 1:
            for name, value in struct.iter_unpack("!HI", data):
                if name == 4:
                    self.room[1] += value - self.initial
                    self.initial = value
                self.offered |= (name, value) == (8, 1)
            assert self.offered, "extended CONNECT is not offered"
            self.frame(self.SETTINGS, 1, 0, b"")
        elif kind == self.PING and not flags & 1:
            self.frame(self.PING, 1, 0, data)
        elif kind == self.WINDOW:
            self.room[min(stream, 1)] += struct.unpack("!I", data)[0]
        elif kind == self.HEADERS:
            self.head = data
        elif kind == self.DATA and data:
            self.got += data
            for owed in (0, 1):
                self.frame(self.WINDOW, 0, owed, struct.pack("!I", length))
        self.ended |= stream == 1 and kind in (self.DATA, self.HEADERS) and bool(flags & 1)

    def read(self, count):
        while len(self.got) < count and not self.ended:
            self.turn()
        taken, self.got = self.got[:count], self.got[count:]
        return taken

    def write(self, data):
        while data:
            size = min(len(data), 16384, *self.room)
            if size <= 0:
                self.turn()
                continue
            self.frame(self.DATA, 0, 1, data[:size])
            self.room = [room - size for room in self.room]
            data = data[size:]

    def flush(self):
        self.wire.flush()


def main(*arguments):
    streamed = arguments[0] == "--h2"
    port, host, path, *root = arguments[streamed:]
    raw = socket.create_connection(("127.0.0.1", int(port)), 10)
    if root:
        context = ssl.create_default_context(cafile=root[0])
        context.set_alpn_protocols(["h2" if streamed else "http/1.1"])
        raw = context.wrap_socket(raw, server_hostname=host)
    stream = (Stream if streamed else upgrade)(raw, host, path)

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
