#!/usr/bin/env python3
"""Tiny HTTP server with Range support, for testing resumable downloads.

  range_server.py <dir> <port> [--fail-after BYTES]

--fail-after makes the first full-body response stop after BYTES bytes,
which simulates a dropped connection so the client has to resume.
"""
import os
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT, PORT = sys.argv[1], int(sys.argv[2])
FAIL_AFTER = int(sys.argv[sys.argv.index("--fail-after") + 1]) if "--fail-after" in sys.argv else 0
state = {"failed": False}


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def do_GET(self):
        # /<repo...>/resolve/<rev>/<file>  ->  ROOT/<file>
        name = self.path.rsplit("/", 1)[-1]
        path = os.path.join(ROOT, name)
        if not os.path.isfile(path):
            self.send_response(404)
            self.end_headers()
            return
        data = open(path, "rb").read()
        start = 0
        rng = self.headers.get("Range")
        if rng and rng.startswith("bytes="):
            start = int(rng[6:].split("-")[0] or 0)
            if start >= len(data):
                self.send_response(416)
                self.end_headers()
                return
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {start}-{len(data) - 1}/{len(data)}")
        else:
            self.send_response(200)
        body = data[start:]
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        if FAIL_AFTER and not state["failed"] and start == 0:
            state["failed"] = True
            self.wfile.write(body[:FAIL_AFTER])
            self.wfile.flush()
            self.connection.close()
            return
        self.wfile.write(body)


ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
