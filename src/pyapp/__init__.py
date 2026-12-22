"""pyapp: app de demonstração do caso de uso da Plataforma JFrog."""

from importlib.metadata import PackageNotFoundError, version

try:
    __version__ = version("pyapp")
except PackageNotFoundError:  # pragma: no cover - rodando do código-fonte sem instalação
    __version__ = "0.0.0"
