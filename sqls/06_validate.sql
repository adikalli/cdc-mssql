-- 3.2: Reconcile Target Data Against the Source
-- Verify that every row in the DW reflects a currently active order in the source.

-- Rows in DW that no longer exist in source (should be 0 if all deletes were processed)
SELECT f.*
FROM   GlobomanticsDW.dbo.FactSalesOrder f
WHERE  NOT EXISTS (
    SELECT 1
    FROM   Globomantics.Sales.SalesOrderDetail d
    WHERE  d.SalesOrderID       = f.SalesOrderID
    AND  d.SalesOrderDetailID = f.SalesOrderDetailID
);

-- Row count comparison
SELECT
    (SELECT COUNT(*) FROM Globomantics.Sales.SalesOrderDetail)  AS source_detail_rows,
    (SELECT COUNT(*) FROM GlobomanticsDW.dbo.FactSalesOrder)    AS dw_rows;


-- Note: The row counts may not match perfectly because only the columns tracked by CDC were loaded (i.e., rows that existed before CDC was enabled won't be in the DW yet — CDC does not backfill). The orphan check is the more meaningful reconciliation here.

-- 3.3: Verify Idempotency (Rerun Scenario)
-- A well-designed incremental load must be idempotent: running the procedure twice for the same window must produce the same result with no duplicates or data corruption.

-- Record the current Data Warehouse row count and a sample row.

SELECT COUNT(*) AS row_count_before FROM GlobomanticsDW.dbo.FactSalesOrder;

SELECT * FROM GlobomanticsDW.dbo.FactSalesOrder ORDER BY SalesOrderID;

-- Manually rewind the control LSN to force a re-process of the last window.

USE Globomantics
GO

DECLARE @current_lsn BINARY(10);
SELECT @current_lsn = LastProcessedLSN FROM Globomantics.dbo.CDCLoadControl
WHERE CaptureInstance = 'Sales_SalesOrderHeader';

-- Rewind to the minimum retained LSN (forces reprocessing of all CDC history)
UPDATE Globomantics.dbo.CDCLoadControl
SET    LastProcessedLSN = sys.fn_cdc_get_min_lsn(CaptureInstance)
WHERE  CaptureInstance IN ('Sales_SalesOrderHeader', 'Sales_SalesOrderDetail');

-- Rerun the load.

USE Globomantics;
EXEC dbo.usp_IncrementalLoad_Sales;

-- Verify the row count and sample row are unchanged.

SELECT COUNT(*) AS row_count_after FROM GlobomanticsDW.dbo.FactSalesOrder;

SELECT * FROM GlobomanticsDW.dbo.FactSalesOrder ORDER BY SalesOrderID;

-- Note: The row count must be identical to the pre-rerun count, and the sample row must show the same data. 
-- The MERGE statement's WHEN MATCHED / WHEN NOT MATCHED logic guarantees this: re-inserting a row that already exists triggers an UPDATE (not a duplicate insert), and re-applying an update to the same values leaves them unchanged.