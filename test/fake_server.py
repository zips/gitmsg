"""A stand-in for an OpenAI-compatible chat API, for the tests.

Usage: python3 fake_server.py PORT_FILE LOG_FILE
Writes the port it listens on to PORT_FILE and each request body to LOG_FILE (one JSON per line).
The tests set the reply in a file named "reply" next to LOG_FILE, and the HTTP status in "status".
"""
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer


def read(path, default):
    try:
        with open(path) as f:
            return f.read()
    except FileNotFoundError:
        return default


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        with open(sys.argv[2], "a") as log:
            log.write(json.dumps({"path": self.path, "auth": self.headers.get("Authorization"), "body": json.loads(body)}) + "\n")
        folder = os.path.dirname(sys.argv[2])
        status = int(read(os.path.join(folder, "status"), "200"))
        if status != 200:
            data = {"error": {"message": "Incorrect API key provided"}}
        else:
            data = {"choices": [{"message": {"role": "assistant", "content": read(os.path.join(folder, "reply"), "Add a greeting")}}]}
        raw = json.dumps(data).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


server = HTTPServer(("127.0.0.1", 0), Handler)
with open(sys.argv[1], "w") as f:
    f.write(str(server.server_address[1]))
server.serve_forever()
