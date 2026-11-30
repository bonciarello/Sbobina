#!/usr/bin/env python3
"""Finti OpenAI, Anthropic, Gemini, DeepSeek e Ollama per provare la revisione del testo senza spendere.

Risponde alle chiamate che Sbobina usa, nel formato di ciascun servizio:

    POST /v1/responses                          OpenAI
    POST /v1/messages                           Anthropic
    POST /v1beta/models/<modello>:generateContent  Gemini
    POST /chat/completions                      DeepSeek
    GET  /v1/models, /v1beta/models, /models    controllo delle chiavi
    GET  /user/balance                          saldo DeepSeek
    POST /api/chat, GET /api/tags               Ollama (modelli finti: gemma4, ministral-3:14b)

La "revisione" toglie le esitazioni (ehm, uhm), mette la maiuscola all'inizio e il punto
alla fine. Per puntare l'app a questo server:

    defaults write io.github.bonciarello.Sbobina revisionBaseURL http://127.0.0.1:18767

e per tornare ai servizi veri:

    defaults delete io.github.bonciarello.Sbobina revisionBaseURL

Per Ollama basta scrivere http://127.0.0.1:18767 come indirizzo nella sua scheda.

Qualsiasi chiave funziona, tranne "invalid". Con --fail si simulano i guasti, per esempio
--fail openai=credit,anthropic=key fa finire il credito a OpenAI e rifiuta la chiave Anthropic.
Guasti possibili: credit, key, rate, server; per Ollama anche model (modello non installato).
"""

import argparse
import json
import re
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ERRORS = {
    # (servizio, guasto) -> (stato HTTP, corpo)
    ("openai", "credit"): (429, {"error": {"message": "You exceeded your current quota, please check your plan and billing details.", "type": "insufficient_quota", "code": "insufficient_quota"}}),
    ("openai", "key"): (401, {"error": {"message": "Incorrect API key provided.", "type": "invalid_request_error", "code": "invalid_api_key"}}),
    ("anthropic", "credit"): (400, {"type": "error", "error": {"type": "invalid_request_error", "message": "Your credit balance is too low to access the Anthropic API."}}),
    ("anthropic", "key"): (401, {"type": "error", "error": {"type": "authentication_error", "message": "invalid x-api-key"}}),
    ("gemini", "credit"): (429, {"error": {"code": 429, "message": "You exceeded your current quota, please check your plan and billing details.", "status": "RESOURCE_EXHAUSTED"}}),
    ("gemini", "key"): (400, {"error": {"code": 400, "message": "API key not valid. Please pass a valid API key.", "status": "INVALID_ARGUMENT"}}),
    ("deepseek", "credit"): (402, {"error": {"message": "Insufficient Balance", "type": "unknown_error"}}),
    ("deepseek", "key"): (401, {"error": {"message": "Authentication Fails, Your api key is invalid", "type": "authentication_error"}}),
    ("ollama", "model"): (404, {"error": "model not found, try pulling it first"}),
    ("ollama", "server"): (500, {"error": "model requires more system memory than is available"}),
}
OLLAMA_MODELS = [
    {"name": "gemma4:latest", "model": "gemma4:latest", "details": {"parameter_size": "8.0B"}, "capabilities": ["completion", "thinking"]},
    {"name": "ministral-3:14b", "model": "ministral-3:14b", "details": {"parameter_size": "13.9B"}, "capabilities": ["completion"]},
    {"name": "nomic-embed-text:latest", "model": "nomic-embed-text:latest", "details": {"parameter_size": "137M"}, "capabilities": ["embedding"]},
]
GENERIC = {
    "rate": (429, {"error": {"message": "Rate limit reached for requests", "type": "requests", "code": "rate_limit_exceeded"}}),
    "server": (503, {"error": {"message": "The server is overloaded", "type": "server_error"}}),
}


