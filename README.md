# GCP Multi-Cluster GKE & Observability POC

End-to-end GCP Proof-of-Concept built for **Google Cloud Shell** and **GCP Free Trial / Free-Tier-friendly** execution, covering:
- **Terraform IaC** ([`terraform/`](terraform/versions.tf)): Custom VPC, multi-region GKE clusters (`us-central1-a` & `us-east1-b`), Workload Identity (for apps & Grafana), Secret Manager, Artifact Registry, Cloud Logging → BigQuery sinks, and optional Cloud Armor / Binary Authorization / Cloud NAT toggles.
- **Two Stateless Multi-Pod Web Apps** ([`apps/web-app-a/`](apps/web-app-a/app.py), [`apps/web-app-b/`](apps/web-app-b/app.py)): Structured JSON logging, `/healthz` & `/readyz` probes (with `?simulate=unhealthy` test support), `/api/status` runtime telemetry, Secret Manager integration, latency simulation, and controlled `/api/error` endpoints.
- **Kubernetes Manifests** ([`k8s/`](k8s/ingress.yaml)): Deployments, ConfigMaps, Workload Identity ServiceAccounts, HPA (`2–5` replicas), container-native NEGs, GCE Ingress, keyless Grafana deployment ([`k8s/grafana.yaml`](k8s/grafana.yaml)), plus reference Multi-Cluster Ingress YAML.
- **Observability & Analytics** ([`observability/`](observability/bigquery_queries.sql)): BigQuery schema documentation, sample log-analysis SQL queries, and a 6-panel Grafana dashboard ([`grafana-dashboard.json`](observability/grafana-dashboard.json)) backed by BigQuery + Cloud Monitoring.
- **CI/CD Pipeline** ([`.github/workflows/deploy.yml`](.github/workflows/deploy.yml)): Automated build & multi-cluster rolling rollout via GitHub Actions + Workload Identity Federation (OIDC).
- **Documentation & Scripts**:
  - [Complete Project Report & Validation Evidence (PDF)](docs/GCP_POC_Document.pdf) | [Word (.docx)](docs/GCP_POC_Document.docx)
  - [Architecture & Design Rationale](docs/architecture.md)
  - [Google Cloud Shell Step-by-Step Guide](docs/step-by-step-guide.md)
  - [Troubleshooting Scenarios](docs/troubleshooting-scenario.md)
  - [BigQuery Schema](observability/bigquery_schema.md)
  - [Cloud Shell Build Script](scripts/cloudshell_build_and_prepare.sh) | [K8s Deploy Script](scripts/deploy_k8s.sh) | [Keyless Grafana Script](scripts/deploy_grafana.sh) | [Traffic Generator](scripts/generate_traffic.sh)

## Quick Start (Google Cloud Shell)
```bash
export PROJECT_ID="your-gcp-project-id"
gcloud config set project "$PROJECT_ID"
gcloud services enable cloudresourcemanager.googleapis.com serviceusage.googleapis.com iam.googleapis.com && sleep 20
sed "s/your-gcp-project-id/${PROJECT_ID}/g" terraform/terraform.tfvars.example > terraform/terraform.tfvars
cd terraform && terraform init && terraform apply -auto-approve && cd ..
chmod +x scripts/*.sh && ./scripts/cloudshell_build_and_prepare.sh "$PROJECT_ID" us-central1
./scripts/deploy_k8s.sh
./scripts/deploy_grafana.sh "$PROJECT_ID"
```
See [`docs/step-by-step-guide.md`](docs/step-by-step-guide.md) for full instructions, Cloud Build IAM notes, Web Preview Grafana access, and complete cleanup (`terraform destroy`).
