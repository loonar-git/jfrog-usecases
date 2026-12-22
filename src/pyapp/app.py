"""Rotas HTTP."""

import os

from fastapi import FastAPI

from pyapp import __version__

app = FastAPI(title="pyapp", version=__version__)


def image_version() -> str:
    """Versão da imagem (X.Y.Z-N) definida pelo Dockerfile; "dev" fora de uma imagem."""
    return os.environ.get("PYAPP_IMAGE_VERSION") or "dev"


def build_date() -> str:
    """Data e hora (UTC) do build da imagem, definidas pelo Dockerfile; "dev" fora de uma imagem."""
    return os.environ.get("PYAPP_BUILD_DATE") or "dev"


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/version")
def version() -> dict[str, str]:
    return {"app": __version__, "image": image_version(), "built": build_date()}
