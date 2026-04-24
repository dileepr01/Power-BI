-- ============================================================
-- 04_AUTHENTICATION.SQL
-- Power BI On-Premise Gateway — Auth & Kerberos/SSO Analysis
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================


-- ------------------------------------------------------------
-- Q1: All authentication errors in last 24 hours
-- ------------------------------------------------------------
SELECT
    _timestamp,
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
-- Q2: Auth errors grouped by data source (last 7 days)
--     Which data source has most credential failures?
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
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
GROUP BY datasource_name, datasource_type, error_code
ORDER BY auth_error_count DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q3: Kerberos / SSO / delegation failures
--     Essential for Windows-authenticated data sources.
-- ------------------------------------------------------------
SELECT
    _timestamp,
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
ORDER BY _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q4: OAuth / cloud credential token failures
--     For data sources using OAuth2 (SharePoint, Dynamics, etc.)
-- ------------------------------------------------------------
SELECT
    _timestamp,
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
-- Q5: Auth failures per user (last 7 days)
--     Identify users consistently hitting auth errors.
-- ------------------------------------------------------------
SELECT
    user_name,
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
GROUP BY user_name
ORDER BY auth_failures DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q6: Auth error hourly trend (last 48h)
--     Sudden spike = credential rotation or AD issue.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    COUNT(*) AS auth_errors
FROM "powerbi"
WHERE _timestamp >= now() - interval '48 hours'
  AND (
      message ILIKE '%credentials%'
      OR message ILIKE '%unauthorized%'
      OR message ILIKE '%login failed%'
      OR error_code ILIKE '%Unauthorized%'
  )
GROUP BY hour_bucket
ORDER BY hour_bucket ASC;


-- ------------------------------------------------------------
-- Q7: Missing credentials (no credential configured at all)
--     These will always fail until credentials are set up.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    gateway_id,
    datasource_name,
    datasource_type,
    dataset_id,
    user_name,
    message
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND (
      error_code = 'DMTS_DatasourceHasNoCredentialError'
      OR message ILIKE '%no credential%'
      OR message ILIKE '%credential not found%'
  )
ORDER BY _timestamp DESC
LIMIT 50;
