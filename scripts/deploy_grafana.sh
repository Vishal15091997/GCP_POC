#!/usr/bin/env bash
set -euo pipefail

# Deploys keyless Grafana inside GKE using Workload Identity (no JSON key required).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_ID="${1:-$(gcloud config get-value project 2>/dev/null)}"

if [[ -z "${PROJECT_ID}" || "${PROJECT_ID}" == "(unset)" ]]; then
  echo "Usage: $0 <GCP_PROJECT_ID>"
  exit 1
fi

tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

sed \
  -e "s|\${DS_BIGQUERY}|gcp-bigquery|g" \
  -e "s|\${DS_CLOUD_MONITORING}|gcp-monitoring|g" \
  -e "s|your-gcp-project-id|${PROJECT_ID}|g" \
  "${REPO_ROOT}/observability/grafana-dashboard.json" > "${tmp_dir}/gcp-observability.json"

sed "s|__PROJECT_ID__|${PROJECT_ID}|g" "${REPO_ROOT}/k8s/grafana.yaml" > "${tmp_dir}/grafana.yaml"

echo "==> Applying namespace and Grafana dashboard ConfigMap..."
kubectl apply -f "${REPO_ROOT}/k8s/namespaces.yaml"
kubectl -n web-apps create configmap grafana-dashboard-json \
  --from-file=gcp-observability.json="${tmp_dir}/gcp-observability.json" \
  --dry-run=client -o yaml | kubectl apply -f -

echo "==> Deploying keyless Grafana with Workload Identity..."
kubectl apply -f "${tmp_dir}/grafana.yaml"
kubectl -n web-apps rollout status deployment/grafana --timeout=240s

echo "==> Grafana is ready! Open it via Cloud Shell Web Preview (port 3000):"
echo "    kubectl -n web-apps port-forward svc/grafana-svc 3000:80"
