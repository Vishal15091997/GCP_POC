"""Web Application A - Stateless Catalog & Order Microservice."""

import json
import logging
import os
import platform
import random
import socket
import sys
import threading
import time
from datetime import datetime, timezone

from flask import Flask, g, jsonify, render_template_string, request

app = Flask(__name__)

APP_NAME = os.getenv("APP_NAME", "web-app-a")
APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
CLUSTER_NAME = os.getenv("CLUSTER_NAME", "gke-primary")
ENVIRONMENT = os.getenv("ENVIRONMENT", "poc")
SECRET_PROJECT_ID = os.getenv("GCP_PROJECT_ID", "")
SECRET_ID = os.getenv("SECRET_ID", "")

STARTED_AT = datetime.now(timezone.utc)
START_MONOTONIC = time.monotonic()
_METRICS_LOCK = threading.Lock()
_METRICS = {
    "total_requests": 0,
    "error_requests": 0,
    "last_error_at": None,
}


class JsonFormatter(logging.Formatter):
    """Formats logs as structured JSON compatible with GCP Cloud Logging & BigQuery export."""

    def format(self, record: logging.LogRecord) -> str:
        payload = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "severity": record.levelname,
            "app": APP_NAME,
            "cluster": CLUSTER_NAME,
            "pod": socket.gethostname(),
            "message": record.getMessage(),
        }
        extra = getattr(record, "extra_fields", None)
        if isinstance(extra, dict):
            payload.update(extra)
        if record.exc_info:
            payload["exception"] = self.formatException(record.exc_info)
        return json.dumps(payload)


handler = logging.StreamHandler(sys.stdout)
handler.setFormatter(JsonFormatter())
logger = logging.getLogger(APP_NAME)
logger.setLevel(logging.INFO)
logger.handlers = [handler]
logger.propagate = False


def get_secret_status() -> str:
    """Reads optional secret from mounted env var or Secret Manager via Workload Identity."""
    if os.getenv("APP_API_SECRET"):
        return "loaded-from-k8s-env"
    if SECRET_PROJECT_ID and SECRET_ID:
        try:
            from google.cloud import secretmanager

            client = secretmanager.SecretManagerServiceClient()
            name = f"projects/{SECRET_PROJECT_ID}/secrets/{SECRET_ID}/versions/latest"
            client.access_secret_version(request={"name": name}, timeout=2.0)
            return "loaded-via-workload-identity"
        except Exception as exc:  # pragma: no cover - runtime GCP check
            logger.warning(
                "Secret Manager access fallback",
                extra={"extra_fields": {"error": str(exc)}},
            )
            return "secret-manager-unavailable"
    return "not-configured"


ITEMS = [
    {"id": 101, "name": "Cloud Load Balancer", "tier": "networking", "price_usd": 18.25},
    {"id": 102, "name": "GKE Standard Cluster", "tier": "compute", "price_usd": 74.40},
    {"id": 103, "name": "BigQuery Analytics", "tier": "data", "price_usd": 0.00},
]

HTML_PAGE = """
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>{{ app_name }} - GCP GKE POC</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 760px; margin: 2.5rem auto; padding: 0 1rem; background: #0f172a; color: #e2e8f0; }
    .card { background: #1e293b; border-radius: 10px; padding: 1.5rem; margin-bottom: 1rem; border: 1px solid #334155; }
    h1 { color: #38bdf8; margin-top: 0; }
    code { background: #0f172a; padding: 0.2rem 0.4rem; border-radius: 4px; color: #7dd3fc; }
    a { color: #38bdf8; }
  </style>
</head>
<body>
  <div class="card">
    <h1>{{ app_name }} (Catalog Service)</h1>
    <p>Version: <code>{{ version }}</code> | Cluster: <code>{{ cluster }}</code> | Pod: <code>{{ pod }}</code></p>
    <p>Environment: <code>{{ env }}</code> | Secret Status: <code>{{ secret_status }}</code></p>
  </div>
  <div class="card">
    <h3>Endpoints</h3>
    <ul>
      <li><a href="/api/status">/api/status</a> - Detailed service status &amp; runtime telemetry</li>
      <li><a href="/api/items">/api/items</a> - Sample catalog JSON</li>
      <li><a href="/api/work?ms=120">/api/work?ms=120</a> - Simulated latency &amp; CPU work</li>
      <li><a href="/api/error">/api/error</a> - Trigger simulated HTTP 500 for BigQuery/Grafana error tracking</li>
      <li><a href="/healthz">/healthz</a> | <a href="/readyz">/readyz</a></li>
    </ul>
  </div>
</body>
</html>
"""


@app.before_request
def start_timer() -> None:
    g.start_time = time.perf_counter()


