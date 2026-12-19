# End-to-End Architecture & Design Rationale

## 1. Architecture Overview

This project implements a multi-region/multi-cluster GKE web application platform on Google Cloud Platform (GCP) with centralized logging, BigQuery log analytics, and Cloud-hosted Grafana visualization.

```mermaid
flowchart TB
    User["External Customer / Browser"] -->|"HTTP(S) Request"| LB["Google Cloud External HTTP(S) Load Balancer<br/>(Optional Cloud Armor WAF)"]

    subgraph VPC["Custom VPC: gcp-poc-vpc (GLOBAL Routing)"]
        direction LR
        subgraph Primary["Cluster 1: gke-primary-cluster (us-central1-a)"]
            Ing1["GKE Ingress Controller (NEG)"]
            SvcA1["Service: web-app-a-svc"]
            SvcB1["Service: web-app-b-svc"]
            PodsA1["web-app-a Pods (2..5, HPA)"]
            PodsB1["web-app-b Pods (2..5, HPA)"]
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
    LB -.->|"DR / Multi-Cluster Failover"| Ing2

    PodsA1 -->|"Workload Identity"| SM["Secret Manager<br/>(web-app-a-api-secret)"]
    Primary -->|"System & Workload Logs"| CL["Cloud Logging"]
    Secondary -->|"System & Workload Logs"| CL
    Primary -->|"Container & Node Metrics"| CM["Cloud Monitoring"]
    Secondary -->|"Container & Node Metrics"| CM

    CL -->|"Log Sinks (App + Cluster)"| BQ["BigQuery Dataset:<br/>gke_observability_logs"]
    BQ -->|"SQL Queries (Error Rate, Latency p50/p95/p99, Restarts)"| Grafana["Grafana Cloud (Free Tier)"]
    CM -->|"CPU / Memory Utilization"| Grafana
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

    C->>GLB: GET /api/items or /app-b/api/status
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
| **1. Governance & Networking** | Folder -> Project, Shared VPC, IAM for Dev/Ops/SRE, Cloud NAT | Single Project VPC (`gcp-poc-vpc`), segmented subnets (`gke-primary-subnet`, `gke-secondary-subnet`, `ops-monitoring-subnet`), least-privilege SAs, optional Dev/SRE bindings | Personal GCP accounts lack a Google Workspace/Cloud Identity Organization (so Folders & Shared VPC cannot be created). Public GKE nodes skip Cloud NAT hourly charges (`enable_private_nodes = false` by default). |
| **2. GKE Clusters** | Two Regional GKE clusters (`us-central1`, `us-east1`) | Two Zonal GKE Standard clusters (`us-central1-a`, `us-east1-b`) with `e2-small` Spot VMs (`enable_secondary_cluster` toggleable) | Always Free gives `$74.40/mo` credit covering **one** zonal/Autopilot control plane. Zonal clusters avoid hitting strict Free Trial regional vCPU quotas (`3x` zones) while demonstrating multi-region symmetry. |
| **3. Applications & Ingress** | 2 stateless multi-pod apps, HPA, Multi-Cluster Ingress (MCI) / Anthos Service Mesh | `web-app-a` & `web-app-b` with `replicas: 2`, ConfigMaps, HPA (`2..5` pods), container-native NEGs, and GCE Ingress; MCI YAML provided in `k8s/multi-cluster-ingress/` | MCI and Cloud Service Mesh are paid GKE Enterprise features with no Always Free tier. Standard GCE Ingress per cluster provides a working external endpoint on Free Trial while preserving the MCI reference manifest. |
| **4. Traffic Flow** | Cloud DNS -> Global HTTPS LB -> Cloud Armor -> NEG -> Service -> Pods | External HTTP Load Balancer -> Container-native NEG -> ClusterIP Service -> Pods | Container-native load balancing via NEGs eliminates extra `kube-proxy` node hops and lowers tail latency. |
| **5. Observability** | Cloud Logging -> BigQuery, Cloud Monitoring, Grafana Cloud (4+ panels), Trace/Error Reporting | Two Cloud Logging sinks (App + Cluster logs) -> Partitioned BigQuery dataset (`14-day` expiry); 5-panel Grafana Cloud dashboard | Cloud Logging (`50 GiB/mo`), BigQuery (`10 GB` storage, `1 TB/mo` queries), and Grafana Cloud Free (`10k` metrics, BigQuery plugin) are all `$0` within free limits. |
| **6. HA & DR** | Cross-regional clusters + Cloud SQL HA / Memorystore | Two-region clusters (`us-central1` + `us-east1`), rolling updates (`maxUnavailable: 0`), stateless design | Managed Cloud SQL HA & Memorystore add `~$50-$150+/mo` and are marked optional (*"can use"*) in the spec. Stateless apps keep DR clean and low-cost. |
| **7. Security** | Workload Identity, Secret Manager, Private GKE, Cloud Armor, Binary Auth | Workload Identity + Secret Manager enabled by default; Private GKE, Cloud Armor, and Binary Authorization gated by Terraform boolean flags | Workload Identity is free and Secret Manager has a small free allowance; Cloud Armor (`~$5+/mo`) and Binary Authorization (`~$12/cluster/mo`) are paid add-ons skipped by default. |
| **8. IaC & Docs** | Terraform, Architecture diagram, Step-by-step guide, BigQuery schema & queries | Full Terraform (`terraform/`), K8s manifests (`k8s/`), SQL (`observability/`), scripts (`scripts/`), and docs (`docs/`) | Reproducible end-to-end deployment directly from Google Cloud Shell. |
