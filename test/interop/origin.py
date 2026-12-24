# the interop upstream: serves a directory, and answers a request that carries a
# body with that body, however it was framed. /framing answers how a request
# without one was framed, and /refuse answers with the body unread and closes
import functools
import sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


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
        if not self.path.endswith("/framing"):
            return super().do_GET()
        framed = [n for n in ("transfer-encoding", "content-length") if n in self.headers]
        self.answer((",".join(framed) or "none").encode())

    def do_POST(self):
        if self.path.endswith("/refuse"):
            self.close_connection = True
            return self.answer(b"refused", 413)
        self.answer(self.body())

    def answer(self, body, status=200):
        self.send_response(status)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    do_PUT = do_POST


ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])),
                    functools.partial(Handler, directory=sys.argv[2])).serve_forever()
