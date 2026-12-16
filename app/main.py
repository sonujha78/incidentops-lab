"""IncidentOps Lab - sample service.

Small FastAPI app used to practise production operations:
health/readiness probes, Prometheus metrics, JSON logs and
deliberately breakable endpoints (chaos) for incident drills.
"""
import json
import logging
import os
import random
import sys
import time

import psycopg
import redis
from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

# ---------- config ----------
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://app:app@localhost:5432/app")
REDIS_URL = os.getenv("REDIS_URL", "redis://localhost:6379/0")
CHAOS_ENABLED = os.getenv("CHAOS_ENABLED", "false").lower() == "true"
APP_VERSION = os.getenv("APP_VERSION", "dev")

# Incident drill: simulate a bad config that makes the process die at startup
if os.getenv("FORCE_CRASH", "false").lower() == "true":
    sys.stderr.write(json.dumps({"level": "ERROR", "msg": "fatal: invalid configuration, required setting missing"}) + "\n")
    sys.exit(1)


# ---------- structured JSON logging ----------
class JsonFormatter(logging.Formatter):
    def format(self, record):
        payload = {
            "ts": self.formatTime(record, "%Y-%m-%dT%H:%M:%S"),
            "level": record.levelname,
            "msg": record.getMessage(),
            "logger": record.name,
        }
        payload.update(getattr(record, "extra_fields", {}))
        return json.dumps(payload)


handler = logging.StreamHandler(sys.stdout)
handler.setFormatter(JsonFormatter())
log = logging.getLogger("app")
log.setLevel(logging.INFO)
log.addHandler(handler)
log.propagate = False

# ---------- metrics ----------
REQUESTS = Counter("http_requests_total", "HTTP requests", ["method", "path", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Request latency", ["path"])
CACHE_ERRORS = Counter("cache_errors_total", "Redis errors handled by falling back to the database")

app = FastAPI(title="incidentops-lab", version=APP_VERSION)
_leak = []  # used by the memory-leak drill


@app.middleware("http")
async def observe(request: Request, call_next):
    start = time.perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        elapsed = time.perf_counter() - start
        path = request.url.path
        REQUESTS.labels(request.method, path, str(status)).inc()
        LATENCY.labels(path).observe(elapsed)
        log.info(
            "request",
            extra={"extra_fields": {
                "method": request.method, "path": path,
                "status": status, "duration_ms": round(elapsed * 1000, 1),
            }},
        )


# ---------- dependency checks ----------
def check_db() -> bool:
    with psycopg.connect(DATABASE_URL, connect_timeout=2) as conn:
        conn.execute("SELECT 1")
    return True


def check_redis() -> bool:
    return bool(redis.Redis.from_url(REDIS_URL, socket_connect_timeout=2).ping())


# ---------- probes ----------
@app.get("/health")
def health():
    """Liveness: the process is up."""
    return {"status": "ok", "version": APP_VERSION}


@app.get("/ready")
def ready():
    """Readiness: dependencies are reachable."""
    if os.getenv("FORCE_NOT_READY", "false").lower() == "true":
        raise HTTPException(status_code=503, detail={"forced": "FORCE_NOT_READY is set"})
    problems = {}
    for name, fn in (("postgres", check_db), ("redis", check_redis)):
        try:
            fn()
        except Exception as exc:  # noqa: BLE001
            problems[name] = str(exc)
    if problems:
        log.error("not ready", extra={"extra_fields": {"problems": problems}})
        raise HTTPException(status_code=503, detail=problems)
    return {"status": "ready"}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)


# ---------- business endpoints ----------
@app.get("/")
def index():
    return {"service": "incidentops-lab", "version": APP_VERSION}


@app.post("/items")
def create_item(name: str):
    with psycopg.connect(DATABASE_URL, connect_timeout=2) as conn:
        conn.execute("CREATE TABLE IF NOT EXISTS items (id SERIAL PRIMARY KEY, name TEXT)")
        row = conn.execute("INSERT INTO items (name) VALUES (%s) RETURNING id", (name,)).fetchone()
    return {"id": row[0], "name": name}


@app.get("/items/{item_id}")
def get_item(item_id: int):
    cache = None
    cached = None
    try:
        cache = redis.Redis.from_url(REDIS_URL, socket_connect_timeout=1, socket_timeout=1)
        cached = cache.get(f"item:{item_id}")
    except Exception as exc:  # noqa: BLE001 - cache is optional, never fail the request
        CACHE_ERRORS.inc()
        log.warning("cache unavailable, falling back to database",
                    extra={"extra_fields": {"error": str(exc)}})
        cache = None
    if cached:
        return {"id": item_id, "name": cached.decode(), "cached": True}
    with psycopg.connect(DATABASE_URL, connect_timeout=2) as conn:
        row = conn.execute("SELECT name FROM items WHERE id = %s", (item_id,)).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="not found")
    if cache is not None:
        try:
            cache.setex(f"item:{item_id}", 60, row[0])
        except Exception:  # noqa: BLE001
            CACHE_ERRORS.inc()
    return {"id": item_id, "name": row[0], "cached": False}


# ---------- chaos endpoints (incident drills) ----------
def _require_chaos():
    if not CHAOS_ENABLED:
        raise HTTPException(status_code=404, detail="chaos disabled")


@app.get("/chaos/slow")
def chaos_slow(seconds: float = 3.0):
    _require_chaos()
    time.sleep(min(seconds, 30))
    return {"slept": seconds}


@app.get("/chaos/leak")
def chaos_leak(mb: int = 50):
    _require_chaos()
    _leak.append(bytearray(mb * 1024 * 1024))
    return {"leaked_mb_total": sum(len(b) for b in _leak) // (1024 * 1024)}


@app.get("/chaos/error")
def chaos_error(rate: float = 0.5):
    _require_chaos()
    if random.random() < rate:
        raise HTTPException(status_code=500, detail="injected failure")
    return {"status": "lucky"}
