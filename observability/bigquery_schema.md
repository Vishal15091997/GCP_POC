# BigQuery Schema for Cloud Logging GKE Export

Cloud Logging sinks configured with `use_partitioned_tables = true` export logs into dataset `gke_observability_logs` as date-partitioned tables (`DAY (field: timestamp)`) grouped by Cloud Logging `logName` suffix:

| BigQuery Table | Cloud Logging Source | Key Use Cases |
| :--- | :--- | :--- |
| `stdout` | Container `stdout` logs (`k8s_container`) | Structured app JSON logs (`app`, `latency_ms`, `status_code`, `path`) |
| `stderr` | Container `stderr` logs (`k8s_container`) | Gunicorn worker errors, stack traces, startup failures |
| `events` | Kubernetes cluster events (`k8s_cluster`, `k8s_pod`, `k8s_node`) | `BackOff`, `CrashLoopBackOff`, `OOMKilling`, `Evicted`, `FailedScheduling`, `Killing` |
| `requests` | GKE Ingress / HTTP Load Balancer (`http_load_balancer`) | Edge latency, HTTP status codes, client IPs, backend latencies |

---

## Core Column Schema (Shared Cloud Logging Export Structure)

| Column | Type | Mode | Description |
| :--- | :--- | :--- | :--- |
| `logName` | `STRING` | `NULLABLE` | Full Cloud Logging log stream identifier |
| `resource` | `RECORD` | `NULLABLE` | Monitored resource metadata |
| `resource.type` | `STRING` | `NULLABLE` | e.g., `k8s_container`, `k8s_pod`, `k8s_node`, `http_load_balancer` |
| `resource.labels.project_id` | `STRING` | `NULLABLE` | GCP project ID |
| `resource.labels.location` | `STRING` | `NULLABLE` | Cluster zone or region (e.g., `us-central1-a`) |
| `resource.labels.cluster_name` | `STRING` | `NULLABLE` | GKE cluster name (`gke-primary-cluster` / `gke-secondary-cluster`) |
| `resource.labels.namespace_name` | `STRING` | `NULLABLE` | Kubernetes namespace (`web-apps`, `kube-system`; `NULL` for node/cluster events) |
| `resource.labels.pod_name` | `STRING` | `NULLABLE` | Kubernetes Pod name |
| `resource.labels.container_name` | `STRING` | `NULLABLE` | Container name (`web-app-a` / `web-app-b`) |
| `timestamp` | `TIMESTAMP` | `NULLABLE` | Event timestamp (UTC) — partition key (`DAY`) |
| `receiveTimestamp` | `TIMESTAMP` | `NULLABLE` | Time received by Cloud Logging |
| `severity` | `STRING` | `NULLABLE` | `INFO`, `WARNING`, `ERROR`, `CRITICAL` |
| `insertId` | `STRING` | `NULLABLE` | Unique log entry ID |
| `textPayload` | `STRING` | `NULLABLE` | Unstructured log line (when log is plain text) |
| `jsonPayload` | `RECORD` | `NULLABLE` | BigQuery `STRUCT` of auto-discovered JSON fields (`stdout` & `events`) |
| `jsonPayload.app` | `STRING` | `NULLABLE` | Application name (`web-app-a` / `web-app-b`) |
| `jsonPayload.cluster` | `STRING` | `NULLABLE` | Logical cluster name |
| `jsonPayload.method` | `STRING` | `NULLABLE` | HTTP method (`GET`, `POST`, etc.) |
| `jsonPayload.path` | `STRING` | `NULLABLE` | Request URI path |
| `jsonPayload.status_code` | `INT64` | `NULLABLE` | HTTP status code returned by Flask/Gunicorn |
| `jsonPayload.latency_ms` | `FLOAT64` | `NULLABLE` | Application request processing latency in milliseconds |
| `jsonPayload.error_type` | `STRING` | `NULLABLE` | Error classification for simulated/real exceptions |
| `jsonPayload.reason` | `STRING` | `NULLABLE` | Kubernetes event reason in `events` table (`BackOff`, `Unhealthy`, `FailedScheduling`, `Killing`, etc.) |
| `httpRequest` | `RECORD` | `NULLABLE` | Standard Cloud Logging HTTP request structure |
| `httpRequest.status` | `INT64` | `NULLABLE` | HTTP status code |
| `httpRequest.latency` | `STRING` | `NULLABLE` | Request latency duration string (e.g., `0.0421s`) |
| `httpRequest.requestMethod` | `STRING` | `NULLABLE` | HTTP method |
| `httpRequest.requestUrl` | `STRING` | `NULLABLE` | Requested URL |

> **SQL Note:** Because Cloud Logging exports `jsonPayload` as a BigQuery `RECORD` (`STRUCT`) rather than a raw JSON string column, query nested fields directly (e.g., `jsonPayload.reason` instead of `JSON_VALUE(jsonPayload.reason)`).
>
> **Cost Tip (Always Free Tier):** Partitioning by `timestamp` plus a 14-day `default_table_expiration_ms` keeps query scans small (well under the 1 TB/month Always Free query limit and 10 GB storage limit).
