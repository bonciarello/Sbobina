#!/usr/bin/env python3
"""Finto server Deepgram per provare Sbobina senza chiave e senza consumare credito.

Risponde alle tre chiamate che l'app usa:

    GET  /v1/projects
    GET  /v1/projects/<id>/balances
    POST /v1/listen

Per puntare l'app a questo server:

    defaults write io.github.bonciarello.Sbobina apiBaseURL http://127.0.0.1:18765

e per tornare a Deepgram:

    defaults delete io.github.bonciarello.Sbobina apiBaseURL

Qualsiasi chiave viene accettata, tranne "invalid" (401) e "member" (saldo 403).
"""

import argparse
import json
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PARAGRAPHS = [
    "Buongiorno a tutti e grazie di essere qui. Oggi riprendiamo dal punto in cui ci "
    "eravamo fermati la settimana scorsa.",
    "Prima di cominciare, due avvisi veloci: la consegna è spostata a venerdì e il "
    "materiale è già nella cartella condivisa.",
    "Questa trascrizione arriva dal finto server di sviluppo, non da Deepgram.",
]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    options = argparse.Namespace(upload=2.0, processing=2.0, balance=187.42)

    def key(self):
        header = self.headers.get("Authorization", "")
        return header.removeprefix("Token ").strip() if header.startswith("Token ") else ""

    def reply(self, status, payload):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorized(self):
        if self.key() in ("", "invalid"):
            self.reply(401, {"err_code": "INVALID_AUTH", "err_msg": "Invalid credentials.", "request_id": "mock"})
            return False
        return True

    def do_GET(self):
        if not self.authorized():
            return
        if self.path == "/v1/projects":
            self.reply(200, {"projects": [{"project_id": "mock-project", "name": "Finto progetto"}]})
        elif self.path == "/v1/projects/mock-project/balances":
            if self.key() == "member":
                self.reply(403, {"err_code": "FORBIDDEN", "err_msg": "Insufficient permissions.", "request_id": "mock"})
                return
            self.reply(200, {"balances": [{
                "balance_id": "mock-balance",
                "amount": self.options.balance,
                "units": "usd",
                "purchase_order_id": "mock",
            }]})
        else:
            self.reply(404, {"err_code": "NOT_FOUND", "err_msg": "Not found.", "request_id": "mock"})

    def do_POST(self):
        # Il corpo va letto comunque, altrimenti la connessione resta sporca.
        self.read_body()
        if not self.authorized():
            return
        if not self.path.startswith("/v1/listen"):
            self.reply(404, {"err_code": "NOT_FOUND", "err_msg": "Not found.", "request_id": "mock"})
            return

        time.sleep(self.options.processing)
        type(self).options.balance = round(self.options.balance - 0.29, 2)
        self.reply(200, {
            "metadata": {"request_id": "mock", "duration": 67.5, "channels": 1},
            "results": {"channels": [{
                "detected_language": "it",
                "language_confidence": 0.99,
                "alternatives": [{
                    "transcript": " ".join(PARAGRAPHS),
                    "confidence": 0.99,
                    "paragraphs": {"transcript": "\n" + "\n\n".join(PARAGRAPHS)},
                }],
            }]},
        })

    def read_body(self):
        """Legge il file a pezzi, rallentando per rendere visibile l'avanzamento."""
        remaining = int(self.headers.get("Content-Length", 0))
        steps = 40
        chunk = max(1, remaining // steps)
        pause = self.options.upload / steps
        while remaining > 0:
            data = self.rfile.read(min(chunk, remaining))
            if not data:
                break
            remaining -= len(data)
            time.sleep(pause)

    def log_message(self, format, *args):
        print(f"{self.command} {self.path.split('?')[0]} -> {args[1] if len(args) > 1 else ''}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=18765)
    parser.add_argument("--upload", type=float, default=2.0, help="secondi per ricevere il file")
    parser.add_argument("--processing", type=float, default=2.0, help="secondi di finta elaborazione")
    parser.add_argument("--balance", type=float, default=187.42, help="saldo iniziale in dollari")
    options = parser.parse_args()
    Handler.options = options

    server = ThreadingHTTPServer(("127.0.0.1", options.port), Handler)
    print(f"Finto Deepgram in ascolto su http://127.0.0.1:{options.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
