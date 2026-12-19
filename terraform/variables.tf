variable "project_id" {
  description = "Existing GCP Project ID to deploy the POC into."
  type        = string
}

variable "primary_region" {
  description = "Primary GCP region (default: us-central1)."
  type        = string
  default     = "us-central1"
}

variable "primary_zone" {
  description = "Primary GCP zone for zonal GKE cluster (keeps control plane within Always Free credit)."
  type        = string
  default     = "us-central1-a"
}

variable "secondary_region" {
  description = "Secondary GCP region for Cluster 2 / DR."
  type        = string
  default     = "us-east1"
}

variable "secondary_zone" {
  description = "Secondary GCP zone for Cluster 2."
  type        = string
  default     = "us-east1-b"
}

variable "enable_secondary_cluster" {
  description = "Deploy Cluster 2 in us-east1. Set false to keep a single Always-Free-eligible control plane."
  type        = bool
  default     = true
}

variable "enable_regional_clusters" {
  description = "Use regional GKE clusters instead of zonal. False is recommended for Free Tier / Trial quotas."
  type        = bool
  default     = false
}

variable "node_machine_type" {
  description = "Compute Engine machine type for GKE worker nodes."
  type        = string
  default     = "e2-small"
}

variable "node_count_per_cluster" {
  description = "Number of worker nodes per cluster (or per zone if regional)."
  type        = number
  default     = 2
}

variable "use_spot_nodes" {
  description = "Use Spot VMs for GKE nodes to reduce Free Trial credit burn by ~60-80%."
  type        = bool
  default     = true
}

variable "enable_private_nodes" {
  description = "Enable private GKE nodes + Cloud NAT. False skips Cloud NAT cost for Free Tier."
  type        = bool
  default     = false
}

variable "enable_cloud_armor" {
  description = "Provision Cloud Armor WAF policy (paid per policy/rule; skip in Always Free)."
  type        = bool
  default     = false
}

variable "enable_binary_authorization" {
  description = "Enable Binary Authorization policy on GKE (paid per cluster/hr; skip in Free Tier)."
  type        = bool
  default     = false
}

variable "bigquery_location" {
  description = "BigQuery dataset location."
  type        = string
  default     = "US"
}

variable "bigquery_table_expiration_days" {
  description = "Days before partitioned log tables expire (keeps storage under 10 GB Always Free limit)."
  type        = number
  default     = 14
}

variable "app_api_secret_value" {
  description = "Demo secret value stored in Secret Manager for Web App A."
  type        = string
  sensitive   = true
  default     = "gcp-poc-demo-secret-value"
}

variable "dev_member" {
  description = "Optional IAM member for Dev role (e.g., user:dev@example.com). Leave empty to skip."
  type        = string
  default     = ""
}

variable "sre_member" {
  description = "Optional IAM member for Ops/SRE role (e.g., user:sre@example.com). Leave empty to skip."
  type        = string
  default     = ""
}
