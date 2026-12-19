#!/usr/bin/env bash
set -euo pipefail

# Run this script inside Google Cloud Shell from the repository root.
PROJECT_ID="${1:-$(gcloud config get-value project 2>/dev/null)}"
REGION="${2:-us-central1}"

if [[ -z "${PROJECT_ID}" || "${PROJECT_ID}" == "(unset)" ]]; then
  echo "Usage: $0 <GCP_PROJECT_ID> [REGION]"
  exit 1
fi

echo "==> Using Project: ${PROJECT_ID}, Region: ${REGION}"
gcloud config set project "${PROJECT_ID}"

echo "==> Creating terraform.tfvars from template (if missing)..."
if [[ ! -f terraform/terraform.tfvars ]]; then
  sed "s/your-gcp-project-id/${PROJECT_ID}/g" terraform/terraform.tfvars.example > terraform/terraform.tfvars
  echo "Created terraform/terraform.tfvars — review flags before running terraform apply."
fi

echo "==> Ensuring Artifact Registry & Cloud Build APIs are enabled..."
gcloud services enable artifactregistry.googleapis.com cloudbuild.googleapis.com

REPO_URL="${REGION}-docker.pkg.dev/${PROJECT_ID}/gcp-poc-apps"
if ! gcloud artifacts repositories describe gcp-poc-apps --location="${REGION}" >/dev/null 2>&1; then
  echo "Artifact Registry 'gcp-poc-apps' not found. Run 'terraform apply' first so Terraform manages the repository."
  echo "Creating 'gcp-poc-apps' now; if you run Terraform afterwards, import it with:"
  echo "  terraform -chdir=terraform import google_artifact_registry_repository.apps_repo projects/${PROJECT_ID}/locations/${REGION}/repositories/gcp-poc-apps"
  gcloud artifacts repositories create gcp-poc-apps \
    --repository-format=docker \
    --location="${REGION}" \
    --description="Container images for Web App A and Web App B"
fi

echo "==> Building and pushing web-app-a via Cloud Build..."
gcloud builds submit apps/web-app-a \
  --tag "${REPO_URL}/web-app-a:1.0.0"

echo "==> Building and pushing web-app-b via Cloud Build..."
gcloud builds submit apps/web-app-b \
  --tag "${REPO_URL}/web-app-b:1.0.0"

echo "==> Build complete! Next steps:"
echo "  cd terraform && terraform init && terraform plan && terraform apply"
