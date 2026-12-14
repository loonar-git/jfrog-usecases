"""pyapp: demo app for the JFrog Platform use case."""

from importlib.metadata import PackageNotFoundError, version

try:
    __version__ = version("pyapp")
except PackageNotFoundError:  # pragma: no cover - running from a source tree without install
    __version__ = "0.0.0"
