import pytest
import requests

from pyapp import client


class FakeResponse:
    def __init__(self, status: int):
        self.status = status

    def raise_for_status(self):
        if self.status >= 400:
            raise requests.HTTPError(f"status {self.status}")


@pytest.fixture
def no_upstream(monkeypatch):
    monkeypatch.delenv("PYAPP_UPSTREAM_URL", raising=False)


def test_disabled_without_url(no_upstream):
    assert client.fetch_upstream_status() == "disabled"


def test_ok(monkeypatch):
    seen = {}

    def fake_get(url, timeout):
        seen.update(url=url, timeout=timeout)
        return FakeResponse(200)

    monkeypatch.setenv("PYAPP_UPSTREAM_URL", "https://upstream.example")
    monkeypatch.setattr(client.requests, "get", fake_get)
    assert client.fetch_upstream_status() == "ok"
    assert seen == {"url": "https://upstream.example", "timeout": client.DEFAULT_TIMEOUT}


def test_http_error(monkeypatch):
    monkeypatch.setattr(client.requests, "get", lambda url, timeout: FakeResponse(503))
    assert client.fetch_upstream_status("https://upstream.example") == "error:HTTPError"


def test_network_error(monkeypatch):
    def boom(url, timeout):
        raise requests.ConnectionError("down")

    monkeypatch.setattr(client.requests, "get", boom)
    assert client.fetch_upstream_status("https://upstream.example") == "error:ConnectionError"
