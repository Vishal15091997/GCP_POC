#!/usr/bin/env bash
set -euo pipefail

# Deploys Kubernetes manifests to Primary (and optional Secondary) GKE clusters.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TF_DIR="${REPO_ROOT}/terraform"

PROJECT_ID="$(gcloud config get-value project)"
ARTIFACT_REGISTRY="$(terraform -chdir="${TF_DIR}" output -raw artifact_registry_url)"
PRIMARY_CLUSTER="$(terraform -chdir="${TF_DIR}" output -raw primary_cluster_name)"
PRIMARY_LOCATION="$(terraform -chdir="${TF_DIR}" output -raw primary_cluster_location)"
SECONDARY_CLUSTER="$(terraform -chdir="${TF_DIR}" output -raw secondary_cluster_name)"
SECONDARY_LOCATION="$(terraform -chdir="${TF_DIR}" output -raw secondary_cluster_location)"

deploy_to_cluster() {
  local cluster_name="$1"
  local cluster_location="$2"

  echo "==> Fetching credentials for ${cluster_name} (${cluster_location})..."
  gcloud container clusters get-credentials "${cluster_name}" \
    --location "${cluster_location}" \
    --project "${PROJECT_ID}"

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  cp -r "${REPO_ROOT}/k8s/"* "${tmp_dir}/"

  for file in "${tmp_dir}/web-app-a.yaml" "${tmp_dir}/web-app-b.yaml"; do
    sed -i \
      -e "s|__PROJECT_ID__|${PROJECT_ID}|g" \
      -e "s|__ARTIFACT_REGISTRY__|${ARTIFACT_REGISTRY}|g" \
      -e "s|__CLUSTER_NAME__|${cluster_name}|g" \
      "${file}"
  done

  echo "==> Applying Kubernetes manifests to ${cluster_name}..."
  kubectl apply -f "${tmp_dir}/namespaces.yaml"
  kubectl apply -f "${tmp_dir}/web-app-a.yaml"
  kubectl apply -f "${tmp_dir}/web-app-b.yaml"
  kubectl apply -f "${tmp_dir}/ingress.yaml"

  rm -rf "${tmp_dir}"
  kubectl -n web-apps get pods,svc,hpa,ingress
}

deploy_to_cluster "${PRIMARY_CLUSTER}" "${PRIMARY_LOCATION}"

if [[ "${SECONDARY_CLUSTER}" != "disabled" ]]; then
  deploy_to_cluster "${SECONDARY_CLUSTER}" "${SECONDARY_LOCATION}"
fi

echo "==> Note: GCE Ingress external IP takes ~3-5 minutes to provision."
echo "    Check status with: kubectl -n web-apps get ingress web-apps-ingress -w"
