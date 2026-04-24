-- ============================================================
-- 03_SPOOLER_QUEUE.SQL
-- Power BI On-Premise Gateway — Spooler / Queue Analysis
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- SOURCE PATH FIELD: "source" = log file path from Fluent Bit.
-- Spooler/queue events originate from GatewayEngine.log.
--
-- High spooler_duration_ms = queries queued waiting for a thread.
-- This signals the gateway is overwhelmed or thread pool is full.
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Average queue wait time per hour — GatewayEngine source
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(*) AS query_count,
    ROUND(AVG(spooler_duration_ms)) AS avg_queue_wait_ms,
    ROUND(APPROX_PERCENTILE(spooler_duration_ms, 0.95)) AS p95_queue_wait_ms,
    MAX(spooler_duration_ms) AS max_queue_wait_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
  AND source ILIKE '%GatewayEngine%'
  AND spooler_duration_ms IS NOT NULL
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q2: Queries with excessive queue wait (> 10 seconds)
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    dataset_id,
    user_name,
    spooler_duration_ms,
    mashup_duration_ms,
    duration_ms,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND spooler_duration_ms > 10000
ORDER BY spooler_duration_ms DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q3: Queue depth (concurrent active queries) over time
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) -
        INTERVAL '1 minute' * (EXTRACT(MINUTE FROM _timestamp)::int % 5) AS time_bucket,
    source,
    gateway_id,
    MAX(concurrent_queries) AS peak_concurrent_queries,
    AVG(concurrent_queries) AS avg_concurrent_queries
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND concurrent_queries IS NOT NULL
GROUP BY time_bucket, source, gateway_id
ORDER BY time_bucket ASC;


-- ------------------------------------------------------------
-- Q4: Spooler wait distribution (bucketed histogram) by source
-- ------------------------------------------------------------
SELECT
    source,
    CASE
        WHEN spooler_duration_ms < 1000    THEN '< 1s'
        WHEN spooler_duration_ms < 5000    THEN '1s - 5s'
        WHEN spooler_duration_ms < 10000   THEN '5s - 10s'
        WHEN spooler_duration_ms < 30000   THEN '10s - 30s'
        WHEN spooler_duration_ms < 60000   THEN '30s - 1min'
        ELSE '> 1min'
    END AS wait_bucket,
    COUNT(*) AS query_count,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (PARTITION BY source), 1) AS pct_of_source_total
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND spooler_duration_ms IS NOT NULL
GROUP BY source, wait_bucket
ORDER BY source, MIN(spooler_duration_ms);


-- ------------------------------------------------------------
-- Q5: Peak concurrency times — top hours by concurrent queries
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    gateway_id,
    MAX(concurrent_queries) AS peak_concurrent,
    ROUND(AVG(concurrent_queries), 1) AS avg_concurrent
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
  AND source ILIKE '%GatewayEngine%'
  AND concurrent_queries IS NOT NULL
GROUP BY hour_bucket, source, gateway_id
ORDER BY peak_concurrent DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q6: Gateway throttling events — all source paths
--     Throttle messages can appear in Engine or Manager logs.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    message,
    concurrent_queries,
    level
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (
      message ILIKE '%throttl%'
      OR message ILIKE '%queue full%'
      OR message ILIKE '%gateway is busy%'
      OR message ILIKE '%max concurrent%'
      OR message ILIKE '%thread pool%'
  )
ORDER BY _timestamp DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q7: Spooler vs total duration ratio by data source and source
-- ------------------------------------------------------------
SELECT
    datasource_name,
    source,
    COUNT(*) AS queries,
    ROUND(AVG(spooler_duration_ms)) AS avg_spooler_ms,
    ROUND(AVG(duration_ms)) AS avg_total_ms,
    ROUND(100.0 * AVG(spooler_duration_ms) / NULLIF(AVG(duration_ms), 0), 1) AS spooler_pct
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND spooler_duration_ms IS NOT NULL
  AND duration_ms IS NOT NULL
GROUP BY datasource_name, source
ORDER BY spooler_pct DESC
LIMIT 15;
