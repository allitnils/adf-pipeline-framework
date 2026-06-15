-- Watermark control table: tracks the last successful ingestion point per pipeline/source.
-- Run this once against your control database before deploying pipelines.

CREATE TABLE dbo.pipeline_watermarks (
    id               INT IDENTITY(1,1) PRIMARY KEY,
    pipeline_name    NVARCHAR(200)  NOT NULL,
    source_table     NVARCHAR(200)  NOT NULL,
    last_watermark   DATETIME2(7)   NOT NULL DEFAULT '1900-01-01 00:00:00.0000000',
    updated_at       DATETIME2(7)   NOT NULL DEFAULT GETUTCDATE(),
    CONSTRAINT uq_pipeline_watermark UNIQUE (pipeline_name, source_table)
);
GO

-- Error log table: all pipeline failures are written here by pl_error_handler.
CREATE TABLE dbo.pipeline_errors (
    id               INT IDENTITY(1,1) PRIMARY KEY,
    pipeline_name    NVARCHAR(200)  NOT NULL,
    run_id           NVARCHAR(100)  NOT NULL,
    failed_activity  NVARCHAR(200)  NOT NULL,
    error_message    NVARCHAR(MAX)  NULL,
    error_timestamp  DATETIME2(7)   NOT NULL DEFAULT GETUTCDATE()
);
GO

-- Audit log table: written by pl_audit_writer on every successful pipeline run.
CREATE TABLE dbo.pipeline_audit (
    id               INT IDENTITY(1,1) PRIMARY KEY,
    pipeline_name    NVARCHAR(200)  NOT NULL,
    run_id           NVARCHAR(100)  NOT NULL,
    source_table     NVARCHAR(200)  NULL,
    rows_copied      INT            NULL,
    duration_seconds INT            NULL,
    run_status       NVARCHAR(20)   NOT NULL DEFAULT 'Succeeded',
    completed_at     DATETIME2(7)   NOT NULL DEFAULT GETUTCDATE()
);
GO

-- View: last run status per pipeline
CREATE VIEW dbo.v_pipeline_last_run AS
SELECT
    a.pipeline_name,
    a.run_status,
    a.rows_copied,
    a.completed_at,
    w.last_watermark
FROM dbo.pipeline_audit a
INNER JOIN (
    SELECT pipeline_name, MAX(completed_at) AS max_completed
    FROM dbo.pipeline_audit
    GROUP BY pipeline_name
) latest ON a.pipeline_name = latest.pipeline_name AND a.completed_at = latest.max_completed
LEFT JOIN dbo.pipeline_watermarks w ON a.pipeline_name = w.pipeline_name;
GO

PRINT 'Framework control tables created successfully.';
