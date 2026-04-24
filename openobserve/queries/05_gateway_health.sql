-- ============================================================
-- 05_GATEWAY_HEALTH.SQL
-- Power BI On-Premise Gateway — Overall Health & Throughput
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- SOURCE PATH FIELD: "source" = log file path from Fluent Bit.
--   GatewayEngine.log  → query execution throughput / errors
--   GatewayManager.log → service lifecycle, cloud connectivity
--   GatewayTelemetry.log → performance counters, diagnostics
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Gateway health summary — last 1 hour (all sources)
-- ------------------------------------------------------------
SELECT
    source,
    COUNT(*) AS total_events,
    COUNT(CASE WHEN status = 'Success' THEN 1 END) AS successful,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failed,
    ROUND(
        100.0 * COUNT(CASE WHEN status = 'Success' THEN 1 END) / NULLIF(COUNT(*), 0),
        1
    ) AS success_rate_pct,
    ROUND(AVG(duration_ms)) AS avg_duration_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.95)) AS p95_duration_ms,
    MAX(concurrent_queries) AS peak_concurrent_queries
FROM "powerbi"
WHERE _timestamp >= now() - interval '1 hour'
GROUP BY source
ORDER BY source;


-- ------------------------------------------------------------
-- Q2: Per-node health grouped by source path (last 24h)
-- ------------------------------------------------------------
SELECT
    gateway_id,
    source,
    COUNT(*) AS total_queries,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failures,
    ROUND(
        100.0 * COUNT(CASE WHEN status = 'Success' THEN 1 END) / NULLIF(COUNT(*), 0),
        1
    ) AS success_rate_pct,
    ROUND(AVG(duration_ms)) AS avg_duration_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.95)) AS p95_duration_ms,
    MAX(concurrent_queries) AS peak_concurrent
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
GROUP BY gateway_id, source
ORDER BY failures DESC;


-- ------------------------------------------------------------
-- Q3: Query throughput per minute — GatewayEngine source (3h)
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) AS minute_bucket,
    source,
    COUNT(*) AS queries_per_minute,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failures_per_minute
FROM "powerbi"
WHERE _timestamp >= now() - interval '3 hours'
  AND source ILIKE '%GatewayEngine%'
GROUP BY minute_bucket, source
ORDER BY minute_bucket ASC;


-- ------------------------------------------------------------
-- Q4: Success / failure rate by hour and source path (last 48h)
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(*) AS total,
    COUNT(CASE WHEN status = 'Success' THEN 1 END) AS success,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failure,
    ROUND(
        100.0 * COUNT(CASE WHEN status = 'Failure' THEN 1 END) / NULLIF(COUNT(*), 0),
        1
    ) AS failure_pct
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC, source;


-- ------------------------------------------------------------
-- Q5: Log volume by severity and source path (last 24h)
-- ------------------------------------------------------------
SELECT
    source,
    level,
    COUNT(*) AS log_count,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY source), 1) AS pct_within_source
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
GROUP BY source, level
ORDER BY source, log_count DESC;


-- ------------------------------------------------------------
-- Q6: Gateway restart / service events — GatewayManager source
--     Restarts kill in-flight queries; Manager log owns this.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    message,
    level
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
  AND source ILIKE '%GatewayManager%'
  AND (
      message ILIKE '%gateway started%'
      OR message ILIKE '%gateway stopped%'
      OR message ILIKE '%service started%'
      OR message ILIKE '%shutting down%'
      OR message ILIKE '%restart%'
      OR message ILIKE '%initializ%'
  )
ORDER BY _timestamp DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q7: Peak concurrency alarm — GatewayEngine source
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    concurrent_queries,
    message
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND concurrent_queries > 10
ORDER BY concurrent_queries DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q8: Data source utilisation — query count per source (24h)
--     Engine log only — that's where query events are recorded.
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    source,
    COUNT(*) AS query_count,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failures,
    ROUND(AVG(duration_ms)) AS avg_duration_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
GROUP BY datasource_name, datasource_type, source
ORDER BY query_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q9: Queries per hour by gateway node and source path (7 days)
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    gateway_id,
    source,
    COUNT(*) AS queries
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
GROUP BY hour_bucket, gateway_id, source
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q10: Warning trend by source path (leading failure indicator)
--      WARN in Manager = cloud connectivity degradation.
--      WARN in Engine = data source slowness or capacity.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(CASE WHEN level = 'WARN' OR level = 'WARNING' THEN 1 END) AS warnings,
    COUNT(CASE WHEN level = 'ERROR' OR level = 'CRITICAL' THEN 1 END) AS errors
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC, source;


-- ------------------------------------------------------------
-- Q11: GatewayTelemetry log — all events (last 24h)
--      Telemetry log contains diagnostic counters and metrics.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    level,
    message
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayTelemetry%'
ORDER BY _timestamp DESC
LIMIT 200;
