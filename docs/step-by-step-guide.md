# Step-by-Step Deployment Guide (Google Cloud Shell)

This guide walks through deploying the entire POC from **Google Cloud Shell** (no local Docker, `terraform`, or `kubectl` installation required).

---

## Prerequisites
* A GCP Project with Billing enabled (GCP `$300` Free Trial recommended).
* A free **Grafana Cloud** account ([grafana.com](https://grafana.com/)).

---

## Step 1: Open Google Cloud Shell & Clone Repository
1. Open the [Google Cloud Console](https://console.cloud.google.com/) and click the **Activate Cloud Shell** icon (`>_`).
2. Clone or upload this repository into Cloud Shell:
   ```bash
   git clone <YOUR_REPO_URL>
   cd GCP_POC
   ```
3. Set your active GCP Project ID:
   ```bash
   export PROJECT_ID="your-gcp-project-id"
   gcloud config set project "$PROJECT_ID"
   ```

---

## Step 2: Provision Infrastructure with Terraform
Create `terraform/terraform.tfvars` from the template and review any feature flags (for example, `enable_secondary_cluster = false` to test a single cluster under the Always Free control-plane credit, or `enable_cloud_armor = true` to enable WAF):
```bash
sed "s/your-gcp-project-id/${PROJECT_ID}/g" terraform/terraform.tfvars.example > terraform/terraform.tfvars
cd terraform
terraform init
terraform plan
terraform apply -auto-approve
cd ..
```
Provisioning 1–2 GKE clusters typically takes **8–12 minutes**. When finished, note the outputs (`artifact_registry_url`, `bigquery_dataset`, `grafana_reader_gsa`).

---

## Step 3: Build & Push Container Images via Cloud Build
Run the helper script to build and push `web-app-a` and `web-app-b` into the Artifact Registry repository created by Terraform:
```bash
chmod +x scripts/*.sh
./scripts/cloudshell_build_and_prepare.sh "$PROJECT_ID" us-central1
```

---

## Step 4: Deploy Applications to GKE Cluster(s)
Return to the repository root and run:
```bash
cd ..
./scripts/deploy_k8s.sh
```
Wait 3–5 minutes for the GCE External Ingress to obtain an IP address:
```bash
kubectl -n web-apps get ingress web-apps-ingress -w
```
Verify both web applications respond:
```bash
export INGRESS_IP=$(kubectl -n web-apps get ingress web-apps-ingress -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
curl "http://${INGRESS_IP}/"
curl "http://${INGRESS_IP}/api/items"
curl "http://${INGRESS_IP}/app-b/api/status"
```

---

## Step 5: Generate Sample Traffic & Verify BigQuery Log Export
Generate normal requests, simulated latency, and controlled HTTP 500 errors:
```bash
./scripts/generate_traffic.sh "$INGRESS_IP"
```
After ~1–2 minutes, verify logs landed in BigQuery:
```bash
bq query --use_legacy_sql=false \
  "SELECT COUNT(*) AS log_rows FROM \`${PROJECT_ID}.gke_observability_logs.stdout\`"
```
Run the sample queries from [`observability/bigquery_queries.sql`](../observability/bigquery_queries.sql) in the **BigQuery Studio** UI and take a screenshot for your assessment deliverables.

---

## Step 6: Connect Grafana Cloud & Import Dashboard
1. Create a service account JSON key for Grafana (delete the key file after uploading to Grafana Cloud):
   ```bash
   gcloud iam service-accounts keys create grafana-sa-key.json \
     --iam-account="grafana-observability-sa@${PROJECT_ID}.iam.gserviceaccount.com"
   ```
   Download `grafana-sa-key.json` via Cloud Shell (`More -> Download`), then remove it from Cloud Shell (`rm grafana-sa-key.json`).
2. In **Grafana Cloud**:
   * **Connections -> Add new connection -> Google BigQuery**: Upload `grafana-sa-key.json`, set Default Project to `$PROJECT_ID`.
   * **Connections -> Add new connection -> Google Cloud Monitoring**: Upload `grafana-sa-key.json`.
   * **Dashboards -> New -> Import**: Upload [`observability/grafana-dashboard.json`](../observability/grafana-dashboard.json) and select your BigQuery + Cloud Monitoring data sources.
3. Capture screenshots of the populated **Grafana Dashboard** (showing all panels) and your **accessible web app endpoint**.

---

## Step 7: Clean Up (Avoid Ongoing Credit Burn)
Once you have collected all screenshots and query outputs:
```bash
kubectl -n web-apps delete ingress web-apps-ingress || true
cd terraform
terraform destroy -auto-approve
```
