import json
import threading
import time
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

import pytest

from relay import server

SECRET = "s" * 32
FIXTURE = Path(__file__).parent / "fixtures" / "xray-violation.synthetic.json"


class FakeResponse:
    status = 204

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeOpener:
    def __init__(self):
        self.requests = []

    def __call__(self, request, timeout):
        self.requests.append(request)
        return FakeResponse()


@pytest.fixture
def relay(tmp_path):
    def start(mode="dispatch"):
        config = server.Config(
            {
                "RELAY_SECRET": SECRET,
                "RELAY_MODE": mode,
                "GH_REPO": "owner/repo",
                "GH_TOKEN": "t0ken",
                "RELAY_CAPTURE_DIR": str(tmp_path),
            }
        )
        config.validate()
        opener = FakeOpener()
        httpd = ThreadingHTTPServer(("127.0.0.1", 0), server.make_handler(config, opener))
        threading.Thread(target=httpd.serve_forever, daemon=True).start()
        started.append(httpd)
        return f"http://127.0.0.1:{httpd.server_port}", opener

    started = []
    yield start
    for httpd in started:
        httpd.shutdown()


def post(url, body: bytes, secret=SECRET):
    req = urllib.request.Request(
        url + "/xray",
        data=body,
        method="POST",
        headers={"X-Relay-Secret": secret, "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as resp:
            return resp.status
    except urllib.error.HTTPError as exc:
        return exc.code


def wait_for(predicate):
    for _ in range(50):
        if predicate():
            return True
        time.sleep(0.05)
    return False


def test_rejects_wrong_secret(relay):
    url, opener = relay()
    assert post(url, b"{}", secret="wrong") == 401
    assert opener.requests == []


def test_dispatches_events(relay):
    url, opener = relay()
    assert post(url, FIXTURE.read_bytes()) == 202
    assert wait_for(lambda: len(opener.requests) == 2)
    first = opener.requests[0]
    assert first.full_url == "https://api.github.com/repos/owner/repo/dispatches"
    assert first.get_header("Authorization") == "Bearer t0ken"
    body = json.loads(first.data)
    assert body == {
        "event_type": "xray-violation",
        "client_payload": {"app_version": "1.4.2", "package": "urllib3", "cve": "CVE-2099-00001"},
    }


def test_log_mode_captures_without_dispatch(relay, tmp_path):
    url, opener = relay(mode="log")
    assert post(url, b'{"issues": []}') == 202
    assert wait_for(lambda: list(tmp_path.glob("xray-*.json")))
    assert opener.requests == []


def test_invalid_json_and_paths(relay):
    url, opener = relay()
    assert post(url, b"not json") == 202
    time.sleep(0.2)
    assert opener.requests == []
    with urllib.request.urlopen(url + "/health", timeout=5) as resp:
        assert resp.status == 200


def test_config_validation():
    with pytest.raises(SystemExit):
        server.Config({"RELAY_SECRET": "short"}).validate()
    with pytest.raises(SystemExit):
        server.Config({"RELAY_SECRET": SECRET, "RELAY_MODE": "x"}).validate()
    with pytest.raises(SystemExit):
        server.Config({"RELAY_SECRET": SECRET}).validate()
    server.Config({"RELAY_SECRET": SECRET, "RELAY_MODE": "log"}).validate()
