-- 1.1
-- Set to FULL
ALTER DATABASE Globomantics SET RECOVERY FULL;

-- Verify recovery mode
SELECT name, recovery_model_desc
FROM sys.databases
WHERE name = 'Globomantics';
Enable CDC at the database level.

--1.2 Enable CDC on Database.
USE Globomantics;
GO
EXEC sys.sp_cdc_enable_db;
GO

-- Verify CDC
SELECT name, is_cdc_enabled
FROM sys.databases
WHERE name = 'Globomantics';

-- 1.3: Enable CDC on the Sales Tables

-- SalesOrderHeader

USE Globomantics;
GO
EXEC sys.sp_cdc_enable_table
    @source_schema        = N'Sales',
    @source_name          = N'SalesOrderHeader',
    @role_name            = NULL,
    @captured_column_list = N'SalesOrderID, OrderDate, DueDate, ShipDate, Status, CustomerID, TerritoryID',
    @supports_net_changes = 1;
GO

-- SalesOrderDetail

USE Globomantics;
GO
EXEC sys.sp_cdc_enable_table
    @source_schema        = N'Sales',
    @source_name          = N'SalesOrderDetail',
    @role_name            = NULL,
    @captured_column_list = N'SalesOrderID, SalesOrderDetailID, ProductID, OrderQty, UnitPrice, LineTotal',
    @supports_net_changes = 1;
GO

-- Verify the tables.

SELECT
    ct.capture_instance,
    s.name          AS source_schema,
    t.name          AS source_table,
    ct.start_lsn,
    cc.column_name,
    cc.column_ordinal
FROM cdc.change_tables ct
JOIN sys.objects o  ON ct.source_object_id = o.object_id
JOIN sys.schemas s  ON o.schema_id = s.schema_id
JOIN sys.tables  t  ON o.object_id = t.object_id
JOIN cdc.captured_columns cc ON ct.object_id = cc.object_id
ORDER BY ct.capture_instance, cc.column_ordinal;

-- Verify that the SQL Agent jobs were created.

SELECT 
    job.name,
    job.enabled
FROM msdb.dbo.sysjobs job
JOIN msdb.dbo.sysjobactivity activity ON job.job_id = activity.job_id
WHERE job.name LIKE '%cdc%';
