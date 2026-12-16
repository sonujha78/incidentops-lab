import app.main as m
from fastapi.testclient import TestClient

client = TestClient(m.app)


def test_health():
    r = client.get("/health")
    assert r.status_code == 200
    assert r.json()["status"] == "ok"


def test_metrics_exposed():
    client.get("/health")
    r = client.get("/metrics")
    assert r.status_code == 200
    assert "http_requests_total" in r.text


def test_ready_ok(monkeypatch):
    monkeypatch.setattr(m, "check_db", lambda: True)
    monkeypatch.setattr(m, "check_redis", lambda: True)
    assert client.get("/ready").status_code == 200


def test_ready_fails_when_db_down(monkeypatch):
    def boom():
        raise RuntimeError("db down")
    monkeypatch.setattr(m, "check_db", boom)
    monkeypatch.setattr(m, "check_redis", lambda: True)
    assert client.get("/ready").status_code == 503


def test_chaos_disabled_by_default():
    assert client.get("/chaos/slow").status_code == 404


def test_ready_forced_not_ready(monkeypatch):
    monkeypatch.setenv("FORCE_NOT_READY", "true")
    assert client.get("/ready").status_code == 503
