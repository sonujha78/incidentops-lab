# Runbook: 502/504 from Nginx while the app container looks healthy

**Alerts:** `ServiceDown` (probe through Nginx fails) while `AppInstanceDown` does NOT fire.
**Key symptom:** the app answers fine when called directly, but the public entrypoint returns 502/504.

## 1. Confirm
- Direct: `docker compose exec app-<colour> python -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:8000/health').status)"` returns 200.
- Public: `curl -i localhost:8080/health` returns 502 or 504.
- Nginx log: `docker compose logs nginx --tail 20` shows `upstream timed out` or `connect() failed` with an IP address.
- Compare: `docker inspect -f '{{(index .NetworkSettings.Networks "incidentops_backend").IPAddress}}' incidentops-app-<colour>-1`. If it differs from the IP in the Nginx error, Nginx has a stale upstream address.

## 2. Mitigate
- `docker compose exec nginx nginx -s reload` (re-resolves names).

## 3. Root cause
Nginx resolves `server app-blue:8000` in an `upstream` block once at startup and caches the IP. When the container restarts it may get a new IP.

## 4. Permanent fix (applied)
Use `resolver 127.0.0.11 valid=5s` and a variable in `proxy_pass`, so Nginx re-resolves the name every few seconds.