def revise(text):
    match = re.search(r"<transcript>\n?(.*?)\n?</transcript>", text, re.S)
    body = match.group(1) if match else text
    paragraphs = []
    for paragraph in body.split("\n\n"):
        cleaned = re.sub(r"\b(ehm|uhm|ehh|mmm)\b[,.]?\s*", "", paragraph, flags=re.I).strip()
        cleaned = re.sub(r"\s{2,}", " ", cleaned)
        if not cleaned:
            continue
        cleaned = cleaned[0].upper() + cleaned[1:]
        if cleaned[-1] not in ".?!":
            cleaned += "."
        paragraphs.append(cleaned)
    return "\n\n".join(paragraphs)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    options = None

    def reply(self, status, payload):
        body = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def provider(self):
        path = self.path.split("?")[0]
        if path.startswith("/api/"):
            return "ollama"
        if path.startswith("/v1beta/"):
            return "gemini"
        if path in ("/chat/completions", "/models", "/user/balance"):
            return "deepseek"
        if path in ("/v1/messages",) or self.headers.get("x-api-key"):
            return "anthropic"
        return "openai"

    def key(self):
        auth = self.headers.get("Authorization", "")
        return (auth.removeprefix("Bearer ").strip() or self.headers.get("x-api-key")
                or self.headers.get("x-goog-api-key") or "")

    def failure(self, provider):
        if provider != "ollama" and self.key() in ("", "invalid"):
            return ERRORS[(provider, "key")]
        kind = self.options.fail.get(provider)
        if kind:
            return ERRORS.get((provider, kind)) or GENERIC[kind]
        return None

    def do_GET(self):
        provider = self.provider()
        if provider == "ollama":
            return self.reply(200, {"models": OLLAMA_MODELS})
        error = ERRORS[(provider, "key")] if self.key() in ("", "invalid") else None
        if self.options.fail.get(provider) == "key":
            error = ERRORS[(provider, "key")]
        if error:
            return self.reply(*error)
        if self.path.split("?")[0] == "/user/balance":
            balance = self.options.balance
            return self.reply(200, {"is_available": balance > 0, "balance_infos": [{
                "currency": "USD", "total_balance": f"{balance:.2f}",
                "granted_balance": "0.00", "topped_up_balance": f"{balance:.2f}"}]})
        self.reply(200, {"data": [], "models": []})

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        request = json.loads(self.rfile.read(length) or b"{}")
        provider = self.provider()
        error = self.failure(provider)
        if error:
            return self.reply(*error)
        time.sleep(self.options.delay)

        if provider == "openai":
            text = revise(request.get("input", ""))
            self.reply(200, {"status": "completed", "output": [
                {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": text}]}]})
        elif provider == "anthropic":
            text = revise(request["messages"][0]["content"])
            self.reply(200, {"type": "message", "stop_reason": "end_turn", "content": [{"type": "text", "text": text}]})
        elif provider == "ollama":
            text = revise(request["messages"][-1]["content"])
            self.reply(200, {"model": request.get("model"), "message": {"role": "assistant", "content": text},
                             "done": True, "done_reason": "stop"})
        elif provider == "gemini":
            text = revise(request["contents"][0]["parts"][0]["text"])
            self.reply(200, {"candidates": [{"finishReason": "STOP", "content": {"role": "model", "parts": [{"text": text}]}}]})
        else:
            Handler.options.balance = max(0, round(self.options.balance - 0.01, 2))
            text = revise(request["messages"][-1]["content"])
            self.reply(200, {"choices": [{"finish_reason": "stop", "message": {"role": "assistant", "content": text}}]})

    def log_message(self, format, *args):
        print(f"{self.provider():9} {self.command} {self.path.split('?')[0]} -> {args[1] if len(args) > 1 else ''}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=18767)
    parser.add_argument("--delay", type=float, default=1.0, help="secondi di finta elaborazione per ogni pezzo")
    parser.add_argument("--balance", type=float, default=8.42, help="saldo iniziale di DeepSeek in dollari")
    parser.add_argument("--fail", default="", help="guasti per servizio, es. openai=credit,gemini=key")
    options = parser.parse_args()
    options.fail = dict(item.split("=", 1) for item in options.fail.split(",") if "=" in item)
    Handler.options = options

    server = ThreadingHTTPServer(("127.0.0.1", options.port), Handler)
    print(f"Finti servizi di AI in ascolto su http://127.0.0.1:{options.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
