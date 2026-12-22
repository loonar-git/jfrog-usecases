import json
from pathlib import Path

from relay.parser import MAX_CVES, Event, extract_event

FIXTURES = Path(__file__).parent / "fixtures"
REAL = json.loads((FIXTURES / "xray-violation.real.json").read_text())
SYNTHETIC = json.loads((FIXTURES / "xray-violation.synthetic.json").read_text())


def only(payload, *cves):
    return {**payload, "issues": [i for i in payload["issues"] if i["cve"] in cves]}


def test_real_payload_with_interpreter_findings_upgrades_everything():
    # Achados no interpretador (Cpp) e Generic: só atualizar um pacote Python não os corrige
    assert extract_event(REAL) == Event(
        ("1.4.3",), "", ("CVE-2026-82049", "CVE-2025-66418", "CVE-2026-133949")
    )


def test_real_payload_python_only_targets_the_package():
    event = extract_event(only(REAL, "CVE-2025-66418"))
    assert event == Event(("1.4.3",), "urllib3", ("CVE-2025-66418",))
    assert event.client_payload() == {
        "app_version": "1.4.3",
        "package": "urllib3",
        "cve": "CVE-2025-66418",
    }


def test_synthetic_payload_ignores_other_images():
    # Achado no Debian: atualiza tudo; a imagem "other" não é do pyapp
    assert extract_event(SYNTHETIC) == Event(("1.4.2",), "", ("CVE-2099-00001", "CVE-2099-00002"))


def test_ignores_garbage():
    assert extract_event({}) is None
    assert extract_event({"issues": "x"}) is None
    assert extract_event({"issues": [1, {"impacted_artifacts": [2]}]}) is None


def test_rejects_invalid_package_and_cve():
    payload = {
        "issues": [
            {
                "cve": "not-a-cve; rm -rf /",
                "impacted_artifacts": [
                    {
                        "path": "default/pyapp-docker-prod-local/pyapp/1.4.2-3/",
                        "infected_files": [{"display_name": "$(evil):1", "pkg_type": "Pypi"}],
                    }
                ],
            }
        ]
    }
    assert extract_event(payload) == Event(("1.4.2",), "", ())


def test_several_packages_versions_and_cve_limit():
    issues = [
        {
            "cves": [{"cve": f"CVE-2099-1000{i}"}],
            "impacted_artifacts": [
                {
                    "display_name": f"pyapp:2.0.{i % 2}-7",
                    "infected_files": [{"display_name": f"pkg{i}:1.0", "pkg_type": "pypi"}],
                }
            ],
        }
        for i in range(10)
    ]
    event = extract_event({"issues": issues})
    assert event.app_versions == ("2.0.0", "2.0.1")
    assert event.package == ""  # mais de um pacote
    assert len(event.cves) == MAX_CVES
    assert event.client_payload()["app_version"] == "2.0.0,2.0.1"
