# Artifact Registry for container images
resource "google_artifact_registry_repository" "apps_repo" {
  location      = var.primary_region
  repository_id = "gcp-poc-apps"
  description   = "Container images for Web App A and Web App B"
  format        = "DOCKER"

  cleanup_policies {
    id     = "keep-recent-images"
    action = "KEEP"
    most_recent_versions {
      keep_count = 5
    }
  }

  depends_on = [google_project_service.required]
}

# Secret Manager for Web App A (Section 7)
resource "google_secret_manager_secret" "app_api_secret" {
  secret_id = "web-app-a-api-secret"

  replication {
    auto {}
  }

  depends_on = [google_project_service.required]
}

resource "google_secret_manager_secret_version" "app_api_secret_v1" {
  secret      = google_secret_manager_secret.app_api_secret.id
  secret_data = var.app_api_secret_value
}

resource "google_secret_manager_secret_iam_member" "web_app_a_secret_access" {
  secret_id = google_secret_manager_secret.app_api_secret.id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${google_service_account.web_app_a.email}"
}

# Optional Cloud Armor WAF Policy (Section 7 - skipped by default for Free Tier)
resource "google_compute_security_policy" "waf_policy" {
  count = var.enable_cloud_armor ? 1 : 0

  name        = "gcp-poc-cloud-armor-waf"
  description = "Basic WAF and rate limiting policy for GKE Ingress"

  rule {
    action   = "deny(403)"
    priority = "1000"
    match {
      expr {
        expression = "evaluatePreconfiguredWaf('sqli-v33-stable') || evaluatePreconfiguredWaf('xss-v33-stable')"
      }
    }
    description = "Block basic SQLi and XSS attacks"
  }

  rule {
    action   = "throttle"
    priority = "2000"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
    rate_limit_options {
      conform_action = "allow"
      exceed_action  = "deny(429)"
      rate_limit_threshold {
        count        = 200
        interval_sec = 60
      }
    }
    description = "Basic per-IP rate limiting"
  }

  rule {
    action   = "allow"
    priority = "2147483647"
    match {
      versioned_expr = "SRC_IPS_V1"
      config {
        src_ip_ranges = ["*"]
      }
    }
    description = "Default allow rule"
  }
}

# Optional Binary Authorization Policy (Section 7 - skipped by default for Free Tier)
resource "google_binary_authorization_policy" "policy" {
  count = var.enable_binary_authorization ? 1 : 0

  admission_whitelist_patterns {
    name_pattern = "${var.primary_region}-docker.pkg.dev/${var.project_id}/${google_artifact_registry_repository.apps_repo.repository_id}/*"
  }

  default_admission_rule {
    evaluation_mode  = "ALWAYS_DENY"
    enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"
  }

  depends_on = [google_project_service.required]
}
