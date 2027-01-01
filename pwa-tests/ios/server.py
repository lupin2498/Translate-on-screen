#!/usr/bin/env python3
"""Máy chủ thử cho Safari trên iPhone Simulator: phục vụ thư mục tĩnh và ghi lại những gì trang gửi về.

Dùng: server.py <cổng> <thư mục> <tệp ghi kết quả>
POST /__report  → ghi một dòng JSON vào tệp kết quả.
"""
import functools
import http.server
import json
import sys
import time

PORT, ROOT, OUT = int(sys.argv[1]), sys.argv[2], sys.argv[3]


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map,
                      ".wasm": "application/wasm", ".webmanifest": "application/manifest+json"}

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        try:
            data = json.loads(body)
        except ValueError:
            data = {"raw": body[:500].decode("utf-8", "replace")}
        data["_t"] = round(time.time(), 2)
        with open(OUT, "a", encoding="utf-8") as f:
            f.write(json.dumps(data, ensure_ascii=False) + "\n")
        self.send_response(204)
        self.end_headers()

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (time.strftime("%H:%M:%S"), (fmt % args)[:160]))


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), functools.partial(Handler, directory=ROOT)).serve_forever()
