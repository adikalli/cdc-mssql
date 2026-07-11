-- 2.2: Build the Incremental Load Procedure
-- This procedure reads CDC change data from the Globomantics database, applies inserts, updates, and deletes to GlobomanticsDW.dbo.FactSalesOrder, and advances the load control LSN on success.

-- Create a stored procedure to carry out the incremental load.
USE Globomantics;
GO

CREATE OR ALTER PROCEDURE dbo.usp_IncrementalLoad_Sales
AS
BEGIN
    SET NOCOUNT ON;

    -- ----------------------------------------------------------------
    -- 1. Determine the LSN window for this run
    -- ----------------------------------------------------------------
    DECLARE @header_from_lsn    BINARY(10);
    DECLARE @detail_from_lsn    BINARY(10);
    DECLARE @to_lsn             BINARY(10);

    SELECT @header_from_lsn = LastProcessedLSN
    FROM   dbo.CDCLoadControl
    WHERE  CaptureInstance = 'Sales_SalesOrderHeader';

    SELECT @detail_from_lsn = LastProcessedLSN
    FROM   dbo.CDCLoadControl
    WHERE  CaptureInstance = 'Sales_SalesOrderDetail';

    SET @to_lsn = sys.fn_cdc_get_max_lsn();

    -- If the stored LSN is older than what CDC retains, use the oldest available LSN instead
    IF @header_from_lsn < sys.fn_cdc_get_min_lsn('Sales_SalesOrderHeader')
        SET @header_from_lsn = sys.fn_cdc_get_min_lsn('Sales_SalesOrderHeader');

    IF @detail_from_lsn < sys.fn_cdc_get_min_lsn('Sales_SalesOrderDetail')
        SET @detail_from_lsn = sys.fn_cdc_get_min_lsn('Sales_SalesOrderDetail');

    -- If no new changes exist, exit cleanly
    IF @header_from_lsn >= @to_lsn AND @detail_from_lsn >= @to_lsn
    BEGIN
        PRINT 'No new changes to process.';
        RETURN;
    END

    BEGIN TRAN;

    BEGIN TRY

        -- ----------------------------------------------------------------
        -- 2. Apply header-driven changes
        --    Handles status/date updates on existing fact rows where only
        --    the header changed
        -- ----------------------------------------------------------------
        MERGE GlobomanticsDW.dbo.FactSalesOrder AS tgt
        USING (
            SELECT
                h.SalesOrderID,
                h.OrderDate,
                h.DueDate,
                h.ShipDate,
                h.Status,
                h.CustomerID,
                h.TerritoryID,
                h.__$operation AS op
            FROM cdc.fn_cdc_get_net_changes_Sales_SalesOrderHeader(
                    @header_from_lsn, @to_lsn, 'all with mask'
                ) h
        ) AS src
            ON tgt.SalesOrderID = src.SalesOrderID

        WHEN MATCHED AND src.op = 1 THEN
            DELETE

        WHEN MATCHED AND src.op != 1 THEN
            UPDATE SET
                tgt.OrderDate   = src.OrderDate,
                tgt.DueDate     = src.DueDate,
                tgt.ShipDate    = src.ShipDate,
                tgt.Status      = src.Status,
                tgt.CustomerID  = src.CustomerID,
                tgt.TerritoryID = src.TerritoryID;

        -- ----------------------------------------------------------------
        -- 3. Apply detail-driven changes
        --    Handles new line items, updated line items, and deleted line
        --    items; joins to header for current header column values
        -- ----------------------------------------------------------------
        MERGE GlobomanticsDW.dbo.FactSalesOrder AS tgt
        USING (
            SELECT
                d.SalesOrderID,
                d.SalesOrderDetailID,
                h.OrderDate,
                h.DueDate,
                h.ShipDate,
                h.Status,
                h.CustomerID,
                h.TerritoryID,
                d.ProductID,
                d.OrderQty,
                d.UnitPrice,
                d.LineTotal,
                d.__$operation AS op
            FROM cdc.fn_cdc_get_net_changes_Sales_SalesOrderDetail(
                    @detail_from_lsn, @to_lsn, 'all with mask'
                ) d
            LEFT JOIN Sales.SalesOrderHeader h ON d.SalesOrderID = h.SalesOrderID
        ) AS src
            ON tgt.SalesOrderID = src.SalesOrderID
        AND tgt.SalesOrderDetailID = src.SalesOrderDetailID

        WHEN MATCHED AND src.op = 1 THEN
            DELETE

        WHEN MATCHED AND src.op != 1 THEN
            UPDATE SET
                tgt.OrderDate   = src.OrderDate,
                tgt.DueDate     = src.DueDate,
                tgt.ShipDate    = src.ShipDate,
                tgt.Status      = src.Status,
                tgt.CustomerID  = src.CustomerID,
                tgt.TerritoryID = src.TerritoryID,
                tgt.ProductID   = src.ProductID,
                tgt.OrderQty    = src.OrderQty,
                tgt.UnitPrice   = src.UnitPrice,
                tgt.LineTotal   = src.LineTotal

        WHEN NOT MATCHED AND src.op != 1 THEN
            INSERT (SalesOrderID, SalesOrderDetailID, OrderDate, DueDate, ShipDate,
                    Status, CustomerID, TerritoryID, ProductID, OrderQty, UnitPrice, LineTotal)
            VALUES (src.SalesOrderID, src.SalesOrderDetailID, src.OrderDate, src.DueDate,
                    src.ShipDate, src.Status, src.CustomerID, src.TerritoryID, src.ProductID,
                    src.OrderQty, src.UnitPrice, src.LineTotal);

        -- ----------------------------------------------------------------
        -- 4. Advance the control LSN for both capture instances
        -- ----------------------------------------------------------------
        UPDATE dbo.CDCLoadControl
        SET    LastProcessedLSN = @to_lsn,
            LastRunTime      = GETDATE()
        WHERE  CaptureInstance IN ('Sales_SalesOrderHeader', 'Sales_SalesOrderDetail');

        COMMIT TRAN;

        PRINT 'Incremental load complete. Processed LSN range: '
            + CONVERT(VARCHAR, @header_from_lsn, 1) + ' to ' + CONVERT(VARCHAR, @to_lsn, 1);

    END TRY
    BEGIN CATCH
        ROLLBACK TRAN;
        PRINT 'Incremental load failed. Transaction rolled back. Error: ' + ERROR_MESSAGE();
    END CATCH;

END;
GO


-- Why fn_cdc_get_net_changes instead of fn_cdc_get_all_changes?
-- get_net_changes returns only the final state of each row within the window — if a row was inserted and then updated three times, you get one row reflecting the end state. 
-- This is almost always what an incremental load wants. 
-- get_all_changes returns every individual operation, which is useful for auditing but would require de-duplication logic here.

-- 2.3: Execute the Load
-- Run the procedure for the first time.

USE Globomantics;
GO
EXEC dbo.usp_IncrementalLoad_Sales;
GO

-- Inspect the result.

-- Check Data Warehouse table
SELECT * FROM GlobomanticsDW.dbo.FactSalesOrder ORDER BY SalesOrderID;

-- Check that the control table advanced
SELECT * FROM dbo.CDCLoadControl;