# the interop upstream: serves a directory, and answers a request that carries a
# body with that body, however it was framed. /framing answers how a request
# without one was framed, /refuse answers with the body unread and closes,
# /slow reads nothing for two seconds, anything below /target/ answers the target and
# the x-kept field it was asked with, and /head/<count>/<size> answers with that many
# fields of that many bytes. /events sends three events half a second apart, /cut ends
# its connection in the middle of a body, anything below /stored/ is text that may be
# cached, and /socket is a WebSocket that echoes
import functools
import sys
import time
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

import websocket


class Handler(SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def body(self):
        if "transfer-encoding" not in self.headers:
            return self.rfile.read(int(self.headers["content-length"]))
        pieces = []
        while size := int(self.rfile.readline(), 16):
            pieces.append(self.rfile.read(size))
            self.rfile.readline()
        self.rfile.readline()
        return b"".join(pieces)

    def do_GET(self):
        if self.path.endswith("/socket"):
            return self.socket()
        if "/head/" in self.path:
            count, size = map(int, self.path.split("/")[-2:])
            return self.answer(b"ok", fields={f"x-part-{i}": "v" * size for i in range(count)})
        if self.path.endswith("/events"):
            return self.stream([f"data: event {i}\n\n".encode() for i in range(3)], 0.5)
        if self.path.endswith("/cut"):
            self.close_connection = True
            return self.stream([b"cut short " * 5000], 0, ends=False)
        if self.path.startswith("/stored/"):
            return self.answer(b"kept as it is " * 5000,
                               fields={"content-type": "text/plain", "etag": '"kept"',
                                       "cache-control": "max-age=60"})
        if not self.path.endswith("/framing"):
            return super().do_GET()
        framed = [n for n in ("transfer-encoding", "content-length") if n in self.headers]
        self.answer((",".join(framed) or "none").encode())

    def socket(self):
        if self.headers["upgrade"] != "websocket":
            return self.answer(b"not asked for a WebSocket", 426)
        self.close_connection = True
        self.send_response(101)
        self.send_header("upgrade", "websocket")
        self.send_header("connection", "Upgrade")
        self.send_header("sec-websocket-accept",
                         websocket.accept(self.headers["sec-websocket-key"]))
        self.end_headers()
        websocket.echo(self.rfile, self.wfile)

    def do_POST(self):
        if "/target/" in self.path or "x-kept" in self.headers:
            self.body()
            return self.answer(f"{self.path} {self.headers['x-kept']}".encode())
        if self.path.endswith("/refuse"):
            self.close_connection = True
            return self.answer(b"refused", 413)
        if self.path.endswith("/slow"):
            time.sleep(2)
            return self.answer(str(len(self.body())).encode())
        self.answer(self.body())

    def stream(self, pieces, apart, ends=True):
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("transfer-encoding", "chunked")
        self.end_headers()
        for piece in pieces:
            self.wfile.write(f"{len(piece):x}\r\n".encode() + piece + b"\r\n")
            self.wfile.flush()
            time.sleep(apart)
        if ends:
            self.wfile.write(b"0\r\n\r\n")

    def answer(self, body, status=200, fields={}):
        self.send_response(status)
        for name, value in fields.items():
            self.send_header(name, value)
        self.send_header("content-length", str(len(body)))
        # one that closes unannounced may do so as hedge sends the next request on it
        if self.close_connection:
            self.send_header("connection", "close")
        self.end_headers()
        self.wfile.write(body)

    do_PUT = do_POST


# the default of 5 has the kernel reset connections that come at the same time
ThreadingHTTPServer.request_queue_size = 512
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])),
                    functools.partial(Handler, directory=sys.argv[2])).serve_forever()
