-- ============================================================
-- 03_SPOOLER_QUEUE.SQL
-- Power BI On-Premise Gateway — Spooler / Queue Analysis
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- High spooler_duration_ms means queries are sitting in the
-- gateway's internal queue waiting for a processing thread.
-- This indicates the gateway is overwhelmed or thread pool is full.
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Average queue wait time per hour (last 48h)
--     Rising trend = gateway becoming a bottleneck.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    COUNT(*) AS query_count,
    ROUND(AVG(spooler_duration_ms)) AS avg_queue_wait_ms,
    ROUND(APPROX_PERCENTILE(spooler_duration_ms, 0.95)) AS p95_queue_wait_ms,
    MAX(spooler_duration_ms) AS max_queue_wait_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
  AND spooler_duration_ms IS NOT NULL
GROUP BY hour_bucket
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q2: Queries with excessive queue wait (> 10 seconds)
--     Anything > 10s queue wait is a scheduling problem.
-- ------------------------------------------------------------
SELECT
    _timestamp,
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
  AND spooler_duration_ms > 10000
ORDER BY spooler_duration_ms DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q3: Queue depth (concurrent active queries) over time
--     Use this to identify peak concurrency windows.
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) -
        INTERVAL '1 minute' * (EXTRACT(MINUTE FROM _timestamp)::int % 5) AS time_bucket,
    gateway_id,
    MAX(concurrent_queries) AS peak_concurrent_queries,
    AVG(concurrent_queries) AS avg_concurrent_queries
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND concurrent_queries IS NOT NULL
GROUP BY time_bucket, gateway_id
ORDER BY time_bucket ASC;


-- ------------------------------------------------------------
-- Q4: Spooler wait distribution (bucketed histogram)
--     How many queries fall into each wait-time bucket?
-- ------------------------------------------------------------
SELECT
    CASE
        WHEN spooler_duration_ms < 1000    THEN '< 1s'
        WHEN spooler_duration_ms < 5000    THEN '1s - 5s'
        WHEN spooler_duration_ms < 10000   THEN '5s - 10s'
        WHEN spooler_duration_ms < 30000   THEN '10s - 30s'
        WHEN spooler_duration_ms < 60000   THEN '30s - 1min'
        ELSE '> 1min'
    END AS wait_bucket,
    COUNT(*) AS query_count,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_total
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND spooler_duration_ms IS NOT NULL
GROUP BY wait_bucket
ORDER BY MIN(spooler_duration_ms);


-- ------------------------------------------------------------
-- Q5: Peak concurrency times (top hours by concurrent queries)
--     Helps decide where to stagger refresh schedules.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    gateway_id,
    MAX(concurrent_queries) AS peak_concurrent,
    ROUND(AVG(concurrent_queries), 1) AS avg_concurrent
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
  AND concurrent_queries IS NOT NULL
GROUP BY hour_bucket, gateway_id
ORDER BY peak_concurrent DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q6: Gateway throttling events
--     Explicit throttle / queue-full messages from gateway logs.
-- ------------------------------------------------------------
SELECT
    _timestamp,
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
-- Q7: Spooler vs total duration ratio by data source
--     datasource where spooler pct > 30% = scheduling problem.
-- ------------------------------------------------------------
SELECT
    datasource_name,
    COUNT(*) AS queries,
    ROUND(AVG(spooler_duration_ms)) AS avg_spooler_ms,
    ROUND(AVG(duration_ms)) AS avg_total_ms,
    ROUND(100.0 * AVG(spooler_duration_ms) / NULLIF(AVG(duration_ms), 0), 1) AS spooler_pct
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND spooler_duration_ms IS NOT NULL
  AND duration_ms IS NOT NULL
GROUP BY datasource_name
ORDER BY spooler_pct DESC
LIMIT 15;
