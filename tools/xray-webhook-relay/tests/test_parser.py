import json
from pathlib import Path

from relay.parser import MAX_EVENTS, Event, extract_events

FIXTURE = Path(__file__).parent / "fixtures" / "xray-violation.synthetic.json"


def test_synthetic_payload():
    events = extract_events(json.loads(FIXTURE.read_text()))
    assert events == [
        Event("1.4.2", "urllib3", "CVE-2099-00001"),
        Event("1.4.2", "", "CVE-2099-00002"),  # Debian package: rebuild everything
    ]


def test_ignores_garbage():
    assert extract_events({}) == []
    assert extract_events({"issues": "x"}) == []
    assert extract_events({"issues": [1, {"impacted_artifacts": [2]}]}) == []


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
    assert extract_events(payload) == [Event("1.4.2", "", "")]


def test_cve_from_cves_list_and_limit():
    files = [{"display_name": f"pkg{i}:1.0", "pkg_type": "pypi"} for i in range(10)]
    payload = {
        "issues": [
            {
                "cves": [{"cve": "CVE-2099-12345"}],
                "impacted_artifacts": [{"display_name": "pyapp:2.0.0-7", "infected_files": files}],
            }
        ]
    }
    events = extract_events(payload)
    assert len(events) == MAX_EVENTS
    assert {e.app_version for e in events} == {"2.0.0"}
    assert events[0].cve == "CVE-2099-12345"
    assert events[0].client_payload() == {
        "app_version": "2.0.0",
        "package": "pkg0",
        "cve": "CVE-2099-12345",
    }
