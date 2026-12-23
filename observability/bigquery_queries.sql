-- ============================================================================
-- Sample BigQuery SQL Queries for GKE Observability & Grafana Dashboard
-- Dataset: <PROJECT_ID>.gke_observability_logs
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. GRAFANA PANEL 1: Application Error Rates Over Time (%)
--    Calculates total requests, 5xx/ERROR count, and error rate % per 5-min bucket.
-- ----------------------------------------------------------------------------
SELECT
  TIMESTAMP_TRUNC(timestamp, MINUTE) AS time,
  COALESCE(jsonPayload.app, resource.labels.container_name) AS app_name,
  COUNT(*) AS total_requests,
  COUNTIF(severity IN ('ERROR', 'CRITICAL') OR SAFE_CAST(jsonPayload.status_code AS INT64) >= 500) AS error_count,
  ROUND(
    SAFE_DIVIDE(
      COUNTIF(severity IN ('ERROR', 'CRITICAL') OR SAFE_CAST(jsonPayload.status_code AS INT64) >= 500) * 100.0,
      COUNT(*)
    ),
    2
  ) AS error_rate_pct
FROM
  `gke_observability_logs.stdout`
WHERE
  timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
  AND resource.type = 'k8s_container'
  AND jsonPayload.path IS NOT NULL
GROUP BY
  time,
  app_name
ORDER BY
  time ASC;


-- ----------------------------------------------------------------------------
-- 2. GRAFANA PANEL 2: Pod Restart Counts by Namespace
--    Filters strictly to genuine pod crash/restart reasons and excludes
--    cluster/node-level events that do not belong to a Kubernetes namespace.
-- ----------------------------------------------------------------------------
SELECT
  resource.labels.namespace_name AS namespace,
  COUNTIF(
    jsonPayload.reason IN ('BackOff', 'CrashLoopBackOff', 'OOMKilling', 'Evicted')
  ) AS pod_restarts,
  COUNTIF(
    jsonPayload.reason IN ('Unhealthy', 'FailedScheduling', 'FailedMount', 'Killing')
    OR severity IN ('WARNING', 'ERROR')
  ) AS warning_events
FROM
  `gke_observability_logs.events`
WHERE
  timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
  AND resource.labels.namespace_name IS NOT NULL
GROUP BY
  namespace
ORDER BY
  pod_restarts DESC,
  warning_events DESC;


-- ----------------------------------------------------------------------------
-- 3. GRAFANA PANEL 3: Request Latency Percentiles (p50, p95, p99) in ms
--    Uses APPROX_QUANTILES over jsonPayload.latency_ms emitted by web-app-a & b.
-- ----------------------------------------------------------------------------
WITH latencies AS (
  SELECT
    TIMESTAMP_TRUNC(timestamp, MINUTE) AS time,
    COALESCE(jsonPayload.app, resource.labels.container_name) AS app_name,
    SAFE_CAST(jsonPayload.latency_ms AS FLOAT64) AS latency_ms
  FROM
    `gke_observability_logs.stdout`
  WHERE
    timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
    AND jsonPayload.latency_ms IS NOT NULL
)
SELECT
  time,
  app_name,
  ROUND(APPROX_QUANTILES(latency_ms, 100)[OFFSET(50)], 2) AS p50_ms,
  ROUND(APPROX_QUANTILES(latency_ms, 100)[OFFSET(95)], 2) AS p95_ms,
  ROUND(APPROX_QUANTILES(latency_ms, 100)[OFFSET(99)], 2) AS p99_ms
FROM
  latencies
GROUP BY
  time,
  app_name
ORDER BY
  time ASC;


-- ----------------------------------------------------------------------------
-- 4. GRAFANA PANEL 4 (BigQuery Fallback): Pod & Cluster Traffic / Error Volume
--    Note: Live CPU & Memory utilization trends are plotted in Grafana using the
--    Google Cloud Monitoring data source (kubernetes.io/container/cpu/core_usage_time
--    and kubernetes.io/container/memory/used_bytes) included in grafana-dashboard.json.
--    This BigQuery query complements it with per-cluster request throughput.
-- ----------------------------------------------------------------------------
SELECT
  TIMESTAMP_TRUNC(timestamp, MINUTE) AS time,
  resource.labels.cluster_name AS cluster_name,
  resource.labels.container_name AS app_name,
  COUNT(*) AS requests_per_min
FROM
  `gke_observability_logs.stdout`
WHERE
  timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
  AND jsonPayload.method IS NOT NULL
GROUP BY
  time,
  cluster_name,
  app_name
ORDER BY
  time ASC;


-- ----------------------------------------------------------------------------
-- 5. SAMPLE LOG ANALYSIS QUERIES (Assessment Deliverable)
-- ----------------------------------------------------------------------------

-- 5a. Top Failing Endpoints & Error Types across both GKE clusters
SELECT
  resource.labels.cluster_name AS cluster_name,
  COALESCE(jsonPayload.app, resource.labels.container_name) AS app_name,
  jsonPayload.path AS endpoint,
  SAFE_CAST(jsonPayload.status_code AS INT64) AS status_code,
  jsonPayload.error_type AS error_type,
  COUNT(*) AS occurrences
FROM
  `gke_observability_logs.stdout`
WHERE
  timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 7 DAY)
  AND (severity = 'ERROR' OR SAFE_CAST(jsonPayload.status_code AS INT64) >= 500)
GROUP BY
  cluster_name,
  app_name,
  endpoint,
  status_code,
  error_type
ORDER BY
  occurrences DESC
LIMIT 25;

-- 5b. HTTP Load Balancer 5xx & Edge Latency Analysis
SELECT
  TIMESTAMP_TRUNC(timestamp, HOUR) AS hour_bucket,
  httpRequest.requestMethod AS method,
  httpRequest.status AS http_status,
  COUNT(*) AS request_count
FROM
  `gke_observability_logs.requests`
WHERE
  timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 7 DAY)
  AND resource.type = 'http_load_balancer'
GROUP BY
  hour_bucket,
  method,
  http_status
ORDER BY
  hour_bucket DESC,
  request_count DESC;

-- 5c. Pod Scheduling / Node Health Diagnostic Query
SELECT
  timestamp,
  resource.labels.cluster_name AS cluster_name,
  resource.labels.namespace_name AS namespace,
  resource.labels.pod_name AS pod_name,
  severity,
  textPayload
FROM
  `gke_observability_logs.events`
WHERE
  timestamp >= TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 24 HOUR)
  AND severity IN ('WARNING', 'ERROR')
ORDER BY
  timestamp DESC
LIMIT 50;
