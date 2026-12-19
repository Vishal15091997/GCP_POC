locals {
  base_apis = [
    "compute.googleapis.com",
    "container.googleapis.com",
    "logging.googleapis.com",
    "monitoring.googleapis.com",
    "bigquery.googleapis.com",
    "secretmanager.googleapis.com",
    "artifactregistry.googleapis.com",
    "cloudbuild.googleapis.com",
    "cloudtrace.googleapis.com",
    "iam.googleapis.com",
  ]

  optional_apis = var.enable_binary_authorization ? ["binaryauthorization.googleapis.com"] : []
  enabled_apis  = toset(concat(local.base_apis, local.optional_apis))
}

resource "google_project_service" "required" {
  for_each = local.enabled_apis

  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}
