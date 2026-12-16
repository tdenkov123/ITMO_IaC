"""Small diagnostic page for the ITMO IaC lab. No external dependencies."""
import json
import os
import socket
from html import escape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from string import Template
from urllib.parse import urlsplit

PAGE = Template(Path(__file__).with_name("index.html").read_text(encoding="utf-8"))
INFO = {
    "version": os.getenv("APP_VERSION", "local"),
    "pod": socket.gethostname(),
    "node": os.getenv("NODE_NAME", "local"),
}


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlsplit(self.path).path
        if path == "/healthz":
            self.reply(200, "text/plain", "ok\n")
        elif path == "/api":
            self.reply(200, "application/json", json.dumps(INFO) + "\n")
        elif path == "/":
            values = {key: escape(value) for key, value in INFO.items()}
            self.reply(200, "text/html", PAGE.substitute(values))
        else:
            self.reply(404, "text/plain", "Not found\n")

    def reply(self, status, content_type, body):
        data = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", content_type + "; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
