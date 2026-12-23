#!/usr/bin/env python3
"""Stands in for macml-helper and `fm serve` in the tests.

It answers `fm.serve` by serving HTTP on the socket itself. The first argument picks what the
server says about its models.
"""

import http.server
import json
import os
import socketserver
import sys
import threading

MODELS = {
    "ready": [{"name": "system", "available": True}, {"name": "pcc", "available": False, "reason": "signed out"}],
    "off": [{"name": "system", "available": False, "reason": "Apple Intelligence is off"}],
    "silent": [{"name": "system", "available": False}],
    "none": [],
}
mode = sys.argv[1]


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def answer(self, body, status=200, type="application/json"):
        self.send_response(status)
        self.send_header("Content-Type", type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self.answer(json.dumps({"models": MODELS[mode]}).encode())
        elif self.path == "/v1/big":
            self.answer(b"0123456789" * 50_000, type="text/plain")
        elif self.path == "/v1/cut":
            self.send_response(200)
            self.send_header("Content-Length", "100")
            self.end_headers()
            self.wfile.write(b"half")
            self.close_connection = True
        else:
            self.answer(b'{"error":{"message":"no such route"}}', status=404)

    def do_POST(self):
        """Sends the request's body back."""
        self.answer(self.rfile.read(int(self.headers["Content-Length"])))


class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True

    def get_request(self):
        request, _ = super().get_request()
        return request, ("fm", 0)


for line in sys.stdin:
    request = json.loads(line)
    method = request["method"]
    if method == "initialize":
        result = {"protocolVersion": 1, "version": "fake", "os": "test"}
    elif method == "fm.serve":
        path = request["params"]["socket"]
        assert os.stat(os.path.dirname(path)).st_mode & 0o777 == 0o700
        threading.Thread(target=Server(path, Handler).serve_forever, daemon=True).start()
        result = {}
    else:
        continue
    print(json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}), flush=True)
