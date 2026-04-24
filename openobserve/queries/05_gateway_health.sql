-- ============================================================
-- 05_GATEWAY_HEALTH.SQL
-- Power BI On-Premise Gateway — Overall Health & Throughput
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Gateway health summary — last 1 hour
--     One-shot dashboard overview panel.
-- ------------------------------------------------------------
SELECT
    COUNT(*) AS total_queries,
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
WHERE _timestamp >= now() - interval '1 hour';


-- ------------------------------------------------------------
-- Q2: Per-node health (useful for gateway cluster setups)
-- ------------------------------------------------------------
SELECT
    gateway_id,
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
GROUP BY gateway_id
ORDER BY failures DESC;


-- ------------------------------------------------------------
-- Q3: Query throughput (queries per minute, last 3 hours)
--     Detect sudden drops in throughput (gateway stalled).
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) AS minute_bucket,
    COUNT(*) AS queries_per_minute,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failures_per_minute
FROM "powerbi"
WHERE _timestamp >= now() - interval '3 hours'
GROUP BY minute_bucket
ORDER BY minute_bucket ASC;


-- ------------------------------------------------------------
-- Q4: Success / failure rate by hour (last 48h)
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    COUNT(*) AS total,
    COUNT(CASE WHEN status = 'Success' THEN 1 END) AS success,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failure,
    ROUND(
        100.0 * COUNT(CASE WHEN status = 'Failure' THEN 1 END) / NULLIF(COUNT(*), 0),
        1
    ) AS failure_pct
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
GROUP BY hour_bucket
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q5: Log volume by severity level (last 24h)
--     Abnormal WARNING/ERROR growth = early degradation signal.
-- ------------------------------------------------------------
SELECT
    level,
    COUNT(*) AS log_count,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_total
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
GROUP BY level
ORDER BY log_count DESC;


-- ------------------------------------------------------------
-- Q6: Gateway restart / service events
--     Unexpected restarts cause in-flight query failures.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    gateway_id,
    message,
    level
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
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
-- Q7: Peak concurrency alarm check
--     > 10 concurrent queries often signals scheduling issues.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    gateway_id,
    concurrent_queries,
    message
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND concurrent_queries > 10
ORDER BY concurrent_queries DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q8: Data source utilisation — query count per source (24h)
--     Which sources drive the most gateway load?
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    COUNT(*) AS query_count,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failures,
    ROUND(AVG(duration_ms)) AS avg_duration_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
GROUP BY datasource_name, datasource_type
ORDER BY query_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q9: Queries per hour by gateway node (last 7 days)
--     Useful for capacity planning and node load balancing.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    gateway_id,
    COUNT(*) AS queries
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
GROUP BY hour_bucket, gateway_id
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q10: Warning log trend (leading indicator of failure)
--      WARN messages often appear before errors escalate.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    COUNT(CASE WHEN level = 'WARN' OR level = 'WARNING' THEN 1 END) AS warnings,
    COUNT(CASE WHEN level = 'ERROR' OR level = 'CRITICAL' THEN 1 END) AS errors
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
GROUP BY hour_bucket
ORDER BY hour_bucket ASC;
