-- ============================================================
-- 04_AUTHENTICATION.SQL
-- Power BI On-Premise Gateway — Auth & Kerberos/SSO Analysis
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- SOURCE PATH FIELD: "source" = log file path from Fluent Bit.
-- Auth/credential errors appear primarily in GatewayEngine.log.
-- Kerberos/delegation errors may also appear in GatewayManager.log.
-- ============================================================


-- ------------------------------------------------------------
-- Q1: All authentication errors — with source path (last 24h)
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    datasource_type,
    user_name,
    error_code,
    error_message,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (
      message ILIKE '%credentials%'
      OR message ILIKE '%unauthorized%'
      OR message ILIKE '%login failed%'
      OR message ILIKE '%invalid username%'
      OR message ILIKE '%password%'
      OR message ILIKE '%access denied%'
      OR message ILIKE '%authentication%'
      OR message ILIKE '%forbidden%'
      OR error_code IN (
          'DM_GWPipeline_UnauthorizedError',
          'DMTS_DatasourceHasNoCredentialError',
          'InvalidConnectionCredentials',
          'DM_GWPipeline_Gateway_DataSourceAccessError'
      )
  )
ORDER BY _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q2: Auth errors grouped by data source and source path (7 days)
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    source,
    error_code,
    COUNT(*) AS auth_error_count,
    COUNT(DISTINCT user_name) AS affected_users,
    MIN(_timestamp) AS first_seen,
    MAX(_timestamp) AS last_seen
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
  AND (
      message ILIKE '%credentials%'
      OR message ILIKE '%unauthorized%'
      OR message ILIKE '%login failed%'
      OR error_code ILIKE '%Unauthorized%'
      OR error_code ILIKE '%Credential%'
  )
GROUP BY datasource_name, datasource_type, source, error_code
ORDER BY auth_error_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q3: Kerberos / SSO / delegation failures — all source paths
--     These can appear in Engine AND Manager logs.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    datasource_type,
    user_name,
    error_code,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (
      message ILIKE '%kerberos%'
      OR message ILIKE '%KDC%'
      OR message ILIKE '%SPN%'
      OR message ILIKE '%delegation%'
      OR message ILIKE '%SSPI%'
      OR message ILIKE '%GSS%'
      OR message ILIKE '%Negotiate%'
      OR message ILIKE '%token%'
      OR message ILIKE '%constrained delegation%'
      OR message ILIKE '%impersonat%'
  )
ORDER BY source, _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q4: OAuth / cloud credential token failures
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    datasource_type,
    user_name,
    error_code,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (
      message ILIKE '%oauth%'
      OR message ILIKE '%token expired%'
      OR message ILIKE '%refresh token%'
      OR message ILIKE '%401%'
      OR message ILIKE '%403%'
  )
ORDER BY _timestamp DESC
LIMIT 50;


-- ------------------------------------------------------------
-- Q5: Auth failures per user — grouped by source path (7 days)
-- ------------------------------------------------------------
SELECT
    user_name,
    source,
    COUNT(*) AS auth_failures,
    COUNT(DISTINCT datasource_name) AS affected_sources,
    MIN(_timestamp) AS first_seen,
    MAX(_timestamp) AS last_seen
FROM "powerbi"
WHERE _timestamp >= now() - interval '7 days'
  AND (
      message ILIKE '%credentials%'
      OR message ILIKE '%unauthorized%'
      OR message ILIKE '%login failed%'
      OR error_code ILIKE '%Unauthorized%'
  )
  AND user_name IS NOT NULL
GROUP BY user_name, source
ORDER BY auth_failures DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q6: Auth error hourly trend by source path (last 48h)
--     Sudden spike in Engine = credential rotation.
--     Spike in Manager = cloud ↔ gateway auth issue.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    COUNT(*) AS auth_errors
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
  AND (
      message ILIKE '%credentials%'
      OR message ILIKE '%unauthorized%'
      OR message ILIKE '%login failed%'
      OR error_code ILIKE '%Unauthorized%'
  )
GROUP BY hour_bucket, source
ORDER BY hour_bucket ASC, source;


-- ------------------------------------------------------------
-- Q7: Missing credentials — GatewayEngine source
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    datasource_name,
    datasource_type,
    dataset_id,
    user_name,
    message
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      error_code = 'DMTS_DatasourceHasNoCredentialError'
      OR message ILIKE '%no credential%'
      OR message ILIKE '%credential not found%'
  )
ORDER BY _timestamp DESC
LIMIT 50;
