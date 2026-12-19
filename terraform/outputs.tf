output "vpc_name" {
  description = "VPC network name"
  value       = google_compute_network.vpc.name
}

output "artifact_registry_url" {
  description = "Artifact Registry Docker repository base URL"
  value       = "${var.primary_region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.apps_repo.repository_id}"
}

output "primary_cluster_name" {
  description = "Primary GKE cluster name"
  value       = google_container_cluster.primary.name
}

output "primary_cluster_location" {
  description = "Primary GKE cluster location"
  value       = google_container_cluster.primary.location
}

output "secondary_cluster_name" {
  description = "Secondary GKE cluster name (if enabled)"
  value       = var.enable_secondary_cluster ? google_container_cluster.secondary[0].name : "disabled"
}

output "secondary_cluster_location" {
  description = "Secondary GKE cluster location (if enabled)"
  value       = var.enable_secondary_cluster ? google_container_cluster.secondary[0].location : "disabled"
}

output "web_app_a_gsa" {
  description = "GCP Service Account for Web App A Workload Identity"
  value       = google_service_account.web_app_a.email
}

output "web_app_b_gsa" {
  description = "GCP Service Account for Web App B Workload Identity"
  value       = google_service_account.web_app_b.email
}

output "grafana_reader_gsa" {
  description = "GCP Service Account for Cloud-hosted Grafana BigQuery/Monitoring access"
  value       = google_service_account.grafana_reader.email
}

output "bigquery_dataset" {
  description = "BigQuery dataset receiving Cloud Logging exports"
  value       = "${var.project_id}.${google_bigquery_dataset.gke_logs.dataset_id}"
}

output "secret_manager_secret_id" {
  description = "Secret Manager secret ID for Web App A"
  value       = google_secret_manager_secret.app_api_secret.secret_id
}
