"""Web Application B - Stateless Status & Event Telemetry Microservice."""

import json
import logging
import os
import random
import socket
import sys
import time
from datetime import datetime, timezone

from flask import Flask, g, jsonify, render_template_string, request

app = Flask(__name__)

APP_NAME = os.getenv("APP_NAME", "web-app-b")
APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
CLUSTER_NAME = os.getenv("CLUSTER_NAME", "gke-primary")
ENVIRONMENT = os.getenv("ENVIRONMENT", "poc")
INTEGRATION_MODE = os.getenv("INTEGRATION_MODE", "stateless-free-tier")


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
        return json.dumps(payload)


handler = logging.StreamHandler(sys.stdout)
handler.setFormatter(JsonFormatter())
logger = logging.getLogger(APP_NAME)
logger.setLevel(logging.INFO)
logger.handlers = [handler]
logger.propagate = False

HTML_PAGE = """
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>{{ app_name }} - GCP GKE POC</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 760px; margin: 2.5rem auto; padding: 0 1rem; background: #0f172a; color: #e2e8f0; }
    .card { background: #1e293b; border-radius: 10px; padding: 1.5rem; margin-bottom: 1rem; border: 1px solid #334155; }
    h1 { color: #34d399; margin-top: 0; }
    code { background: #0f172a; padding: 0.2rem 0.4rem; border-radius: 4px; color: #6ee7b7; }
    a { color: #34d399; }
  </style>
</head>
<body>
  <div class="card">
    <h1>{{ app_name }} (Telemetry & Status Portal)</h1>
    <p>Version: <code>{{ version }}</code> | Cluster: <code>{{ cluster }}</code> | Pod: <code>{{ pod }}</code></p>
    <p>Environment: <code>{{ env }}</code> | Mode: <code>{{ mode }}</code></p>
  </div>
  <div class="card">
    <h3>Endpoints</h3>
    <ul>
      <li><a href="/app-b/api/status">/app-b/api/status</a> - Cluster & pod status JSON</li>
      <li><a href="/app-b/api/events">/app-b/api/events</a> - Sample event feed</li>
      <li><a href="/app-b/api/error">/app-b/api/error</a> - Trigger simulated HTTP 500 error</li>
      <li><a href="/app-b/healthz">/app-b/healthz</a></li>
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
    severity = "ERROR" if response.status_code >= 500 else "INFO"
    level = logging.ERROR if response.status_code >= 500 else logging.INFO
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
@app.get("/app-b")
@app.get("/app-b/")
def index():
    return render_template_string(
        HTML_PAGE,
        app_name=APP_NAME,
        version=APP_VERSION,
        cluster=CLUSTER_NAME,
        pod=socket.gethostname(),
        env=ENVIRONMENT,
        mode=INTEGRATION_MODE,
    )


@app.get("/healthz")
@app.get("/app-b/healthz")
def healthz():
    return jsonify({"status": "ok", "app": APP_NAME, "pod": socket.gethostname()}), 200


@app.get("/readyz")
@app.get("/app-b/readyz")
def readyz():
    return jsonify({"status": "ready", "app": APP_NAME, "cluster": CLUSTER_NAME}), 200


@app.get("/api/status")
@app.get("/app-b/api/status")
def status():
    time.sleep(random.uniform(0.01, 0.08))
    return jsonify(
        {
            "app": APP_NAME,
            "version": APP_VERSION,
            "cluster": CLUSTER_NAME,
            "pod": socket.gethostname(),
            "integration_mode": INTEGRATION_MODE,
            "timestamp": datetime.now(timezone.utc).isoformat(),
        }
    ), 200


@app.get("/api/events")
@app.get("/app-b/api/events")
def events():
    time.sleep(random.uniform(0.02, 0.12))
    sample_events = [
        {"event_id": "evt-01", "source": "gke-ingress", "state": "healthy"},
        {"event_id": "evt-02", "source": "cloud-logging-sink", "state": "streaming"},
        {"event_id": "evt-03", "source": "bigquery-dataset", "state": "ready"},
    ]
    return jsonify({"app": APP_NAME, "pod": socket.gethostname(), "events": sample_events}), 200


@app.get("/api/error")
@app.get("/app-b/api/error")
def trigger_error():
    logger.error(
        "Simulated downstream dependency error in Web App B",
        extra={
            "extra_fields": {
                "error_type": "DownstreamCacheMissTimeout",
                "component": "event-aggregator",
            }
        },
    )
    return jsonify(
        {
            "error": "Simulated downstream failure",
            "app": APP_NAME,
            "pod": socket.gethostname(),
        }
    ), 500


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "8080")))
