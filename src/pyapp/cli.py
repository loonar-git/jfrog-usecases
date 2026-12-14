"""Console script: runs the API with uvicorn."""

import os

import uvicorn

# Binding to all interfaces is intended: the app runs inside a container.
DEFAULT_HOST = "0.0.0.0"  # nosec B104  # noqa: S104
DEFAULT_PORT = 8080


def settings() -> tuple[str, int]:
    host = os.environ.get("PYAPP_HOST") or DEFAULT_HOST
    port = int(os.environ.get("PYAPP_PORT") or DEFAULT_PORT)
    return host, port


def main() -> None:
    host, port = settings()
    uvicorn.run("pyapp.app:app", host=host, port=port)
