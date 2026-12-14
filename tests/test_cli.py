from pyapp import cli


def test_default_settings(monkeypatch):
    monkeypatch.delenv("PYAPP_HOST", raising=False)
    monkeypatch.delenv("PYAPP_PORT", raising=False)
    assert cli.settings() == (cli.DEFAULT_HOST, 8080)


def test_settings_from_env(monkeypatch):
    monkeypatch.setenv("PYAPP_HOST", "127.0.0.1")
    monkeypatch.setenv("PYAPP_PORT", "9000")
    assert cli.settings() == ("127.0.0.1", 9000)


def test_main_runs_uvicorn(monkeypatch):
    calls = {}
    monkeypatch.setattr(
        cli.uvicorn, "run", lambda app, host, port: calls.update(a=app, h=host, p=port)
    )
    monkeypatch.setenv("PYAPP_PORT", "8081")
    cli.main()
    assert calls == {"a": "pyapp.app:app", "h": cli.DEFAULT_HOST, "p": 8081}
