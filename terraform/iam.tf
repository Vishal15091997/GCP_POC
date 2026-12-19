# Least-privilege Service Account for GKE worker nodes
resource "google_service_account" "gke_nodes" {
  account_id   = "gke-poc-nodes-sa"
  display_name = "GKE POC Worker Nodes Service Account"

  depends_on = [google_project_service.required]
}

locals {
  gke_node_roles = toset([
    "roles/logging.logWriter",
    "roles/monitoring.metricWriter",
    "roles/monitoring.viewer",
    "roles/artifactregistry.reader",
    "roles/cloudtrace.agent",
  ])
}

resource "google_project_iam_member" "gke_nodes_roles" {
  for_each = local.gke_node_roles

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.gke_nodes.email}"
}

# Workload Identity Service Accounts for Web App A and Web App B
resource "google_service_account" "web_app_a" {
  account_id   = "web-app-a-sa"
  display_name = "Web App A Workload Identity SA"

  depends_on = [google_project_service.required]
}

resource "google_service_account" "web_app_b" {
  account_id   = "web-app-b-sa"
  display_name = "Web App B Workload Identity SA"

  depends_on = [google_project_service.required]
}

resource "google_project_iam_member" "web_app_a_trace" {
  project = var.project_id
  role    = "roles/cloudtrace.agent"
  member  = "serviceAccount:${google_service_account.web_app_a.email}"
}

resource "google_project_iam_member" "web_app_b_trace" {
  project = var.project_id
  role    = "roles/cloudtrace.agent"
  member  = "serviceAccount:${google_service_account.web_app_b.email}"
}

# Service Account for Cloud-Hosted Grafana to query BigQuery & Cloud Monitoring
resource "google_service_account" "grafana_reader" {
  account_id   = "grafana-observability-sa"
  display_name = "Grafana Cloud BigQuery & Monitoring Reader"

  depends_on = [google_project_service.required]
}

locals {
  grafana_roles = toset([
    "roles/bigquery.dataViewer",
    "roles/bigquery.jobUser",
    "roles/monitoring.viewer",
  ])
}

resource "google_project_iam_member" "grafana_reader_roles" {
  for_each = local.grafana_roles

  project = var.project_id
  role    = each.value
  member  = "serviceAccount:${google_service_account.grafana_reader.email}"
}

# Optional Dev & SRE IAM role examples (Section 1: Governance)
resource "google_project_iam_member" "dev_viewer" {
  count = var.dev_member != "" ? 1 : 0

  project = var.project_id
  role    = "roles/container.developer"
  member  = var.dev_member
}

resource "google_project_iam_member" "sre_admin" {
  count = var.sre_member != "" ? 1 : 0

  project = var.project_id
  role    = "roles/monitoring.editor"
  member  = var.sre_member
}
