"""Console script: roda a API com o uvicorn."""

import os

import uvicorn

# Escutar em todas as interfaces é proposital: o app roda dentro de um contêiner.
DEFAULT_HOST = "0.0.0.0"  # nosec B104  # noqa: S104
DEFAULT_PORT = 8080


def settings() -> tuple[str, int]:
    host = os.environ.get("PYAPP_HOST") or DEFAULT_HOST
    port = int(os.environ.get("PYAPP_PORT") or DEFAULT_PORT)
    return host, port


def main() -> None:
    host, port = settings()
    uvicorn.run("pyapp.app:app", host=host, port=port)
