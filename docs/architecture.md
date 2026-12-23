# End-to-End Architecture & Design Rationale

## 1. Architecture Overview

This project implements a multi-region GKE web application platform on Google Cloud Platform (GCP) with Workload Identity security, GitHub Actions CI/CD, centralized logging to BigQuery, and keyless Grafana observability.

```mermaid
flowchart TB
    User["External Customer / Browser"] -->|"HTTP Request"| LB["Google Cloud External HTTP(S) Load Balancer<br/>(Optional Cloud Armor WAF)"]

    subgraph VPC["Custom VPC: gcp-poc-vpc (GLOBAL Routing)"]
        direction LR
        subgraph Primary["Cluster 1: gke-primary-cluster (us-central1-a)"]
            Ing1["GKE Ingress Controller (NEG)"]
            SvcA1["Service: web-app-a-svc"]
            SvcB1["Service: web-app-b-svc"]
            PodsA1["web-app-a Pods (2..5, HPA)"]
            PodsB1["web-app-b Pods (2..5, HPA)"]
            Grafana["Keyless Grafana Pod<br/>(Workload Identity + BigQuery Plugin)"]
            Ing1 --> SvcA1 --> PodsA1
            Ing1 --> SvcB1 --> PodsB1
        end

        subgraph Secondary["Cluster 2: gke-secondary-cluster (us-east1-b)"]
            Ing2["GKE Ingress Controller (NEG)"]
            SvcA2["Service: web-app-a-svc"]
            SvcB2["Service: web-app-b-svc"]
            PodsA2["web-app-a Pods (2..5, HPA)"]
            PodsB2["web-app-b Pods (2..5, HPA)"]
            Ing2 --> SvcA2 --> PodsA2
            Ing2 --> SvcB2 --> PodsB2
        end
    end

    LB -->|"Network Endpoint Groups"| Ing1
    LB -.->|"DR / Multi-Region Ingress"| Ing2

    PodsA1 -->|"Workload Identity"| SM["Secret Manager<br/>(web-app-a-api-secret)"]
    Primary -->|"System & Workload Logs"| CL["Cloud Logging"]
    Secondary -->|"System & Workload Logs"| CL
    Primary -->|"Container & Node Metrics"| CM["Cloud Monitoring"]
    Secondary -->|"Container & Node Metrics"| CM

    CL -->|"Log Sinks (App + Cluster)"| BQ["BigQuery Dataset:<br/>gke_observability_logs"]
    BQ -->|"Workload Identity SQL Queries"| Grafana
    CM -->|"Workload Identity Metrics"| Grafana
```

---

## 2. Customer Traffic End-to-End Flow

```mermaid
sequenceDiagram
    participant C as Customer
    participant GLB as Cloud External Load Balancer
    participant ING as GKE Ingress (NEG)
    participant SVC as K8s Service (ClusterIP)
    participant POD as App Pod (web-app-a / b)
    participant LOG as Cloud Logging -> BigQuery

    C->>GLB: GET /api/status or /app-b/api/status
    GLB->>ING: Route via Container-native NEG
    ING->>SVC: Forward to Kubernetes Service
    SVC->>POD: Load balance across healthy Pod replicas
    POD->>LOG: Emit structured JSON stdout log (latency_ms, status_code, app)
    POD-->>C: HTTP 200 JSON / HTML Response
```

---

## 3. Section-by-Section Design & Free-Tier Adaptations

