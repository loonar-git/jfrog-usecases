"""Converte um payload do webhook do Xray em um pedido de rebuild.

A estrutura (issues -> impacted_artifacts -> infected_files) foi conferida com um payload real,
capturado com RELAY_MODE=log em 15/12/2026 (tests/fixtures/xray-violation.real.json).
Um alerta lista todos os issues do watch (21 na captura), e o workflow de rebuild refaz
todas as versões suportadas a cada dispatch. Por isso, um payload gera um único dispatch.
"""

import re
from dataclasses import dataclass

APP_VERSION_RE = re.compile(r"/pyapp/(\d+\.\d+\.\d+)-\d+(?:/|$)")
PACKAGE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$")
CVE_RE = re.compile(r"^CVE-\d{4}-\d{4,}$")
MAX_CVES = 5


@dataclass(frozen=True)
class Event:
    app_versions: tuple[str, ...]
    # Pacote Python a atualizar. "" atualiza tudo: mais de um pacote ou qualquer
    # achado fora das bibliotecas Python (Debian, o interpretador, desconhecido)
    package: str
    cves: tuple[str, ...]

    def client_payload(self) -> dict[str, str]:
        return {
            "app_version": ",".join(self.app_versions),
            "package": self.package,
            "cve": ",".join(self.cves),
        }


def _app_version(artifact: dict) -> str | None:
    for key in ("path", "display_name", "name"):
        value = artifact.get(key)
        if isinstance(value, str):
            match = APP_VERSION_RE.search("/" + value.replace(":", "/"))
            if match:
                return match.group(1)
    return None


def _python_package(infected: dict) -> str:
    """Nome de um pacote PyPI; "" quando o arquivo não é um pacote PyPI válido."""
    if str(infected.get("pkg_type", "")).lower() != "pypi":
        return ""
    raw = infected.get("display_name") or ""
    name = str(raw).split(":", 1)[0].strip()
    return name if PACKAGE_RE.match(name) else ""


def _cve(issue: dict) -> str:
    candidates = [issue.get("cve")]
    candidates += [c.get("cve") for c in issue.get("cves", []) or [] if isinstance(c, dict)]
    for value in candidates:
        if isinstance(value, str) and CVE_RE.match(value):
            return value
    return ""


def extract_event(payload: dict) -> Event | None:
    """Um evento para as imagens do pyapp no payload; None quando não há nenhuma."""
    versions: set[str] = set()
    packages: set[str] = set()
    other = False  # achado que só atualizar um pacote Python não corrige
    cves: list[str] = []
    issues = payload.get("issues") if isinstance(payload, dict) else None
    for issue in issues if isinstance(issues, list) else []:
        if not isinstance(issue, dict):
            continue
        impacted = False
        for artifact in issue.get("impacted_artifacts", []) or []:
            if not isinstance(artifact, dict):
                continue
            version = _app_version(artifact)
            if not version:
                continue
            impacted = True
            versions.add(version)
            infected = [f for f in artifact.get("infected_files", []) or [] if isinstance(f, dict)]
            names = [_python_package(f) for f in infected]
            packages.update(n for n in names if n)
            other = other or not names or "" in names
        cve = _cve(issue)
        if impacted and cve and cve not in cves and len(cves) < MAX_CVES:
            cves.append(cve)
    if not versions:
        return None
    package = next(iter(packages)) if len(packages) == 1 and not other else ""
    return Event(tuple(sorted(versions)), package, tuple(cves))
