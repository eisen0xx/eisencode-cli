#!/usr/bin/env python3
"""Tiny OpenAI-compatible mock for CLI screenshots. No network, no credits."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import time

MODELS = [
    "e-1-flash",
    "beam",
    "deepseek-v4.1-flash",
    "flint-40b",
    "hy4-flash",
    "iceman",
    "mimo-v2.6-flash",
    "nemotron-3.5-lightning",
    "nemotron-3.5-super-vl",
    "seaglass-alpha",
]

REPLY = (
    "Hello! Mock eisen reply from CI. "
    "SSE, ANSI, and sessions all work. 10 models live."
)
PLAIN = "2 + 2 = 4. This answer came from the local CI mock, not the live API."


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, *args):
        pass

    def _json(self, obj, code=200):
        data = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/health":
            self._json({"status": "ok"})
        elif self.path == "/key":
            self._json({
                "service": "eisencode",
                "provider": "eisen",
                "key": "sk_eis_mock_0123456789",
                "plan": "free",
                "balance": 24.87,
                "requests_month": 13,
                "active": True,
                "usage": [
                    {"model": "e-1-flash", "latency_ms": 412, "status": "ok", "ts": "2026-12-01T12:00:00Z"},
                    {"model": "beam", "latency_ms": 238, "status": "ok", "ts": "2026-12-01T11:59:00Z"},
                ],
            })
        elif self.path == "/models":
            self._json({
                "object": "list",
                "data": [{"id": m, "object": "model", "owned_by": "eisen"} for m in MODELS],
            })
        elif self.path == "/provider":
            self._json({
                "object": "provider",
                "provider": "eisen",
                "service": "eisencode",
                "base_url": "http://127.0.0.1:9099",
                "auth": "Authorization: Bearer sk_eis_...",
                "api_style": "openai",
                "models": MODELS,
                "docs": "https://eisencode.waivy.dev/docs",
                "status": "live",
            })
        else:
            self._json({"error": "not found"}, 404)

    def do_POST(self):
        if self.path != "/chat/completions":
            self._json({"error": "not found"}, 404)
            return

        length = int(self.headers.get("Content-Length", "0"))
        try:
            body = json.loads(self.rfile.read(length) or b"{}")
        except Exception:
            body = {}
        model = body.get("model", "e-1-flash")
        stream = bool(body.get("stream"))

        if not stream:
            self._json({
                "id": "chatcmpl-mock",
                "object": "chat.completion",
                "model": model,
                "choices": [{
                    "index": 0,
                    "message": {"role": "assistant", "content": PLAIN},
                    "finish_reason": "stop",
                }],
                "usage": {"prompt_tokens": 9, "completion_tokens": 18, "total_tokens": 27},
            })
            return

        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        for word in REPLY.split(" "):
            chunk = {
                "id": "chatcmpl-mock",
                "object": "chat.completion.chunk",
                "model": model,
                "choices": [{"index": 0, "delta": {"content": word + " "}, "finish_reason": None}],
            }
            self.wfile.write(("data: " + json.dumps(chunk) + "\n\n").encode())
            self.wfile.flush()
            time.sleep(0.02)
        self.wfile.write(b"data: [DONE]\n\n")
        self.wfile.flush()


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 9099), Handler).serve_forever()
