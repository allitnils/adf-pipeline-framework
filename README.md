# adf-pipeline-framework

A reusable Azure Data Factory pipeline framework with standardised patterns for ingestion, transformation, watermark-based incremental loads, and error handling. Deploy the framework once; build new pipelines by composing templates.

```
┌─────────────────────────────────────────────────────────────────────┐
│                        ORCHESTRATION LAYER                          │
│   pl_master_orchestrator  ─►  child pipelines via Execute Pipeline  │
│   Retry logic · SLA monitoring · dependency ordering               │
└────────────────────────────┬────────────────────────────────────────┘
                             │
          ┌──────────────────┼──────────────────┐
          │                  │                  │
 ┌────────▼──────┐  ┌────────▼──────┐  ┌───────▼───────┐
 │  pl_ingest_*  │  │  pl_transform │  │  pl_export_*  │
 │  SQL / REST   │  │  Mapping DF   │  │  ADLS / blob  │
 │  + watermark  │  │  + audit log  │  │  + parquet    │
 └───────────────┘  └───────────────┘  └───────────────┘
          │
 ┌────────▼──────────────────────────────────────────────┐
 │              FRAMEWORK SERVICES (shared)              │
 │  ls_keyvault_ref  · ds_watermark_table                │
 │  pl_error_handler · pl_audit_writer                   │
 └───────────────────────────────────────────────────────┘
```

## What's included

| Artefact | Purpose |
|---|---|
| `pipelines/pl_master_orchestrator.json` | Top-level orchestrator — runs child pipelines, handles retries and SLA |
| `pipelines/pl_ingest_sql_watermark.json` | Incremental SQL ingestion using high-watermark pattern |
| `pipelines/pl_ingest_rest_paginated.json` | Paginated REST API ingestion with cursor/offset support |
| `pipelines/pl_transform_mapping_df.json` | Mapping Data Flow wrapper with audit logging |
| `pipelines/pl_error_handler.json` | Centralised error handler — writes to error log table, sends Teams alert |
| `templates/linked_service_sql.json` | Parameterised SQL Server linked service (Key Vault secret reference) |
| `templates/linked_service_adls.json` | ADLS Gen2 linked service (Managed Identity auth) |
| `templates/dataset_sql_table.json` | Generic SQL table dataset with schema/table parameters |
| `templates/dataset_adls_parquet.json` | ADLS Parquet dataset with folder/filename parameters |
| `scripts/deploy.ps1` | Deploy all artefacts to ADF via ARM API |
| `scripts/watermark_init.sql` | Creates the watermark control table |
| `tests/validate_pipelines.py` | Validates JSON artefacts against ADF schema |

## Quickstart

### 1. Initialise the watermark control table

```sql
-- Run against your control database
sqlcmd -S <server> -d <control_db> -i scripts/watermark_init.sql
```

### 2. Deploy to Azure Data Factory

```powershell
./scripts/deploy.ps1 `
  -ResourceGroupName "my-rg" `
  -DataFactoryName   "my-adf" `
  -SubscriptionId    "<subscription-id>"
```

The script uses `az` CLI with your current logged-in identity. Run `az login` first.

### 3. Parameterise for your source

Open `pipelines/pl_ingest_sql_watermark.json` and set pipeline parameters:
- `SourceSchema` / `SourceTable` — source table to ingest
- `TargetContainer` / `TargetFolder` — ADLS destination path
- `WatermarkColumn` — datetime column used for incremental detection (e.g. `ModifiedAt`)
- `LinkedServiceName` — name of your SQL linked service in ADF

## Watermark pattern

The framework maintains a `dbo.pipeline_watermarks` control table:

```
pipeline_name  |  source_table     |  last_watermark          |  updated_at
pl_ingest_crm  |  dbo.Customers    |  2024-01-15 08:30:00.000 |  2024-01-15 09:00:00Z
```

On each run:
1. Read the current watermark for this pipeline + source table
2. Extract rows where `WatermarkColumn > last_watermark`
3. On success, write `MAX(WatermarkColumn)` from this batch as the new watermark
4. On failure, leave watermark unchanged — next run reprocesses from last success

## Error handling pattern

All pipelines call `pl_error_handler` on failure via an Error path activity. The handler:
1. Writes a row to `dbo.pipeline_errors` (pipeline name, run ID, activity, error message, timestamp)
2. Sends a Teams webhook notification (configure `TEAMS_WEBHOOK_URL` in Key Vault)
3. Returns a non-zero exit code so ADF marks the run as Failed (not Succeeded with errors)

## Licence

MIT
