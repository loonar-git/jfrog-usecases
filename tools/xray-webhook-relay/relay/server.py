"""Servidor HTTP: POST /xray. Registra no log só dados sem credenciais. Guarda em memória os ids
dos últimos alertas: o Xray pode enviar o mesmo alerta mais de uma vez (duas vezes na captura
de 15/12/2026).

Variáveis de ambiente:
  RELAY_SECRET   segredo compartilhado esperado no cabeçalho X-Relay-Secret (obrigatório)
  RELAY_MODE     "dispatch" (padrão) ou "log" (grava o payload em RELAY_CAPTURE_DIR,
                 sem dispatch)
  GH_REPO        owner/nome do repositório no GitHub (modo dispatch)
  GH_TOKEN       token fine-grained, com Contents: write só no GH_REPO (modo dispatch)
  RELAY_PORT     porta de escuta (padrão 8080)
"""

import hmac
import json
import logging
import os
import sys
import threading
import time
import urllib.request
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from relay.parser import extract_event

MAX_BODY = 1_000_000
SEEN_ALERTS: deque[str] = deque(maxlen=100)
SEEN_LOCK = threading.Lock()
GITHUB_API = "https://api.github.com"
log = logging.getLogger("relay")


class Config:
    def __init__(self, env: dict[str, str]):
        self.secret = env.get("RELAY_SECRET", "")
        self.mode = env.get("RELAY_MODE", "dispatch")
        self.repo = env.get("GH_REPO", "")
        self.token = env.get("GH_TOKEN", "")
        self.capture_dir = Path(env.get("RELAY_CAPTURE_DIR", "captures"))
        self.port = int(env.get("RELAY_PORT", "8080"))

    def validate(self) -> None:
        if len(self.secret) < 24:
            raise SystemExit("RELAY_SECRET deve ter pelo menos 24 caracteres.")
        if self.mode not in ("dispatch", "log"):
            raise SystemExit("RELAY_MODE deve ser dispatch ou log.")
        if self.mode == "dispatch" and (not self.repo or not self.token):
            raise SystemExit("GH_REPO e GH_TOKEN são obrigatórios no modo dispatch.")


def dispatch(config: Config, payload: dict[str, str], opener=urllib.request.urlopen) -> int:
    body = json.dumps({"event_type": "xray-violation", "client_payload": payload}).encode()
    request = urllib.request.Request(  # noqa: S310 - URL https fixa
        f"{GITHUB_API}/repos/{config.repo}/dispatches",
        data=body,
        method="POST",
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {config.token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "Content-Type": "application/json",
        },
    )
    with opener(request, timeout=10) as response:  # nosec B310
        return response.status


def process(config: Config, raw: bytes, opener=urllib.request.urlopen) -> None:
    """Roda depois da resposta 202: captura ou dispatch."""
    if config.mode == "log":
        config.capture_dir.mkdir(parents=True, exist_ok=True)
        target = config.capture_dir / f"xray-{time.strftime('%Y%m%d-%H%M%S')}-{time.time_ns()}.json"
        target.write_bytes(raw)
        log.info("captured payload: %s (%d bytes)", target, len(raw))
        return
    try:
        payload = json.loads(raw)
        event = extract_event(payload)
    except (ValueError, TypeError):
        log.warning("invalid JSON payload ignored")
        return
    if event is None:
        log.info("no pyapp event in the payload")
        return
    alert = payload.get("alert_id")
    if isinstance(alert, str) and alert:
        with SEEN_LOCK:
            if alert in SEEN_ALERTS:
                log.info("alert %s already handled", alert[:40])
                return
            SEEN_ALERTS.append(alert)
    try:
        status = dispatch(config, event.client_payload(), opener)
        log.info("dispatched %s -> HTTP %s", event.client_payload(), status)
    except Exception as exc:  # noqa: BLE001 - registra no log, sem nunca mostrar o token
        log.error("dispatch failed for %s: %s", event.client_payload(), type(exc).__name__)


def make_handler(config: Config, opener=urllib.request.urlopen):
    class Handler(BaseHTTPRequestHandler):
        server_version = "xray-relay"

        def log_message(self, fmt, *args):  # log de acesso sem cabeçalhos
            log.info("%s %s", self.address_string(), fmt % args)

        def _reply(self, status: int) -> None:
            self.send_response(status)
            self.send_header("Content-Length", "0")
            self.end_headers()

        def do_GET(self):  # noqa: N802
            self._reply(200 if self.path == "/health" else 404)

        def do_POST(self):  # noqa: N802
            if self.path != "/xray":
                return self._reply(404)
            given = self.headers.get("X-Relay-Secret", "")
            if not hmac.compare_digest(given.encode(), config.secret.encode()):
                return self._reply(401)
            try:
                length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                return self._reply(400)
            if length <= 0 or length > MAX_BODY:
                return self._reply(413 if length > MAX_BODY else 400)
            raw = self.rfile.read(length)
            self._reply(202)
            threading.Thread(target=process, args=(config, raw, opener), daemon=True).start()

    return Handler


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    config = Config(dict(os.environ))
    config.validate()
    server = ThreadingHTTPServer(("0.0.0.0", config.port), make_handler(config))  # nosec B104  # noqa: S104
    log.info("relay listening on :%d, mode=%s", config.port, config.mode)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        sys.exit(0)


if __name__ == "__main__":
    main()
