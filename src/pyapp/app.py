"""HTTP routes."""

import os

from fastapi import FastAPI

from pyapp import __version__

app = FastAPI(title="pyapp", version=__version__)


def image_version() -> str:
    """Image version (X.Y.Z-N) set by the Dockerfile; "dev" outside an image."""
    return os.environ.get("PYAPP_IMAGE_VERSION") or "dev"


def build_date() -> str:
    """UTC date and time of the image build, set by the Dockerfile; "dev" outside an image."""
    return os.environ.get("PYAPP_BUILD_DATE") or "dev"


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/version")
def version() -> dict[str, str]:
    return {"app": __version__, "image": image_version(), "built": build_date()}
