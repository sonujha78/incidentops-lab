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


def test_item_falls_back_to_db_when_redis_down(monkeypatch):
    def broken(*args, **kwargs):
        raise m.redis.ConnectionError("redis down")

    class FakeResult:
        def fetchone(self):
            return ("widget",)

    class FakeConn:
        def __enter__(self):
            return self

        def __exit__(self, *exc):
            return False

        def execute(self, *args, **kwargs):
            return FakeResult()

    monkeypatch.setattr(m.redis.Redis, "from_url", broken)
    monkeypatch.setattr(m.psycopg, "connect", lambda *a, **k: FakeConn())
    r = client.get("/items/1")
    assert r.status_code == 200
    assert r.json() == {"id": 1, "name": "widget", "cached": False}
