resource "google_compute_network" "vpc" {
  name                    = "gcp-poc-vpc"
  auto_create_subnetworks = false
  routing_mode            = "GLOBAL"

  depends_on = [google_project_service.required]
}

resource "google_compute_subnetwork" "gke_primary" {
  name                     = "gke-primary-subnet"
  ip_cidr_range            = "10.10.0.0/20"
  region                   = var.primary_region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods-primary"
    ip_cidr_range = "10.100.0.0/16"
  }

  secondary_ip_range {
    range_name    = "services-primary"
    ip_cidr_range = "10.101.0.0/20"
  }
}

resource "google_compute_subnetwork" "gke_secondary" {
  count = var.enable_secondary_cluster ? 1 : 0

  name                     = "gke-secondary-subnet"
  ip_cidr_range            = "10.20.0.0/20"
  region                   = var.secondary_region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true

  secondary_ip_range {
    range_name    = "pods-secondary"
    ip_cidr_range = "10.102.0.0/16"
  }

  secondary_ip_range {
    range_name    = "services-secondary"
    ip_cidr_range = "10.103.0.0/20"
  }
}

resource "google_compute_subnetwork" "ops_subnet" {
  name                     = "ops-monitoring-subnet"
  ip_cidr_range            = "10.30.0.0/24"
  region                   = var.primary_region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true
}

resource "google_compute_firewall" "allow_internal" {
  name    = "gcp-poc-allow-internal"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["0-65535"]
  }
  allow {
    protocol = "udp"
    ports    = ["0-65535"]
  }
  allow {
    protocol = "icmp"
  }

  source_ranges = ["10.0.0.0/8"]
}

resource "google_compute_firewall" "allow_health_checks" {
  name    = "gcp-poc-allow-gfe-healthchecks"
  network = google_compute_network.vpc.name

  allow {
    protocol = "tcp"
    ports    = ["80", "443", "8080"]
  }

  source_ranges = ["35.191.0.0/16", "130.211.0.0/22"]
  target_tags   = ["gke-poc-node"]
}

# Optional Cloud NAT (only created if enable_private_nodes = true)
resource "google_compute_router" "primary_nat_router" {
  count = var.enable_private_nodes ? 1 : 0

  name    = "gcp-poc-primary-router"
  region  = var.primary_region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "primary_nat" {
  count = var.enable_private_nodes ? 1 : 0

  name                               = "gcp-poc-primary-nat"
  router                             = google_compute_router.primary_nat_router[0].name
  region                             = var.primary_region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

resource "google_compute_router" "secondary_nat_router" {
  count = var.enable_private_nodes && var.enable_secondary_cluster ? 1 : 0

  name    = "gcp-poc-secondary-router"
  region  = var.secondary_region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "secondary_nat" {
  count = var.enable_private_nodes && var.enable_secondary_cluster ? 1 : 0

  name                               = "gcp-poc-secondary-nat"
  router                             = google_compute_router.secondary_nat_router[0].name
  region                             = var.secondary_region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}
