# Troubleshooting Scenario (Assessment Deliverable)

> **Instructions:** Replace or update this document with the exact issue you encounter during your live Cloud Shell deployment. Below is a template plus two common real-world scenarios observed in this exact GKE + BigQuery setup.

---

## Scenario Template

### 1. Issue Summary
* **Component:** *(e.g., Cloud Logging BigQuery Sink / GKE Ingress / Pod Scheduling)*
* **Symptom:** *(What error message or unexpected behavior appeared?)*

### 2. Root Cause Investigation
* Commands run to diagnose (`kubectl describe ...`, `gcloud logging sinks describe ...`, `bq ls ...`).
* Underlying cause identified.

### 3. Resolution & Verification
* Exact fix applied (Terraform / Kubernetes manifest / IAM change).
* Verification command & result proving the issue was resolved.

---

## Common Issues Reference (If You Hit One During Deployment)

### Case A: Cloud Logging Sink Created, But No Tables Appear in BigQuery
* **Symptom:** `terraform apply` succeeds, traffic hits `web-app-a`, yet `gke_observability_logs.stdout` does not exist in BigQuery.
* **Root Cause:** Either (1) the sink's `writer_identity` service account lacks `roles/bigquery.dataEditor` on the dataset, or (2) `use_partitioned_tables` was enabled and no matching `k8s_container` log with namespace `web-apps` had been ingested yet (BigQuery tables are created lazily on first matching log entry).
* **Resolution:** Verify IAM on the dataset (`bq show --format=prettyjson gke_observability_logs`), send traffic with `./scripts/generate_traffic.sh`, and wait 1–2 minutes for Cloud Logging streaming inserts.

### Case B: Pods Stuck in `Pending` (`Insufficient cpu` / `Insufficient memory`)
* **Symptom:** After deploying `web-app-a` and `web-app-b`, `kubectl -n web-apps get pods` shows pods in `Pending` state.
* **Root Cause:** On small Free-Tier nodes (`e2-small`, 2 GB RAM), GKE system pods (`kube-dns`, `fluentbit`, `metrics-server`) consume a substantial portion of allocatable memory/CPU; overly large pod `resources.requests` prevent scheduling.
* **Resolution:** Inspect with `kubectl -n web-apps describe pod <pod-name>`, tune container requests (`cpu: 50m`, `memory: 96Mi` as configured in `k8s/web-app-a.yaml`), or increase `node_count_per_cluster` / `node_machine_type` in `terraform/terraform.tfvars`.
