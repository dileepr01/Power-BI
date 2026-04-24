-- ============================================================
-- 07_QUERY_LIFECYCLE.SQL
-- Power BI On-Premise Gateway — Query Execution Lifecycle
-- Stream: powerbi  |  OpenObserve SQL
-- ============================================================
-- SOURCE PATH FIELD: "source" = log file path from Fluent Bit.
-- Query lifecycle events live in GatewayEngine.log:
--   QueryReceived   → query arrived from Power BI cloud
--   QueryStarted    → query dequeued and execution begun
--   QueryExecuting  → actively executing against data source
--   QueryStreaming  → results streaming back to cloud
--   QueryCompleted  → query finished (success or failure)
--
-- Common message / event_type field values (adjust to your parser):
--   event_type: QueryReceived, QueryStarted, QueryExecuting,
--               QueryStreaming, QueryCompleted, QueryFailed
-- ============================================================


-- ------------------------------------------------------------
-- Q1: Full query lifecycle — trace all stages for one query
--     Replace the query_id with your actual value.
--     This shows every logged stage from receive to completion.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    event_type,
    query_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    status,
    duration_ms,
    spooler_duration_ms,
    mashup_duration_ms,
    message,
    activity_id
FROM "powerbi"
WHERE source ILIKE '%GatewayEngine%'
  AND query_id = 'REPLACE-WITH-QUERY-ID'
ORDER BY _timestamp ASC;


-- ------------------------------------------------------------
-- Q2: Query start events — GatewayEngine (last 3 hours)
--     Shows queries that were dequeued and began execution.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    concurrent_queries,
    spooler_duration_ms,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '3 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type = 'QueryStarted'
      OR message ILIKE '%query started%'
      OR message ILIKE '%start executing%'
      OR message ILIKE '%begin execution%'
  )
ORDER BY _timestamp DESC
LIMIT 200;


-- ------------------------------------------------------------
-- Q3: Query received events — showing queue entry time (last 3h)
--     Delta between QueryReceived and QueryStarted = queue wait.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    concurrent_queries,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '3 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type = 'QueryReceived'
      OR message ILIKE '%query received%'
      OR message ILIKE '%received query%'
      OR message ILIKE '%enqueue%'
  )
ORDER BY _timestamp DESC
LIMIT 200;


-- ------------------------------------------------------------
-- Q4: Query executing / active execution events (last 3h)
--     Shows queries currently/recently hitting the data source.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '3 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type = 'QueryExecuting'
      OR message ILIKE '%executing query%'
      OR message ILIKE '%sent to data source%'
      OR message ILIKE '%running query%'
  )
ORDER BY _timestamp DESC
LIMIT 200;


-- ------------------------------------------------------------
-- Q5: Query streaming events — results flowing back to cloud
--     High streaming duration → large result set or slow network.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    dataset_id,
    user_name,
    duration_ms,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '3 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type = 'QueryStreaming'
      OR message ILIKE '%streaming%'
      OR message ILIKE '%stream result%'
      OR message ILIKE '%sending result%'
      OR message ILIKE '%transmit%'
  )
ORDER BY _timestamp DESC
LIMIT 200;


-- ------------------------------------------------------------
-- Q6: Query completion events — success and failure (last 3h)
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    status,
    duration_ms,
    spooler_duration_ms,
    mashup_duration_ms,
    error_code,
    error_message,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '3 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type IN ('QueryCompleted', 'QueryFailed')
      OR message ILIKE '%query completed%'
      OR message ILIKE '%query finished%'
      OR message ILIKE '%query failed%'
      OR message ILIKE '%execution complete%'
  )
ORDER BY _timestamp DESC
LIMIT 200;


-- ------------------------------------------------------------
-- Q7: Failed query completions only (last 24h)
--     Focused on queries that reached execution but still failed.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    duration_ms,
    error_code,
    error_message,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type = 'QueryFailed'
      OR (status = 'Failure' AND (
          message ILIKE '%query failed%'
          OR message ILIKE '%execution failed%'
      ))
  )
ORDER BY _timestamp DESC
LIMIT 100;


