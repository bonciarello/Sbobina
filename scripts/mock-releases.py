#!/usr/bin/env python3
"""Finto GitHub per provare gli aggiornamenti di Sbobina senza pubblicare una release.

Serve l'ultima release del repository e l'archivio dell'app:

    GET /repos/bonciarello/Sbobina/releases/latest
    GET /download/<archivio>.zip

Esempio, con un'app di versione più alta di quella installata:

    APP_VERSION=9.9.9 ./scripts/build-app.sh
    ditto -c -k --keepParent build/Sbobina.app /tmp/Sbobina-9.9.9.zip
    python3 scripts/mock-releases.py /tmp/Sbobina-9.9.9.zip --version 9.9.9

Per puntare l'app a questo server:

    defaults write io.github.bonciarello.Sbobina updatesBaseURL http://127.0.0.1:18766

e per tornare a GitHub:

    defaults delete io.github.bonciarello.Sbobina updatesBaseURL
"""

import argparse
import hashlib
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    options = None

    def send(self, status, body, content_type):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        archive = self.options.archive
        name = os.path.basename(archive)
        base = f"http://127.0.0.1:{self.options.port}"

        if self.path == "/repos/bonciarello/Sbobina/releases/latest":
            with open(archive, "rb") as f:
                digest = hashlib.sha256(f.read()).hexdigest()
            payload = {
                "tag_name": f"v{self.options.version}",
                "html_url": f"{base}/release",
                "draft": False,
                "prerelease": False,
                "assets": [{
                    "name": name,
                    "size": os.path.getsize(archive),
                    "browser_download_url": f"{base}/download/{name}",
                    "digest": None if self.options.no_digest else f"sha256:{digest}",
                }, {
                    "name": f"{name}.sha256",
                    "size": 84,
                    "browser_download_url": f"{base}/download/{name}.sha256",
                    "digest": None,
                }],
            }
            self.send(200, json.dumps(payload).encode(), "application/json")
        elif self.path == f"/download/{name}":
            with open(archive, "rb") as f:
                self.send(200, f.read(), "application/zip")
        elif self.path == f"/download/{name}.sha256":
            with open(archive, "rb") as f:
                line = f"{hashlib.sha256(f.read()).hexdigest()}  {name}\n"
            self.send(200, line.encode(), "text/plain")
        else:
            self.send(404, b'{"message":"Not Found"}', "application/json")

    def log_message(self, format, *args):
        print(f"{self.command} {self.path} -> {args[1] if len(args) > 1 else ''}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("archive", help="zip con Sbobina.app")
    parser.add_argument("--version", required=True, help="versione annunciata, es. 9.9.9")
    parser.add_argument("--port", type=int, default=18766)
    parser.add_argument("--no-digest", action="store_true", help="omette l'impronta, come le release più vecchie")
    options = parser.parse_args()
    Handler.options = options

    server = ThreadingHTTPServer(("127.0.0.1", options.port), Handler)
    print(f"Finto GitHub in ascolto su http://127.0.0.1:{options.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
