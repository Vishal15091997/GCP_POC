# Step-by-Step Deployment Guide (Google Cloud Shell)

This guide walks through deploying the entire POC from **Google Cloud Shell**.

---

## Prerequisites
* A GCP Project with Billing enabled (GCP `$300` Free Trial recommended).
* *(Optional)* A free **Grafana Cloud** account ([grafana.com](https://grafana.com/)) if your GCP Organization allows service account JSON keys (otherwise use the built-in keyless GKE Grafana deployment in Step 6).

---

## Step 1: Open Google Cloud Shell, Clone Repo & Install Terraform
1. Open the [Google Cloud Console](https://console.cloud.google.com/) and click **Activate Cloud Shell** (`>_`).
2. Clone the repository and set your Project ID:
   ```bash
   git clone https://github.com/Vishal15091997/GCP_POC.git && cd GCP_POC
   export PROJECT_ID="your-gcp-project-id"
   gcloud config set project "$PROJECT_ID"
   ```
3. Install Terraform into `~/bin` (Cloud Shell no longer pre-installs `terraform`):
   ```bash
   mkdir -p ~/bin && wget -q https://releases.hashicorp.com/terraform/1.17.3/terraform_1.17.3_linux_amd64.zip -O /tmp/tf.zip && unzip -o /tmp/tf.zip -d ~/bin && rm /tmp/tf.zip && echo 'export PATH="$HOME/bin:$PATH"' >> ~/.bashrc && export PATH="$HOME/bin:$PATH" && terraform version
   ```

---

## Step 2: Bootstrap Required APIs & Provision Infrastructure with Terraform
Enable the bootstrap APIs first so Terraform can manage project services, then create `terraform.tfvars` and apply (~8–12 minutes for 2 GKE clusters):
```bash
gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com iam.googleapis.com && sleep 20
sed "s/your-gcp-project-id/${PROJECT_ID}/g" terraform/terraform.tfvars.example > terraform/terraform.tfvars
cd terraform && terraform init && terraform plan && terraform apply -auto-approve && cd ..
```
*(Optional: Set `enable_secondary_cluster = false` in `terraform/terraform.tfvars` to deploy only Cluster 1 under the Always Free control-plane credit.)*

---

## Step 3: Build & Push Container Images via Cloud Build
If your GCP project uses the default Compute Engine service account (`<PROJECT_NUMBER>-compute@developer.gserviceaccount.com`) for Cloud Build, grant it the required builder permissions first:
```bash
PROJECT_NUMBER=$(gcloud projects describe "$PROJECT_ID" --format="value(projectNumber)")
for r in roles/cloudbuild.builds.builder roles/storage.objectViewer roles/artifactregistry.writer roles/logging.logWriter; do gcloud projects add-iam-policy-binding "$PROJECT_ID" --member="serviceAccount:${PROJECT_NUMBER}-compute@developer.gserviceaccount.com" --role="$r" --quiet; done
```
Then build and push `web-app-a` and `web-app-b` into Artifact Registry:
```bash
chmod +x scripts/*.sh && ./scripts/cloudshell_build_and_prepare.sh "$PROJECT_ID" us-central1
```

---

## Step 4: Deploy Applications & Ingress to GKE Cluster(s)
```bash
./scripts/deploy_k8s.sh
```
Wait 3–5 minutes for the Google Cloud External Load Balancer IP to provision (`Ctrl+C` once `ADDRESS` appears):
```bash
kubectl -n web-apps get ingress web-apps-ingress -w
```
Verify both web applications respond with `HTTP 200`:
```bash
export INGRESS_IP=$(kubectl -n web-apps get ingress web-apps-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "Web App A: http://${INGRESS_IP}/" && echo "Web App B: http://${INGRESS_IP}/app-b"
curl -i "http://${INGRESS_IP}/api/status" && echo "" && curl -i "http://${INGRESS_IP}/app-b/api/status"
```

---

## Step 5: Generate Sample Traffic & Verify BigQuery Log Export
Generate normal requests, simulated latency, and controlled HTTP 500 errors, then check BigQuery after ~90 seconds:
```bash
./scripts/generate_traffic.sh "$INGRESS_IP" && sleep 90 && bq ls "${PROJECT_ID}:gke_observability_logs"
```
Verify row count and run the sample queries from [`observability/bigquery_queries.sql`](../observability/bigquery_queries.sql) in **BigQuery Studio**:
```bash
bq query --use_legacy_sql=false "SELECT COUNT(*) AS log_rows FROM \`${PROJECT_ID}.gke_observability_logs.stdout\`"
```

---

## Step 6: Launch Grafana Dashboard (Keyless Workload Identity — Recommended)
Because newer GCP organizations enforce `constraints/iam.disableServiceAccountKeyCreation`, the recommended path runs Grafana inside GKE bound to `grafana-observability-sa` via **Workload Identity** (zero JSON keys required):

```bash
gcloud container clusters get-credentials gke-primary-cluster --location us-central1-a --project "$PROJECT_ID" && ./scripts/deploy_grafana.sh "$PROJECT_ID"
```
Port-forward Grafana and open **Cloud Shell Web Preview → Change port → `3000`**:
```bash
kubectl -n web-apps port-forward svc/grafana-svc 3000:80
```
Open **Dashboards → GCP Multi-Cluster GKE Observability** (set time range to **Last 30 minutes** or **Last 3 hours**). All 6 panels (`Error Rate`, `Pod Restarts by Namespace`, `Latency p50/p95/p99`, `Container CPU`, `Container Memory`, `K8s Warnings & Scheduling Events`) are pre-provisioned.

*(Alternative — Grafana Cloud with JSON Key, if your Org Policy permits `iam.serviceAccountKeys.create`: generate a key for `grafana-observability-sa@${PROJECT_ID}.iam.gserviceaccount.com`, upload it to Grafana Cloud's Google BigQuery & Google Cloud Monitoring connections, import [`observability/grafana-dashboard.json`](../observability/grafana-dashboard.json), and set `GCP_PROJECT_ID` to `$PROJECT_ID`.)*

---

## Step 7: Optional CI/CD via GitHub Actions
[`.github/workflows/deploy.yml`](../.github/workflows/deploy.yml) automates Docker builds and zero-downtime rolling updates across both clusters on pushes to `main` (`apps/**`, `k8s/**`), using **Workload Identity Federation (OIDC)** and a SHA-256-compatible `git clone` checkout.

---

## Step 8: Clean Up (Avoid Ongoing Credit Burn)
Delete the Ingress on **both** clusters first so Google Cloud Load Balancers and NEGs clean up cleanly, then run `terraform destroy` and verify zero billable compute/network resources remain:
```bash
gcloud container clusters get-credentials gke-primary-cluster --location us-central1-a --project "$PROJECT_ID" && kubectl -n web-apps delete ingress web-apps-ingress --ignore-not-found && gcloud container clusters get-credentials gke-secondary-cluster --location us-east1-b --project "$PROJECT_ID" && kubectl -n web-apps delete ingress web-apps-ingress --ignore-not-found && sleep 90
cd terraform && terraform destroy -auto-approve && cd ..
gcloud container clusters list --project "$PROJECT_ID" && gcloud compute instances list --project "$PROJECT_ID" && gcloud compute forwarding-rules list --project "$PROJECT_ID" && gcloud compute addresses list --project "$PROJECT_ID"
```
