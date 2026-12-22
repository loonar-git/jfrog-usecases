import tomllib
from pathlib import Path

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
    monkeypatch.delenv("PYAPP_BUILD_DATE", raising=False)
    assert client.get("/version").json() == {"app": __version__, "image": "dev", "built": "dev"}


def test_version_inside_image(monkeypatch):
    monkeypatch.setenv("PYAPP_IMAGE_VERSION", "1.5.0-2")
    monkeypatch.setenv("PYAPP_BUILD_DATE", "2026-12-15T04:30:00Z")
    assert client.get("/version").json() == {
        "app": __version__,
        "image": "1.5.0-2",
        "built": "2026-12-15T04:30:00Z",
    }


def test_app_version_is_package_version():
    # Compara com o pyproject.toml, não com um valor fixo: a demo muda a versão (1.4.3, 1.5.0)
    pyproject = tomllib.loads((Path(__file__).parents[1] / "pyproject.toml").read_text())
    assert __version__ == pyproject["project"]["version"]
