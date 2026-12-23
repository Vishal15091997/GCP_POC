# Troubleshooting Scenarios (Assessment Deliverable)

This document captures the real infrastructure, Kubernetes, CI/CD, and observability issues encountered while building and deploying this GCP POC, along with root-cause diagnostics and verified resolutions.

---

## Primary Scenario: Rolling Update Scheduling Deadlock on `e2-small` GKE Nodes

### 1. Issue Summary
* **Component:** Kubernetes Deployment Rolling Update (`k8s/web-app-a.yaml`, `k8s/web-app-b.yaml`) & GitHub Actions rollout check (`.github/workflows/deploy.yml`).
* **Symptom:** During a GitHub Actions deployment updating both applications on `gke-primary-cluster`, `kubectl rollout status` stalled for 180 seconds and failed:
  ```text
  Waiting for deployment "web-app-a" rollout to finish: 1 out of 2 new replicas have been updated...
  error: timed out waiting for the condition
  ```

### 2. Root Cause Investigation
1. Connected to the primary cluster and inspected nodes, pods, and pod events:
   ```bash
   gcloud container clusters get-credentials gke-primary-cluster --location us-central1-a
   kubectl get nodes
   kubectl -n web-apps get pods -o wide
   kubectl -n web-apps describe pod -l app=web-app-a | tail -n 35
   ```
2. **Observed state:**
   * All 4 existing pods (`2` × `web-app-a`, `2` × `web-app-b`) were `1/1 Running`.
   * Both new ReplicaSet pods (`web-app-a-84c85c5dd8-z6c4q` and `web-app-b-85cb889bc8-ccbxs`) were stuck in **`Pending`** with **`PodScheduled: False`** and `ReadinessGates: cloud.google.com/load-balancer-neg-ready`.
3. **Root cause:**
   * Free-tier-sized `e2-small` nodes (2 GiB RAM, shared vCPU) leave only enough allocatable capacity after GKE system pods (`kube-system`, `fluentbit`, `metrics-server`) for 4 application pods—not 6 pods simultaneously.
   * Both Deployments originally used `rollingUpdate: { maxUnavailable: 0, maxSurge: 1 }`. Kubernetes refused to terminate any old pod until a new surge pod became `Ready`, creating a resource deadlock.

### 3. Resolution & Verification
1. Updated `k8s/web-app-a.yaml` and `k8s/web-app-b.yaml`:
   * Changed strategy to `maxUnavailable: 1, maxSurge: 0` (stops 1 old pod first to free node capacity while keeping the second replica serving traffic, then rolls pods sequentially).
   * Lowered baseline requests to `cpu: 25m, memory: 64Mi` (keeping `250m / 256Mi` limits).
2. Increased `kubectl rollout status` timeout in `.github/workflows/deploy.yml` to `300s` to accommodate per-pod GKE NEG readiness gates.
3. **Verification:** Subsequent push (`2af6f88`) completed the rolling update across both `gke-primary-cluster` and `gke-secondary-cluster`, and `http://<INGRESS_IP>/api/status` returned `200 OK` with `"secret_manager": "loaded-via-workload-identity"`.

---

## Additional Issues Encountered & Resolved

### 1. Terraform Bootstrap `403 SERVICE_DISABLED` (`cloudresourcemanager.googleapis.com`)
* **Symptom:** Initial `terraform apply` failed with `Error 403: Cloud Resource Manager API has not been used in project ... before or it is disabled`.
* **Root Cause:** `terraform/apis.tf` uses `google_project_service` to enable APIs, which itself requires `cloudresourcemanager.googleapis.com` and `serviceusage.googleapis.com` to already be enabled on a fresh GCP project.
* **Resolution:** Bootstrapped those APIs once via `gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com iam.googleapis.com` before running `terraform apply`.

### 2. Cloud Build `403 storage.objects.get` on Default Compute Service Account
* **Symptom:** `gcloud builds submit` failed with `94715264467-compute@developer.gserviceaccount.com does not have storage.objects.get access` on `gs://<PROJECT_ID>_cloudbuild/...`.
* **Root Cause:** Newer GCP projects execute Cloud Build using the Compute Engine default service account instead of the legacy Cloud Build SA, and omit default Storage/Artifact Registry/Logging permissions.
* **Resolution:** Granted `roles/cloudbuild.builds.builder`, `roles/storage.objectViewer`, `roles/artifactregistry.writer`, and `roles/logging.logWriter` to `<PROJECT_NUMBER>-compute@developer.gserviceaccount.com`.

### 3. Service Account Key Creation Blocked (`constraints/iam.disableServiceAccountKeyCreation`) & Grafana Plugin Startup Loop
* **Symptom:** `gcloud iam service-accounts keys create` failed with `FAILED_PRECONDITION: constraints/iam.disableServiceAccountKeyCreation`. After switching to keyless Grafana inside GKE, `grafana-bigquery-datasource` `3.6.0` initially failed with `404 loading react/jsx-runtime` on `grafana:11.4.0`, and then `livenessProbe` restarted the pod (`RESTARTS: 3`) at 75s while the plugin was still installing on `grafana:latest`.
* **Root Cause:** Organizational policy blocked downloadable JSON keys; the latest BigQuery plugin required Grafana 12+ (`grafana:latest`); and `livenessProbe` (`30s + 3×15s = 75s`) fired before `GF_INSTALL_PLUGINS` finished extracting on an `e2-small` node.
* **Resolution:**
  1. Deployed Grafana inside GKE (`k8s/grafana.yaml`) bound via **Workload Identity** (`grafana-ksa` → `grafana-observability-sa`) using `authenticationType: gce`—zero JSON keys needed.
  2. Switched to `grafana/grafana:latest` with `strategy: type: Recreate`, `limits.cpu: 500m`, and a `startupProbe` (`/api/health`, up to `300s` before `livenessProbe` activates).
  3. All 6 Grafana panels (BigQuery + Cloud Monitoring) loaded live data.

### 4. GitHub Actions `actions/checkout@v4` SHA-256 Algorithm Mismatch
* **Symptom:** `actions/checkout@v4` failed with `fatal: mismatched algorithms: client sha1; server sha256`.
* **Root Cause:** The GitHub repository uses SHA-256 object format (64-char commit hashes), while `actions/checkout@v4` ran `git init` (SHA-1 default) before fetching.
* **Resolution:** Replaced `actions/checkout@v4` in `.github/workflows/deploy.yml` with `git clone --branch "${GITHUB_REF_NAME}" ...` + `git checkout "${GITHUB_SHA}"`, which automatically negotiates `sha256` object format from GitHub.
