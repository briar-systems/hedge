"""A name server that never answers, on 127.0.0.1:53."""

import socket

server = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
server.bind(("127.0.0.1", 53))
while True:
    server.recv(4096)
