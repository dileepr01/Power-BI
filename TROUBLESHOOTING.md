# Power BI On-Premise Data Gateway — Troubleshooting Guide

> Logs are ingested into **OpenObserve** as the stream `powerbi`.  
> All queries target that stream. Adjust field names to match your log parser output.
>
> **Source path field:** All queries use the `source` field (the log file path added by Fluent Bit tail input).  
> Typical values: `...GatewayEngine.log`, `...GatewayManager.log`, `...GatewayTelemetry.log`.  
> Adjust to `log.file.path`, `filename`, or `_source_path` if your parser uses a different name.

---

## Table of Contents

1. [Log Field Reference](#log-field-reference)
2. [Triage Workflow](#triage-workflow)
3. [Error Categories](#error-categories)
   - [Connection / Data Source Failures](#1-connection--data-source-failures)
   - [Authentication Failures](#2-authentication-failures)
   - [Slow Queries / Timeout](#3-slow-queries--timeout)
   - [Mashup Engine / Power Query Errors](#4-mashup-engine--power-query-errors)
   - [Gateway Capacity / Overload](#5-gateway-capacity--overload)
   - [Spooler / Queue Delays](#6-spooler--queue-delays)
   - [Kerberos / SSO Failures](#7-kerberos--sso-failures)
4. [OpenObserve Query Reference](#openobserve-query-reference)
5. [Common Error Codes](#common-error-codes)
6. [Remediation Checklist](#remediation-checklist)

---

## Log Field Reference

| Field | Description | Example Value |
|---|---|---|
| `_timestamp` | Event timestamp (UTC) | `2025-04-24T10:32:11Z` |
| `source` | **Log file path** (Fluent Bit tail field) | `..\GatewayEngine.log` |
| `level` | Log severity | `ERROR`, `WARN`, `INFO`, `DEBUG` |
| `message` | Raw log message | `Query execution failed...` |
| `activity_id` | Correlation ID for end-to-end trace | `a1b2c3d4-...` |
| `gateway_id` | Gateway node identifier | `GW-PROD-01` |
| `datasource_type` | Data source type | `SQL`, `Oracle`, `OLEDB`, `OData` |
| `datasource_name` | Configured data source name | `Corp-SQL-Prod` |
| `query_id` | Unique query execution ID | `qry-8812` |
| `duration_ms` | End-to-end query duration (ms) | `45000` |
| `spooler_duration_ms` | Time spent in spooler/queue (ms) | `12000` |
| `mashup_duration_ms` | Mashup/Power Query engine time (ms) | `8000` |
| `error_code` | Error code returned by gateway | `DM_GWPipeline_Gateway_Error` |
| `error_message` | Human-readable error detail | `Unable to connect to the server` |
| `user_name` | AAD user who triggered the query | `user@corp.com` |
| `dataset_id` | Power BI dataset ID | `d-abc123` |
| `report_id` | Power BI report ID | `r-xyz789` |
| `status` | Query outcome | `Success`, `Failure` |
| `thread_id` | Gateway thread | `42` |
| `concurrent_queries` | Active concurrent queries at event time | `18` |
| `log_source` | Log file origin | `GatewayEngine`, `GatewayManager` |

> **Note:** Field names depend on your Fluent Bit / Logstash / Vector parser config. Common variants include `Level`/`log_level`, `Message`/`log_message`, `DurationMs`/`duration_ms`. Update queries accordingly.

---

## Triage Workflow

```
User reports: "Gateway failing / slow"
        │
        ▼
1. Check error volume spike          → queries/01_error_analysis.sql
        │
        ├─► Errors found
        │       │
        │       ├─► Connection errors    → Section: Connection / Data Source
        │       ├─► Auth errors          → Section: Authentication / Kerberos
        │       ├─► Timeout errors       → Section: Slow Queries / Timeout
        │       └─► Mashup errors        → Section: Power Query / M Engine
        │
        └─► No errors but slow
                │
                ├─► Check query duration → queries/02_performance_analysis.sql
                ├─► Check spooler delay  → queries/03_spooler_queue.sql
                └─► Check concurrency    → queries/05_gateway_health.sql
```

---

## Error Categories

### 1. Connection / Data Source Failures

**Symptoms:** Queries fail immediately; errors contain "Unable to connect", "network-related", "TCP", "timeout connecting".

**Root Causes:**
- Firewall rule blocking gateway → data source
- Data source server down or unreachable
- Wrong server name / port in data source config
- DNS resolution failure on the gateway machine

**Investigation Steps:**
1. Identify which data source is failing (query `02_errors_by_datasource.sql`)
2. Check if failures are for one data source or all (all = gateway-level network issue)
3. From the gateway machine, test connectivity: `Test-NetConnection <db-host> -Port 1433`
4. Verify data source settings in Power BI admin portal

---

### 2. Authentication Failures

**Symptoms:** Errors contain "credentials", "unauthorized", "invalid username or password", "login failed".

**Root Causes:**
- Stored credentials in gateway are expired or wrong
- Service account password changed
- OAuth token expiry for cloud-connected sources
- Windows auth user not trusted for delegation

**Investigation Steps:**
1. Run authentication error query (see `01_error_analysis.sql`)
2. Check which data source / user is affected
3. Re-enter credentials in Power BI Service → Manage Gateways → Data Sources
4. For service accounts: verify password hasn't rotated without gateway update

---

### 3. Slow Queries / Timeout

**Symptoms:** Reports load slowly; queries timeout after 10 minutes (Power BI default); errors contain "QueryTimeoutExpired", "query timed out".

**Root Causes:**
- Long-running SQL/DAX query on backend
- Gateway under load (high concurrent queries)
- Network latency between gateway and data source
- Power Query (M) doing row-by-row processing (query folding not happening)
- Large data volumes being transferred through gateway

**Investigation Steps:**
1. Find P95/P99 duration by data source (`02_performance_analysis.sql`)
2. Check if slowness is for one source (backend issue) or all (gateway CPU/memory)
3. Check `mashup_duration_ms` vs `spooler_duration_ms` to isolate where time is spent:
   - High `spooler_duration_ms` → gateway queue/overload issue
   - High `mashup_duration_ms` → Power Query engine doing heavy lifting (folding missing)
   - High backend time (total - mashup - spooler) → slow data source
4. Review Power Query steps for query folding issues

---

### 4. Mashup Engine / Power Query Errors

**Symptoms:** Errors contain "MashupException", "Expression.Error", "DataFormat.Error", "OLE DB provider", "ODBC".

**Root Causes:**
- Power Query M formula errors (type mismatch, null handling)
- Query folding not happening → full table loaded into gateway
- OLEDB/ODBC driver not installed or wrong version on gateway machine
- Data source schema change (column removed/renamed)

**Investigation Steps:**
1. Identify failing datasets (`01_error_analysis.sql` grouped by `dataset_id`)
2. Review mashup error messages for specific column/function hints
3. Verify OLEDB/ODBC drivers are installed on gateway server
4. Enable query diagnostics in Power BI Desktop and compare against gateway

---

### 5. Gateway Capacity / Overload

**Symptoms:** All queries slow; errors contain "Gateway is busy", concurrent query counts spike, CPU/memory alerts.

**Root Causes:**
- Too many scheduled refresh jobs running simultaneously
- Gateway sized too small for workload
- Memory leak in older gateway versions
- Refresh schedule not staggered

**Investigation Steps:**
1. Check `concurrent_queries` over time (`05_gateway_health.sql`)
2. Identify peak refresh windows and stagger schedules (every 30-60 min apart)
3. Consider adding gateway cluster nodes for load balancing
4. Upgrade gateway to latest version (performance improvements are frequent)

**Thresholds (rule of thumb):**
- Concurrent queries > 10 → investigate scheduling
- CPU on gateway server > 80% sustained → scale up or add nodes
- Memory > 85% → check for leaks, restart gateway service

---

### 6. Spooler / Queue Delays

**Symptoms:** Queries eventually succeed but with high latency; `spooler_duration_ms` >> `mashup_duration_ms`.

**Root Causes:**
- Too many queries queued waiting for a thread
- Gateway thread pool exhausted
- Large number of dataset refreshes triggered at same time

**Investigation Steps:**
1. Analyse spooler wait time distribution (`03_spooler_queue.sql`)
2. Stagger dataset refresh schedules
3. Move high-priority datasets to a dedicated gateway cluster
4. Review `GatewayEngineLog` for "Throttled" or "Queue full" messages

---

### 7. Kerberos / SSO Failures

**Symptoms:** Errors contain "Kerberos", "KDC", "SPN", "delegation", "token", "GSS", "SSPI".

**Root Causes:**
- SPN not registered or registered on wrong account
- Constrained delegation not configured for gateway service account
- Clock skew > 5 minutes between gateway and KDC
- Firewall blocking Kerberos port (UDP/TCP 88)

**Investigation Steps:**
1. Filter Kerberos errors (`04_authentication.sql`)
2. Verify SPN: `setspn -L <gateway-service-account>`
3. Check delegation settings in AD (KCD or resource-based)
4. Verify time sync: `w32tm /query /status`
5. Test with basic auth first to isolate Kerberos vs data source issue

---

## OpenObserve Query Reference

All queries are in `openobserve/queries/`. Run them in the OpenObserve SQL query editor targeting stream `powerbi`.

All queries include the `source` field to distinguish events by gateway log file (GatewayEngine, GatewayManager, GatewayTelemetry).

| File | Source Path Filter | Purpose |
|---|---|---|
| `01_error_analysis.sql` | All sources + Engine-targeted | Error volume, top errors, error trend by source |
| `02_performance_analysis.sql` | GatewayEngine only | Slow queries, P95/P99 latency, top slow datasets |
| `03_spooler_queue.sql` | GatewayEngine only | Queue wait time, spooler delays |
| `04_authentication.sql` | All sources (auth spans both) | Auth failures, Kerberos errors |
| `05_gateway_health.sql` | Per-source split | Concurrency, throughput, success rate per component |
| `06_datasource_analysis.sql` | GatewayEngine only | Per-data-source failure and latency breakdown |
| `07_query_lifecycle.sql` | GatewayEngine only | QueryReceived → QueryStarted → Executing → Streaming → Completed |

---

## Common Error Codes

| Error Code | Meaning | Fix |
|---|---|---|
| `DM_GWPipeline_Gateway_Error` | Generic gateway error | Check inner error details |
| `DM_GWPipeline_UnauthorizedError` | Auth failure | Re-enter credentials in gateway |
| `DM_GWPipeline_Gateway_DataSourceError` | Data source unreachable | Check network/firewall |
| `DMTS_DatasourceHasNoCredentialError` | No credentials stored | Configure credentials in Power BI portal |
| `MashupException` | Power Query engine error | Review M query, check drivers |
| `QueryTimeoutExpired` | Query exceeded 10-min limit | Optimise query or split dataset |
| `ConnectionFailure` | TCP connection failed | Verify firewall, host, port |
| `InvalidConnectionCredentials` | Wrong username/password | Update gateway data source credentials |
| `DataSourceAccessError` | Driver/provider error | Check OLEDB/ODBC driver on gateway |
| `GatewayNotReachable` | Cloud → gateway connectivity lost | Check gateway service is running |

---

## Remediation Checklist

### Immediate (< 1 hour)
- [ ] Check gateway service is running: `Get-Service PBIEgwService`
- [ ] Restart gateway service if hung (last resort, causes in-flight query failures)
- [ ] Verify data source credentials are not expired
- [ ] Check for gateway update notifications in Power BI admin portal

### Short-term (< 1 week)
- [ ] Stagger all dataset refresh schedules (spread across hours)
- [ ] Update gateway to latest version
- [ ] Install/update OLEDB and ODBC drivers on gateway server
- [ ] Review and fix queries with missing query folding

### Long-term
- [ ] Add gateway cluster nodes for HA and load balancing
- [ ] Set up OpenObserve alerts for error rate > threshold
- [ ] Implement gateway performance monitoring dashboard
- [ ] Document all data source connection strings and credential owners
- [ ] Schedule quarterly gateway health reviews
