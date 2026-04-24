-- ============================================================
-- 01_ERROR_ANALYSIS.SQL
-- Power BI On-Premise Gateway — Error Analysis Queries
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- Adjust field names to match your log parser (e.g. Level vs level,
-- Message vs message, error_code vs ErrorCode).
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Overall error count in last 24 hours
--     Quick health check — how many errors in the window?
-- ------------------------------------------------------------
SELECT
    COUNT(*) AS total_errors
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL' OR level = 'error' OR level = 'critical');


-- ------------------------------------------------------------
-- Q2: Error count over time (15-min buckets) — trend view
--     Use this as a time-series chart panel to spot spikes.
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) -
        INTERVAL '1 minute' * (EXTRACT(MINUTE FROM _timestamp)::int % 15) AS time_bucket,
    COUNT(*) AS error_count
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY time_bucket
ORDER BY time_bucket ASC;


-- ------------------------------------------------------------
-- Q3: Top 10 error codes by frequency
--     Quickly surface the most common failure types.
-- ------------------------------------------------------------
SELECT
    error_code,
    COUNT(*) AS occurrences,
    COUNT(DISTINCT activity_id) AS distinct_activities,
    MIN(_timestamp) AS first_seen,
    MAX(_timestamp) AS last_seen
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY error_code
ORDER BY occurrences DESC
LIMIT 10;


-- ------------------------------------------------------------
-- Q4: Top 10 error messages (full text) — last 24 hours
--     Useful when error_code is null/generic.
-- ------------------------------------------------------------
SELECT
    message,
    COUNT(*) AS occurrences
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY message
ORDER BY occurrences DESC
LIMIT 10;


-- ------------------------------------------------------------
-- Q5: Recent raw error log lines (last 100 errors)
--     Drill into the actual log text for pattern recognition.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    level,
    gateway_id,
    datasource_name,
    datasource_type,
    error_code,
    error_message,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '6 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
ORDER BY _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q6: Errors broken down by gateway node
--     If one node has significantly more errors, it may be
--     unhealthy or misconfigured.
-- ------------------------------------------------------------
SELECT
    gateway_id,
    level,
    COUNT(*) AS error_count
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL' OR level = 'WARN')
GROUP BY gateway_id, level
ORDER BY gateway_id, error_count DESC;


-- ------------------------------------------------------------
-- Q7: Error rate by hour (errors vs total queries)
--     Compute a meaningful error % rather than raw count.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    COUNT(CASE WHEN level IN ('ERROR', 'CRITICAL') THEN 1 END) AS errors,
    COUNT(*) AS total,
    ROUND(
        100.0 * COUNT(CASE WHEN level IN ('ERROR', 'CRITICAL') THEN 1 END) / NULLIF(COUNT(*), 0),
        2
    ) AS error_pct
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
GROUP BY hour_bucket
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q8: Errors containing specific keywords
--     Replace the keyword list to target specific failure modes.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    gateway_id,
    datasource_name,
    message,
    error_code,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (
      message ILIKE '%unable to connect%'
      OR message ILIKE '%connection refused%'
      OR message ILIKE '%network-related%'
      OR message ILIKE '%timeout%'
      OR message ILIKE '%timed out%'
      OR message ILIKE '%firewall%'
  )
ORDER BY _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q9: Authentication / credential errors
--     Targets the most common auth-related error strings.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    gateway_id,
    datasource_name,
    user_name,
    message,
    error_code,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (
      message ILIKE '%credentials%'
      OR message ILIKE '%unauthorized%'
      OR message ILIKE '%login failed%'
      OR message ILIKE '%invalid username%'
      OR message ILIKE '%access denied%'
      OR message ILIKE '%authentication%'
      OR error_code ILIKE '%Unauthorized%'
      OR error_code = 'DMTS_DatasourceHasNoCredentialError'
      OR error_code = 'DM_GWPipeline_UnauthorizedError'
      OR error_code = 'InvalidConnectionCredentials'
  )
ORDER BY _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q10: Errors grouped by data source and error code
--      Surfaces which data source is most problematic.
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    error_code,
    COUNT(*) AS error_count,
    MAX(_timestamp) AS latest_error
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY datasource_name, datasource_type, error_code
ORDER BY error_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q11: Errors grouped by user (who is affected most?)
-- ------------------------------------------------------------
SELECT
    user_name,
    COUNT(*) AS error_count,
    COUNT(DISTINCT dataset_id) AS affected_datasets,
    MAX(_timestamp) AS latest_error
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
  AND user_name IS NOT NULL
GROUP BY user_name
ORDER BY error_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q12: Trace a single query by activity_id (end-to-end trace)
--      Replace the UUID with the actual activity_id from a
--      user complaint to see the full lifecycle of one request.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    level,
    gateway_id,
    datasource_name,
    status,
    duration_ms,
    spooler_duration_ms,
    mashup_duration_ms,
    error_code,
    error_message,
    message
FROM "powerbi"
WHERE activity_id = 'REPLACE-WITH-ACTIVITY-ID'
ORDER BY _timestamp ASC;
