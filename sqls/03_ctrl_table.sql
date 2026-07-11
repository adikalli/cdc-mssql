-- Objective 2 – Build an Incremental Load Using CDC Change Data
-- 2.1: Create the Load Metadata Table
-- To support incremental loads, you need to persist the last processed LSN so each run knows where to start.

-- Create the control table.

USE Globomantics;
GO

CREATE TABLE dbo.CDCLoadControl (
    CaptureInstance     NVARCHAR(100)   NOT NULL,
    LastProcessedLSN    BINARY(10)      NOT NULL,
    LastRunTime         DATETIME        NOT NULL,
    CONSTRAINT PK_CDCLoadControl PRIMARY KEY (CaptureInstance)
);
GO

-- Seed with the current minimum LSN so the first run picks up all CDC changes.

INSERT INTO dbo.CDCLoadControl (CaptureInstance, LastProcessedLSN, LastRunTime)
VALUES
    ('Sales_SalesOrderHeader', sys.fn_cdc_get_min_lsn('Sales_SalesOrderHeader'), GETDATE()),
    ('Sales_SalesOrderDetail', sys.fn_cdc_get_min_lsn('Sales_SalesOrderDetail'), GETDATE());

-- Verify
SELECT * FROM dbo.CDCLoadControl;

-- Note: Seeding with sys.fn_cdc_get_min_lsn() means the first run will attempt to process all retained CDC history. 
-- If you want to start fresh from this moment forward, seed with sys.fn_cdc_get_max_lsn() instead. 
-- Either way is valid — the key is that the seed is intentional, not accidental.