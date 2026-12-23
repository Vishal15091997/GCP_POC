locals {
  primary_location   = var.enable_regional_clusters ? var.primary_region : var.primary_zone
  secondary_location = var.enable_regional_clusters ? var.secondary_region : var.secondary_zone
}

resource "google_container_cluster" "primary" {
  name     = "gke-primary-cluster"
  location = local.primary_location

  network    = google_compute_network.vpc.id
  subnetwork = google_compute_subnetwork.gke_primary.id

  remove_default_node_pool = true
  initial_node_count       = 1
  deletion_protection      = false

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods-primary"
    services_secondary_range_name = "services-primary"
  }

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
    managed_prometheus {
      enabled = false
    }
  }

  dynamic "private_cluster_config" {
    for_each = var.enable_private_nodes ? [1] : []
    content {
      enable_private_nodes    = true
      enable_private_endpoint = false
      master_ipv4_cidr_block  = "172.16.0.0/28"
    }
  }

  dynamic "binary_authorization" {
    for_each = var.enable_binary_authorization ? [1] : []
    content {
      evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
    }
  }

  depends_on = [google_project_service.required]
}

resource "google_container_node_pool" "primary_web_pool" {
  name       = "web-workloads-pool"
  location   = local.primary_location
  cluster    = google_container_cluster.primary.name
  node_count = var.node_count_per_cluster

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = var.node_machine_type
    disk_size_gb    = 30
    disk_type       = "pd-standard"
    spot            = var.use_spot_nodes
    service_account = google_service_account.gke_nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    tags            = ["gke-poc-node"]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}

# Cluster 2 (Secondary / DR Region)
resource "google_container_cluster" "secondary" {
  count = var.enable_secondary_cluster ? 1 : 0

  name     = "gke-secondary-cluster"
  location = local.secondary_location

  network    = google_compute_network.vpc.id
  subnetwork = google_compute_subnetwork.gke_secondary[0].id

  remove_default_node_pool = true
  initial_node_count       = 1
  deletion_protection      = false

  ip_allocation_policy {
    cluster_secondary_range_name  = "pods-secondary"
    services_secondary_range_name = "services-secondary"
  }

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  logging_config {
    enable_components = ["SYSTEM_COMPONENTS", "WORKLOADS"]
  }

  monitoring_config {
    enable_components = ["SYSTEM_COMPONENTS"]
    managed_prometheus {
      enabled = false
    }
  }

  dynamic "private_cluster_config" {
    for_each = var.enable_private_nodes ? [1] : []
    content {
      enable_private_nodes    = true
      enable_private_endpoint = false
      master_ipv4_cidr_block  = "172.16.1.0/28"
    }
  }

  dynamic "binary_authorization" {
    for_each = var.enable_binary_authorization ? [1] : []
    content {
      evaluation_mode = "PROJECT_SINGLETON_POLICY_ENFORCE"
    }
  }

  depends_on = [google_project_service.required]
}

resource "google_container_node_pool" "secondary_web_pool" {
  count = var.enable_secondary_cluster ? 1 : 0

  name       = "web-workloads-pool"
  location   = local.secondary_location
  cluster    = google_container_cluster.secondary[0].name
  node_count = var.node_count_per_cluster

  management {
    auto_repair  = true
    auto_upgrade = true
  }

  node_config {
    machine_type    = var.node_machine_type
    disk_size_gb    = 30
    disk_type       = "pd-standard"
    spot            = var.use_spot_nodes
    service_account = google_service_account.gke_nodes.email
    oauth_scopes    = ["https://www.googleapis.com/auth/cloud-platform"]
    tags            = ["gke-poc-node"]

    workload_metadata_config {
      mode = "GKE_METADATA"
    }
  }
}

# Workload Identity bindings (K8s SA -> GCP SA) created after GKE workload pool exists
resource "google_service_account_iam_member" "web_app_a_wi" {
  service_account_id = google_service_account.web_app_a.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[web-apps/web-app-a-ksa]"

  depends_on = [google_container_cluster.primary]
}

resource "google_service_account_iam_member" "web_app_b_wi" {
  service_account_id = google_service_account.web_app_b.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[web-apps/web-app-b-ksa]"

  depends_on = [google_container_cluster.primary]
}

resource "google_service_account_iam_member" "grafana_wi" {
  service_account_id = google_service_account.grafana_reader.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[web-apps/grafana-ksa]"

  depends_on = [google_container_cluster.primary]
}
