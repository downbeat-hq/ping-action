"""A stand-in for Downbeat's ping endpoint: records each request as a JSON
line in the file named by argv[2] and answers like the real one."""
import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import urlsplit, parse_qs

LOG = sys.argv[2]


class Handler(BaseHTTPRequestHandler):
    lost = False

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode()
        u = urlsplit(self.path)
        with open(LOG, "a") as f:
            f.write(json.dumps({"path": u.path, "query": parse_qs(u.query), "body": body,
                                "ua": self.headers.get("User-Agent")}) + "\n")
        if "/ping/" not in u.path or "UNKNOWNKEY" in u.path:
            self.send_response(404)
            self.end_headers()
            self.wfile.write(b"unknown ping key\n")
            return
        if "LOSTANSWER" in u.path and not Handler.lost:
            Handler.lost = True  # stored, but the job never hears of it
            self.send_response(502)
            self.end_headers()
            return
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"ok\n")

    def log_message(self, *args):
        pass


HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
