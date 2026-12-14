"""Extracts (app_version, package, cve) from an Xray webhook payload.

The structure follows the documented Xray webhook payload (issues -> impacted_artifacts ->
infected_files). It MUST be checked against a real payload captured with RELAY_MODE=log
before the demo (spec section 7); the test fixture is synthetic until then.
"""

import re
from dataclasses import dataclass

APP_VERSION_RE = re.compile(r"/pyapp/(\d+\.\d+\.\d+)-\d+(?:/|$)")
PACKAGE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$")
CVE_RE = re.compile(r"^CVE-\d{4}-\d{4,}$")
MAX_EVENTS = 5


@dataclass(frozen=True)
class Event:
    app_version: str
    package: str  # Python package to upgrade; "" means rebuild everything (Debian or unknown)
    cve: str

    def client_payload(self) -> dict[str, str]:
        return {"app_version": self.app_version, "package": self.package, "cve": self.cve}


def _app_version(artifact: dict) -> str | None:
    for key in ("path", "display_name", "name"):
        value = artifact.get(key)
        if isinstance(value, str):
            match = APP_VERSION_RE.search("/" + value.replace(":", "/"))
            if match:
                return match.group(1)
    return None


def _python_package(infected: dict) -> str:
    if str(infected.get("pkg_type", "")).lower() != "pypi":
        return ""
    raw = infected.get("display_name") or infected.get("name") or ""
    name = str(raw).split(":", 1)[0].strip()
    return name if PACKAGE_RE.match(name) else ""


def _cve(issue: dict) -> str:
    candidates = [issue.get("cve")]
    candidates += [c.get("cve") for c in issue.get("cves", []) if isinstance(c, dict)]
    for value in candidates:
        if isinstance(value, str) and CVE_RE.match(value):
            return value
    return ""


def extract_events(payload: dict) -> list[Event]:
    """Unique events, at most MAX_EVENTS, only for pyapp images with a valid version."""
    events: list[Event] = []
    seen: set[Event] = set()
    issues = payload.get("issues") if isinstance(payload, dict) else None
    for issue in issues if isinstance(issues, list) else []:
        if not isinstance(issue, dict):
            continue
        cve = _cve(issue)
        for artifact in issue.get("impacted_artifacts", []) or []:
            if not isinstance(artifact, dict):
                continue
            version = _app_version(artifact)
            if not version:
                continue
            infected = [f for f in artifact.get("infected_files", []) or [] if isinstance(f, dict)]
            packages = {_python_package(f) for f in infected} or {""}
            for package in sorted(packages):
                event = Event(version, package, cve)
                if event not in seen:
                    seen.add(event)
                    events.append(event)
                if len(events) >= MAX_EVENTS:
                    return events
    return events
