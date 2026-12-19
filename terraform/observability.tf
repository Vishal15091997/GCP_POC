# BigQuery Dataset for Cloud Logging Export (Always Free: 10 GB storage, 1 TB queries/mo)
resource "google_bigquery_dataset" "gke_logs" {
  dataset_id                  = "gke_observability_logs"
  friendly_name               = "GKE Observability Logs"
  description                 = "Centralized application and GKE cluster logs exported from Cloud Logging"
  location                    = var.bigquery_location
  default_table_expiration_ms = var.bigquery_table_expiration_days * 86400000
  delete_contents_on_destroy  = true

  depends_on = [google_project_service.required]
}

# Sink 1: Application Logs (web-app-a & web-app-b containers)
resource "google_logging_project_sink" "app_logs_to_bq" {
  name        = "gke-app-logs-to-bigquery"
  destination = "bigquery.googleapis.com/projects/${var.project_id}/datasets/${google_bigquery_dataset.gke_logs.dataset_id}"

  filter = <<-EOT
    resource.type="k8s_container"
    resource.labels.namespace_name="web-apps"
  EOT

  unique_writer_identity = true

  bigquery_options {
    use_partitioned_tables = true
  }
}

# Sink 2: GKE Cluster Logs (control plane, nodes, pods, events, HTTP LB)
resource "google_logging_project_sink" "cluster_logs_to_bq" {
  name        = "gke-cluster-logs-to-bigquery"
  destination = "bigquery.googleapis.com/projects/${var.project_id}/datasets/${google_bigquery_dataset.gke_logs.dataset_id}"

  filter = <<-EOT
    resource.type="k8s_cluster" OR
    resource.type="k8s_node" OR
    resource.type="k8s_pod" OR
    resource.type="http_load_balancer"
  EOT

  unique_writer_identity = true

  bigquery_options {
    use_partitioned_tables = true
  }
}

# Grant both Cloud Logging sink writers permission to insert into BigQuery
resource "google_bigquery_dataset_iam_member" "app_sink_writer" {
  dataset_id = google_bigquery_dataset.gke_logs.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = google_logging_project_sink.app_logs_to_bq.writer_identity
}

resource "google_bigquery_dataset_iam_member" "cluster_sink_writer" {
  dataset_id = google_bigquery_dataset.gke_logs.dataset_id
  role       = "roles/bigquery.dataEditor"
  member     = google_logging_project_sink.cluster_logs_to_bq.writer_identity
}
