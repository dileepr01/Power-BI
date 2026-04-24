-- ============================================================
-- 01_ERROR_ANALYSIS.SQL
-- Power BI On-Premise Gateway — Error Analysis Queries
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- SOURCE PATH FIELD: "source" contains the full log file path
-- added by Fluent Bit tail input (adjust to your field name:
-- log.file.path / filename / _source_path).
--
-- Gateway log source paths (typical Windows location):
--   GatewayEngine   → ...\On-premises data gateway\GatewayEngine.log
--   GatewayManager  → ...\On-premises data gateway\GatewayManager.log
--   GatewayTelemetry→ ...\On-premises data gateway\GatewayTelemetry.log
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Overall error count in last 24 hours — by source path
--     Identifies which gateway component is generating errors.
-- ------------------------------------------------------------
SELECT
    source,
    COUNT(*) AS total_errors
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL' OR level = 'error' OR level = 'critical')
GROUP BY source
ORDER BY total_errors DESC;


-- ------------------------------------------------------------
-- Q2: Error count over time (15-min buckets) — trend by source
--     Use as a multi-line time-series chart to spot spikes per
--     gateway component.
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) -
        INTERVAL '1 minute' * (EXTRACT(MINUTE FROM _timestamp)::int % 15) AS time_bucket,
    source,
    COUNT(*) AS error_count
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY time_bucket, source
ORDER BY time_bucket ASC;


-- ------------------------------------------------------------
-- Q3: Top 10 error codes by frequency (GatewayEngine only)
--     Engine log has query execution errors — most actionable.
-- ------------------------------------------------------------
SELECT
    error_code,
    source,
    COUNT(*) AS occurrences,
    COUNT(DISTINCT activity_id) AS distinct_activities,
    MIN(_timestamp) AS first_seen,
    MAX(_timestamp) AS last_seen
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY error_code, source
ORDER BY occurrences DESC
LIMIT 10;


-- ------------------------------------------------------------
-- Q4: Top 10 error messages (full text) — last 24 hours
--     Shows source path alongside message for context.
-- ------------------------------------------------------------
SELECT
    source,
    message,
    COUNT(*) AS occurrences
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY source, message
ORDER BY occurrences DESC
LIMIT 10;


-- ------------------------------------------------------------
-- Q5: Recent raw error log lines (last 100 errors)
--     Source path included — tells you which log file to open
--     on the gateway server for deeper investigation.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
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
-- Q6: Errors broken down by gateway node and source path
--     Cross-reference which node + which log file has most errors.
-- ------------------------------------------------------------
SELECT
    gateway_id,
    source,
    level,
    COUNT(*) AS error_count
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL' OR level = 'WARN')
GROUP BY gateway_id, source, level
ORDER BY gateway_id, error_count DESC;


-- ------------------------------------------------------------
-- Q7: Error rate by hour with source path breakdown (last 48h)
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(CASE WHEN level IN ('ERROR', 'CRITICAL') THEN 1 END) AS errors,
    COUNT(*) AS total,
    ROUND(
        100.0 * COUNT(CASE WHEN level IN ('ERROR', 'CRITICAL') THEN 1 END) / NULLIF(COUNT(*), 0),
        2
    ) AS error_pct
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC, source;


-- ------------------------------------------------------------
-- Q8: Connection / network errors — GatewayEngine source
--     Connectivity issues are almost always in the Engine log.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    message,
    error_code,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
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
-- Q9: Authentication / credential errors — all sources
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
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
-- Q10: Errors grouped by data source, error code, and source path
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    error_code,
    source,
    COUNT(*) AS error_count,
    MAX(_timestamp) AS latest_error
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
GROUP BY datasource_name, datasource_type, error_code, source
ORDER BY error_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q11: Errors grouped by user and source path
-- ------------------------------------------------------------
SELECT
    user_name,
    source,
    COUNT(*) AS error_count,
    COUNT(DISTINCT dataset_id) AS affected_datasets,
    MAX(_timestamp) AS latest_error
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (level = 'ERROR' OR level = 'CRITICAL')
  AND user_name IS NOT NULL
GROUP BY user_name, source
ORDER BY error_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q12: GatewayManager errors only — service/admin layer issues
--      Manager log tracks gateway registration, config changes,
--      cloud connectivity, and heartbeat failures.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    level,
    gateway_id,
    error_code,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayManager%'
  AND (level = 'ERROR' OR level = 'CRITICAL' OR level = 'WARN')
ORDER BY _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q13: Trace a single query by activity_id (end-to-end trace)
--      Source path shows which gateway component handled each step.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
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
