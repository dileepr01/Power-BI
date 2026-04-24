-- ============================================================
-- 02_PERFORMANCE_ANALYSIS.SQL
-- Power BI On-Premise Gateway — Slow Query & Latency Analysis
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- SOURCE PATH FIELD: "source" = full log file path from Fluent Bit.
-- Performance / duration data lives in GatewayEngine.log.
-- All queries below default-filter to the Engine source path.
--
-- duration_ms      = total end-to-end query time
-- spooler_duration_ms = time waiting in gateway queue
-- mashup_duration_ms  = time in Power Query / M engine
-- backend time    = duration_ms - spooler_duration_ms - mashup_duration_ms
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Queries exceeding 60 seconds — GatewayEngine source only
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    query_id,
    duration_ms,
    spooler_duration_ms,
    mashup_duration_ms,
    status,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms > 60000
ORDER BY duration_ms DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q2: P50 / P95 / P99 latency by data source and source path
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    source,
    COUNT(*) AS query_count,
    ROUND(AVG(duration_ms)) AS avg_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.50)) AS p50_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.95)) AS p95_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.99)) AS p99_ms,
    MAX(duration_ms) AS max_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms IS NOT NULL
  AND status = 'Success'
GROUP BY datasource_name, datasource_type, source
ORDER BY p95_ms DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q3: Average query duration trend (hourly, last 48h) by source
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(*) AS query_count,
    ROUND(AVG(duration_ms)) AS avg_duration_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.95)) AS p95_ms,
    MAX(duration_ms) AS max_duration_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms IS NOT NULL
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q4: Top 10 slowest datasets — GatewayEngine source (last 24h)
-- ------------------------------------------------------------
SELECT
    dataset_id,
    datasource_name,
    source,
    COUNT(*) AS refresh_count,
    ROUND(AVG(duration_ms)) AS avg_duration_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.95)) AS p95_ms,
    MAX(duration_ms) AS max_duration_ms,
    SUM(CASE WHEN status = 'Failure' THEN 1 ELSE 0 END) AS failure_count
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms IS NOT NULL
GROUP BY dataset_id, datasource_name, source
ORDER BY avg_duration_ms DESC
LIMIT 10;


-- ------------------------------------------------------------
-- Q5: Where is the time going? (spooler vs mashup vs backend)
--     Grouped by source path to confirm all rows are Engine logs.
-- ------------------------------------------------------------
SELECT
    datasource_name,
    source,
    COUNT(*) AS queries,
    ROUND(AVG(spooler_duration_ms)) AS avg_queue_wait_ms,
    ROUND(AVG(mashup_duration_ms)) AS avg_mashup_ms,
    ROUND(AVG(duration_ms - COALESCE(spooler_duration_ms,0) - COALESCE(mashup_duration_ms,0))) AS avg_backend_ms,
    ROUND(AVG(duration_ms)) AS avg_total_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms IS NOT NULL
GROUP BY datasource_name, source
ORDER BY avg_total_ms DESC
LIMIT 15;


-- ------------------------------------------------------------
-- Q6: Queries that timed out — GatewayEngine source
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    dataset_id,
    user_name,
    duration_ms,
    error_code,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      duration_ms >= 600000
      OR message ILIKE '%QueryTimeoutExpired%'
      OR message ILIKE '%query timed out%'
      OR error_code = 'QueryTimeoutExpired'
  )
ORDER BY _timestamp DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q7: Slow query trend by data source (15-min buckets)
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) -
        INTERVAL '1 minute' * (EXTRACT(MINUTE FROM _timestamp)::int % 15) AS time_bucket,
    datasource_name,
    source,
    COUNT(CASE WHEN duration_ms > 30000 THEN 1 END) AS slow_queries_30s,
    COUNT(CASE WHEN duration_ms > 60000 THEN 1 END) AS slow_queries_60s,
    COUNT(CASE WHEN duration_ms > 300000 THEN 1 END) AS slow_queries_5min,
    COUNT(*) AS total_queries
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms IS NOT NULL
GROUP BY time_bucket, datasource_name, source
ORDER BY time_bucket ASC;


-- ------------------------------------------------------------
-- Q8: Slowest individual queries this week — GatewayEngine
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    query_id,
    duration_ms,
    spooler_duration_ms,
    mashup_duration_ms,
    status,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms IS NOT NULL
ORDER BY duration_ms DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q9: Slow query rate by hour (% queries > 30s)
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(*) AS total_queries,
    COUNT(CASE WHEN duration_ms > 30000 THEN 1 END) AS slow_queries,
    ROUND(
        100.0 * COUNT(CASE WHEN duration_ms > 30000 THEN 1 END) / NULLIF(COUNT(*), 0),
        1
    ) AS slow_pct
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
  AND source ILIKE '%GatewayEngine%'
  AND duration_ms IS NOT NULL
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC;
