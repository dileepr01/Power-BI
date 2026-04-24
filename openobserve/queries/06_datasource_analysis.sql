-- ============================================================
-- 06_DATASOURCE_ANALYSIS.SQL
-- Power BI On-Premise Gateway — Per-Data-Source Deep Dive
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- SOURCE PATH FIELD: "source" = log file path from Fluent Bit.
-- Data source query events are in GatewayEngine.log.
-- All queries filter to Engine source unless noted otherwise.
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Full data source health matrix — GatewayEngine (last 24h)
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    source,
    COUNT(*)                                                                        AS total_queries,
    COUNT(CASE WHEN status = 'Success' THEN 1 END)                                  AS success_count,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END)                                  AS failure_count,
    ROUND(100.0 * COUNT(CASE WHEN status = 'Failure' THEN 1 END) / NULLIF(COUNT(*), 0), 1) AS failure_pct,
    ROUND(AVG(duration_ms))                                                         AS avg_duration_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.95))                                     AS p95_duration_ms,
    MAX(duration_ms)                                                                AS max_duration_ms,
    COUNT(DISTINCT user_name)                                                       AS distinct_users,
    MAX(_timestamp)                                                                 AS last_activity
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
GROUP BY datasource_name, datasource_type, source
ORDER BY failure_count DESC, total_queries DESC;


-- ------------------------------------------------------------
-- Q2: Connection failures per data source — GatewayEngine
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    source,
    COUNT(*) AS connection_failures,
    MAX(_timestamp) AS latest_failure
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      message ILIKE '%connection%'
      OR message ILIKE '%unable to connect%'
      OR message ILIKE '%network%'
      OR message ILIKE '%TCP%'
      OR message ILIKE '%host%'
      OR error_code = 'ConnectionFailure'
      OR error_code = 'DM_GWPipeline_Gateway_DataSourceError'
  )
GROUP BY datasource_name, datasource_type, source
ORDER BY connection_failures DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q3: Error breakdown (error type × source × data source)
-- ------------------------------------------------------------
SELECT
    datasource_name,
    source,
    error_code,
    COUNT(*) AS error_count,
    MIN(_timestamp) AS first_seen,
    MAX(_timestamp) AS last_seen
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
  AND (level = 'ERROR' OR level = 'CRITICAL')
  AND error_code IS NOT NULL
GROUP BY datasource_name, source, error_code
ORDER BY error_count DESC
LIMIT 30;


-- ------------------------------------------------------------
-- Q4: Latency trend for a specific data source (last 48h)
--     Replace 'Corp-SQL-Prod' with your actual source name.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(*) AS queries,
    ROUND(AVG(duration_ms)) AS avg_ms,
    ROUND(APPROX_PERCENTILE(duration_ms, 0.95)) AS p95_ms,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failures
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
  AND source ILIKE '%GatewayEngine%'
  AND datasource_name = 'Corp-SQL-Prod'
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q5: Mashup / Power Query errors per data source and source
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    source,
    COUNT(*) AS mashup_errors,
    MAX(_timestamp) AS latest
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      message ILIKE '%MashupException%'
      OR message ILIKE '%Expression.Error%'
      OR message ILIKE '%DataFormat.Error%'
      OR message ILIKE '%OLE DB%'
      OR message ILIKE '%ODBC%'
      OR message ILIKE '%OleDb%'
  )
GROUP BY datasource_name, datasource_type, source
ORDER BY mashup_errors DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q6: Data sources with NO activity in last 24h
--     May indicate a data source that went offline silently.
-- ------------------------------------------------------------
WITH active_7d AS (
    SELECT DISTINCT datasource_name
    FROM "powerbi"
    WHERE _timestamp >= now() - interval '7 days'
      AND source ILIKE '%GatewayEngine%'
),
active_24h AS (
    SELECT DISTINCT datasource_name
    FROM "powerbi"
    WHERE _timestamp >= now() - interval '24 hours'
      AND source ILIKE '%GatewayEngine%'
)
SELECT a7.datasource_name AS inactive_source
FROM active_7d a7
LEFT JOIN active_24h a24 ON a7.datasource_name = a24.datasource_name
WHERE a24.datasource_name IS NULL
ORDER BY a7.datasource_name;


-- ------------------------------------------------------------
-- Q7: Users per data source with source path (24h)
-- ------------------------------------------------------------
SELECT
    datasource_name,
    user_name,
    source,
    COUNT(*) AS query_count,
    COUNT(CASE WHEN status = 'Failure' THEN 1 END) AS failures,
    ROUND(AVG(duration_ms)) AS avg_duration_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND user_name IS NOT NULL
GROUP BY datasource_name, user_name, source
ORDER BY datasource_name, query_count DESC;
