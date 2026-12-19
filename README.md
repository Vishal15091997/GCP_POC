# GCP Multi-Cluster GKE & Observability POC

End-to-end GCP Proof-of-Concept built for **Google Cloud Shell** and **GCP Free Trial / Free-Tier-friendly** execution, covering:
- **Terraform IaC** ([`terraform/`](terraform/versions.tf)): Custom VPC, multi-region GKE clusters (`us-central1` & `us-east1`), Workload Identity, Secret Manager, Artifact Registry, Cloud Logging → BigQuery sinks, and optional Cloud Armor / Binary Authorization / Cloud NAT toggles.
- **Two Stateless Multi-Pod Web Apps** ([`apps/web-app-a/`](apps/web-app-a/app.py), [`apps/web-app-b/`](apps/web-app-b/app.py)): Structured JSON logging, `/healthz` & `/readyz` probes, latency simulation, and controlled `/api/error` endpoints.
- **Kubernetes Manifests** ([`k8s/`](k8s/ingress.yaml)): Deployments, ConfigMaps, Workload Identity ServiceAccounts, HPA (`2–5` replicas), container-native NEGs, GCE Ingress, plus reference Multi-Cluster Ingress YAML.
- **Observability & Analytics** ([`observability/`](observability/bigquery_queries.sql)): BigQuery schema documentation, sample log-analysis SQL queries, and an importable 5-panel Grafana Cloud dashboard ([`grafana-dashboard.json`](observability/grafana-dashboard.json)).
- **Documentation & Scripts**:
  - [Architecture & Design Rationale](docs/architecture.md)
  - [Google Cloud Shell Step-by-Step Guide](docs/step-by-step-guide.md)
  - [Troubleshooting Scenario Guide](docs/troubleshooting-scenario.md)
  - [BigQuery Schema](observability/bigquery_schema.md)
  - [Cloud Shell Build Script](scripts/cloudshell_build_and_prepare.sh) | [K8s Deploy Script](scripts/deploy_k8s.sh) | [Traffic Generator](scripts/generate_traffic.sh)

## Quick Start (Google Cloud Shell)
```bash
export PROJECT_ID="your-gcp-project-id"
sed "s/your-gcp-project-id/${PROJECT_ID}/g" terraform/terraform.tfvars.example > terraform/terraform.tfvars
cd terraform && terraform init && terraform apply && cd ..
chmod +x scripts/*.sh && ./scripts/cloudshell_build_and_prepare.sh "$PROJECT_ID" us-central1
./scripts/deploy_k8s.sh
```
See [`docs/step-by-step-guide.md`](docs/step-by-step-guide.md) for full instructions, Grafana Cloud setup, and cleanup (`terraform destroy`).
