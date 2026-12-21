#!/usr/bin/env bash
set -euo pipefail

# Generates normal, slow, and error traffic against the Ingress endpoint
# so BigQuery log sinks and Grafana dashboard panels populate quickly.
INGRESS_IP="${1:-}"
if [[ -z "${INGRESS_IP}" ]]; then
  echo "Usage: $0 <INGRESS_IP>"
  exit 1
fi

BASE_URL="http://${INGRESS_IP}"
echo "==> Sending sample traffic to ${BASE_URL}..."

for i in $(seq 1 25); do
  curl -s -o /dev/null -w "app-a /status    -> %{http_code}\n" "${BASE_URL}/api/status"
  curl -s -o /dev/null -w "app-a /api/items -> %{http_code}\n" "${BASE_URL}/api/items"
  curl -s -o /dev/null -w "app-a /api/work  -> %{http_code}\n" "${BASE_URL}/api/work?ms=$((50 + i * 10))"
  curl -s -o /dev/null -w "app-b /status    -> %{http_code}\n" "${BASE_URL}/app-b/api/status"
  curl -s -o /dev/null -w "app-b /events    -> %{http_code}\n" "${BASE_URL}/app-b/api/events"

  if (( i % 5 == 0 )); then
    curl -s -o /dev/null -w "app-a /api/error -> %{http_code}\n" "${BASE_URL}/api/error"
    curl -s -o /dev/null -w "app-b /api/error -> %{http_code}\n" "${BASE_URL}/app-b/api/error"
  fi
done

echo "==> Done! Wait 1-2 minutes for Cloud Logging -> BigQuery streaming inserts."