| Section | Target Enterprise Design | Implemented in POC (Free-Trial / Free-Tier Friendly) | Rationale |
| :--- | :--- | :--- | :--- |
| **1. Governance & Networking** | Folder -> Project, Shared VPC, IAM for Dev/Ops/SRE/CI-CD, Cloud NAT | Single Project VPC (`gcp-poc-vpc`), segmented subnets (`gke-primary-subnet`, `gke-secondary-subnet`, `ops-monitoring-subnet`), least-privilege SAs, GitHub Actions OIDC deployer SA, optional Dev/SRE bindings | Personal GCP accounts or isolated trial projects omit Folders/Shared VPC. Public GKE nodes skip Cloud NAT hourly charges (`enable_private_nodes = false` by default). |
| **2. GKE Clusters** | Two Regional GKE clusters (`us-central1`, `us-east1`) | Two Zonal GKE Standard clusters (`us-central1-a`, `us-east1-b`) with `e2-small` Spot VMs (`enable_secondary_cluster` toggleable) | Always Free gives `$74.40/mo` credit covering **one** zonal/Autopilot control plane. Zonal clusters avoid hitting strict Free Trial regional vCPU quotas (`3x` zones) while maintaining two-region symmetry. |
| **3. Applications & Ingress** | 2 stateless multi-pod apps, HPA, Multi-Cluster Ingress (MCI) / Anthos Service Mesh | `web-app-a` & `web-app-b` (`replicas: 2`, ConfigMaps, HPA `2..5` pods, `/healthz`, `/readyz`, `/api/status`), `maxUnavailable: 1, maxSurge: 0` rolling updates, container-native NEGs, GCE Ingress; MCI YAML in `k8s/multi-cluster-ingress/` | MCI and Cloud Service Mesh are paid GKE Enterprise features with no Always Free tier. `maxUnavailable: 1, maxSurge: 0` prevents surge-pod scheduling deadlocks on `e2-small` nodes while keeping an active replica serving traffic. |
| **4. Traffic Flow** | Cloud DNS -> Global HTTPS LB -> Cloud Armor -> NEG -> Service -> Pods | External HTTP Load Balancer -> Container-native NEG -> ClusterIP Service -> Pods | Container-native load balancing via NEGs eliminates extra `kube-proxy` node hops and lowers tail latency. |
| **5. Observability** | Cloud Logging -> BigQuery, Cloud Monitoring, Cloud-hosted Grafana (4+ panels), Trace/Error Reporting | Two Cloud Logging sinks (App + Cluster logs) -> Partitioned BigQuery dataset (`14-day` expiry); **6-panel** Grafana dashboard via keyless GKE Workload Identity (`k8s/grafana.yaml`) or Grafana Cloud (`observability/grafana-dashboard.json`) | Cloud Logging (`50 GiB/mo`) and BigQuery (`10 GB` storage, `1 TB/mo` queries) stay within Always Free limits. Running Grafana on GKE with Workload Identity avoids `constraints/iam.disableServiceAccountKeyCreation` restrictions while keeping `$0` SaaS/LB cost via `port-forward`. |
| **6. HA & DR** | Cross-regional clusters + Cloud SQL HA / Memorystore | Two-region clusters (`us-central1` + `us-east1`), rolling updates, stateless app design | Managed Cloud SQL HA & Memorystore add `~$50-$150+/mo` and are marked optional (*"can use"*) in the spec. Stateless apps keep DR clean and low-cost. |
| **7. Security** | Workload Identity, Secret Manager, Private GKE, Cloud Armor, Binary Auth | Workload Identity (for `web-app-a`, `web-app-b`, and `grafana`) + Secret Manager enabled by default; Private GKE, Cloud Armor, and Binary Authorization gated by Terraform flags; GitHub Actions OIDC WIF | Workload Identity eliminates long-lived JSON keys for both Secret Manager access and Grafana observability; Cloud Armor and Binary Authorization are paid add-ons skipped by default. |
| **8. IaC, CI/CD & Docs** | Terraform, Architecture diagram, Step-by-step guide, BigQuery schema & queries | Terraform (`terraform/`), K8s manifests (`k8s/`), GitHub Actions workflow (`.github/workflows/deploy.yml`), SQL (`observability/`), scripts (`scripts/`), and docs (`docs/`) | Reproducible end-to-end deployment from Google Cloud Shell and automated rolling updates from GitHub Actions. |