@app.after_request
def log_request(response):
    latency_ms = round((time.perf_counter() - g.start_time) * 1000, 2)
    is_error = response.status_code >= 500
    with _METRICS_LOCK:
        _METRICS["total_requests"] += 1
        if is_error:
            _METRICS["error_requests"] += 1
            _METRICS["last_error_at"] = datetime.now(timezone.utc).isoformat()
    severity = "ERROR" if is_error else "INFO"
    level = logging.ERROR if is_error else logging.INFO
    logger.log(
        level,
        f"{request.method} {request.path} -> {response.status_code}",
        extra={
            "extra_fields": {
                "severity": severity,
                "method": request.method,
                "path": request.path,
                "status_code": response.status_code,
                "latency_ms": latency_ms,
                "remote_addr": request.remote_addr,
                "httpRequest": {
                    "requestMethod": request.method,
                    "requestUrl": request.url,
                    "status": response.status_code,
                    "latency": f"{latency_ms / 1000:.4f}s",
                },
            }
        },
    )
    return response


@app.get("/")
@app.get("/app-a")
@app.get("/app-a/")
def index():
    return render_template_string(
        HTML_PAGE,
        app_name=APP_NAME,
        version=APP_VERSION,
        cluster=CLUSTER_NAME,
        pod=socket.gethostname(),
        env=ENVIRONMENT,
        secret_status=get_secret_status(),
    )


def _metrics_snapshot() -> dict:
    with _METRICS_LOCK:
        total = _METRICS["total_requests"]
        errors = _METRICS["error_requests"]
        last_error = _METRICS["last_error_at"]
    return {
        "total_requests": total,
        "error_requests": errors,
        "error_rate_pct": round((errors * 100.0 / total), 2) if total else 0.0,
        "last_error_at": last_error,
    }


@app.get("/healthz")
@app.get("/app-a/healthz")
def healthz():
    return jsonify(
        {
            "status": "ok",
            "probe": "liveness",
            "app": APP_NAME,
            "version": APP_VERSION,
            "cluster": CLUSTER_NAME,
            "pod": socket.gethostname(),
            "pid": os.getpid(),
            "uptime_seconds": round(time.monotonic() - START_MONOTONIC, 2),
            "checks": {
                "process": "up",
                "http_server": "listening",
            },
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
    ), 200


@app.get("/readyz")
@app.get("/app-a/readyz")
def readyz():
    simulate_unhealthy = request.args.get("simulate", "").lower() == "unhealthy"
    secret_status = get_secret_status()
    checks = {
        "config_loaded": bool(APP_NAME and CLUSTER_NAME),
        "catalog_ready": len(ITEMS) > 0,
        "secret_status": secret_status,
        "forced_unhealthy": simulate_unhealthy,
    }
    is_ready = checks["config_loaded"] and checks["catalog_ready"] and not simulate_unhealthy
    status_code = 200 if is_ready else 503
    return jsonify(
        {
            "status": "ready" if is_ready else "not_ready",
            "probe": "readiness",
            "app": APP_NAME,
            "version": APP_VERSION,
            "cluster": CLUSTER_NAME,
            "pod": socket.gethostname(),
            "uptime_seconds": round(time.monotonic() - START_MONOTONIC, 2),
            "checks": checks,
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
    ), status_code


@app.get("/status")
@app.get("/api/status")
@app.get("/app-a/status")
@app.get("/app-a/api/status")
def status():
    secret_status = get_secret_status()
    return jsonify(
        {
            "status": "healthy",
            "app": APP_NAME,
            "service_role": "catalog-service",
            "version": APP_VERSION,
            "environment": ENVIRONMENT,
            "cluster": CLUSTER_NAME,
            "pod": socket.gethostname(),
            "started_at": STARTED_AT.isoformat(),
            "uptime_seconds": round(time.monotonic() - START_MONOTONIC, 2),
            "runtime": {
                "python_version": platform.python_version(),
                "pid": os.getpid(),
            },
            "dependencies": {
                "secret_manager": secret_status,
                "catalog_items_count": len(ITEMS),
            },
            "telemetry": _metrics_snapshot(),
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
    ), 200


@app.get("/api/items")
@app.get("/app-a/api/items")
def get_items():
    time.sleep(random.uniform(0.01, 0.06))
    return jsonify({"app": APP_NAME, "pod": socket.gethostname(), "items": ITEMS}), 200


@app.get("/api/work")
@app.get("/app-a/api/work")
def do_work():
    delay_ms = min(max(int(request.args.get("ms", "50")), 1), 2000)
    cpu_loops = min(max(int(request.args.get("cpu", "50000")), 1000), 2000000)
    total = 0
    for i in range(cpu_loops):
        total += i % 7
    time.sleep(delay_ms / 1000.0)
    return jsonify(
        {
            "app": APP_NAME,
            "pod": socket.gethostname(),
            "delay_ms": delay_ms,
            "checksum": total,
        }
    ), 200


@app.get("/api/error")
@app.get("/app-a/api/error")
def trigger_error():
    logger.error(
        "Simulated application exception for observability testing",
        extra={
            "extra_fields": {
                "error_type": "SimulatedBackendTimeout",
                "component": "catalog-db-client",
            }
        },
    )
    return jsonify(
        {
            "error": "Simulated internal server error",
            "app": APP_NAME,
            "pod": socket.gethostname(),
        }
    ), 500


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "8080")))
