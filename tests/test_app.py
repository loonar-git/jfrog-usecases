from fastapi.testclient import TestClient

from pyapp import __version__
from pyapp.app import app

client = TestClient(app)


def test_health():
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_version_outside_image(monkeypatch):
    monkeypatch.delenv("PYAPP_IMAGE_VERSION", raising=False)
    assert client.get("/version").json() == {"app": __version__, "image": "dev"}


def test_version_inside_image(monkeypatch):
    monkeypatch.setenv("PYAPP_IMAGE_VERSION", "1.4.2-3")
    assert client.get("/version").json() == {"app": __version__, "image": "1.4.2-3"}


def test_app_version_is_package_version():
    assert __version__ == "1.4.2"
