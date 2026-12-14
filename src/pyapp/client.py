"""Simple HTTP client for an optional upstream service (PYAPP_UPSTREAM_URL)."""

import os

import requests

DEFAULT_TIMEOUT = 5.0


def upstream_url() -> str | None:
    return os.environ.get("PYAPP_UPSTREAM_URL") or None


def fetch_upstream_status(url: str | None = None, timeout: float = DEFAULT_TIMEOUT) -> str:
    """Return "disabled", "ok" or "error:<reason>" for the upstream service."""
    target = url or upstream_url()
    if not target:
        return "disabled"
    try:
        response = requests.get(target, timeout=timeout)
        response.raise_for_status()
    except requests.RequestException as exc:
        return f"error:{type(exc).__name__}"
    return "ok"