-- ------------------------------------------------------------
-- Q8: Query execution event counts by stage and hour (last 24h)
--     Trend each lifecycle stage to find where queries drop off.
--     If QueryStarted >> QueryCompleted, queries are timing out.
-- ------------------------------------------------------------
SELECT
    date_trunc('hour', _timestamp) AS hour_bucket,
    source,
    event_type,
    COUNT(*) AS event_count
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND event_type IN (
      'QueryReceived',
      'QueryStarted',
      'QueryExecuting',
      'QueryStreaming',
      'QueryCompleted',
      'QueryFailed'
  )
GROUP BY hour_bucket, source, event_type
ORDER BY hour_bucket ASC, event_type;


-- ------------------------------------------------------------
-- Q9: Long-running active executions (currently executing)
--     Queries that started recently but have not yet completed.
--     High count here = gateway under pressure right now.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    datasource_type,
    user_name,
    dataset_id,
    message,
    activity_id,
    ROUND((EXTRACT(EPOCH FROM now()) - EXTRACT(EPOCH FROM _timestamp)) / 60, 1) AS running_since_minutes
FROM "powerbi"
WHERE _timestamp >= now() - interval '30 minutes'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type = 'QueryExecuting'
      OR message ILIKE '%executing query%'
      OR message ILIKE '%sent to data source%'
  )
ORDER BY _timestamp ASC;


-- ------------------------------------------------------------
-- Q10: Average time per query stage (spooler vs mashup vs exec)
--      by data source — where does each source spend most time?
-- ------------------------------------------------------------
SELECT
    datasource_name,
    datasource_type,
    source,
    COUNT(*) AS completed_queries,
    ROUND(AVG(spooler_duration_ms)) AS avg_queue_wait_ms,
    ROUND(AVG(mashup_duration_ms)) AS avg_mashup_engine_ms,
    ROUND(AVG(
        duration_ms
        - COALESCE(spooler_duration_ms, 0)
        - COALESCE(mashup_duration_ms, 0)
    )) AS avg_datasource_exec_ms,
    ROUND(AVG(duration_ms)) AS avg_total_ms
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (event_type = 'QueryCompleted' OR status = 'Success')
  AND duration_ms IS NOT NULL
GROUP BY datasource_name, datasource_type, source
ORDER BY avg_total_ms DESC
LIMIT 20;


-- ------------------------------------------------------------
-- Q11: Query execution rate trend (starts per 5-min bucket)
--      Drop in QueryStarted without drop in QueryReceived =
--      queries piling up in the queue (thread starvation).
-- ------------------------------------------------------------
SELECT
    date_trunc('minute', _timestamp) -
        INTERVAL '1 minute' * (EXTRACT(MINUTE FROM _timestamp)::int % 5) AS time_bucket,
    source,
    COUNT(CASE WHEN event_type = 'QueryReceived'  OR message ILIKE '%query received%'  THEN 1 END) AS received,
    COUNT(CASE WHEN event_type = 'QueryStarted'   OR message ILIKE '%query started%'   THEN 1 END) AS started,
    COUNT(CASE WHEN event_type = 'QueryCompleted' OR message ILIKE '%query completed%' THEN 1 END) AS completed,
    COUNT(CASE WHEN event_type = 'QueryFailed'    OR message ILIKE '%query failed%'    THEN 1 END) AS failed
FROM "powerbi"
WHERE _timestamp >= now() - interval '6 hours'
  AND source ILIKE '%GatewayEngine%'
GROUP BY time_bucket, source
ORDER BY time_bucket ASC;


-- ------------------------------------------------------------
-- Q12: Streaming duration analysis — large result sets (last 24h)
--      Sort by streaming time to find data-heavy queries.
-- ------------------------------------------------------------
SELECT
    _timestamp,
    source,
    gateway_id,
    query_id,
    datasource_name,
    dataset_id,
    user_name,
    duration_ms,
    message,
    activity_id
FROM "powerbi"
WHERE _timestamp >= now() - interval '24 hours'
  AND source ILIKE '%GatewayEngine%'
  AND (
      event_type = 'QueryStreaming'
      OR message ILIKE '%streaming%'
      OR message ILIKE '%stream result%'
  )
  AND duration_ms IS NOT NULL
ORDER BY duration_ms DESC
LIMIT 50;
