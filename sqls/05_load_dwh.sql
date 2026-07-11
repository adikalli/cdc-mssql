-- Objective 3 – Validate and Operate the Incremental Load
-- 3.1: Run the Load Across Multiple Change Cycles
-- Update an approved order to "Cancelled" status.

USE Globomantics;
GO

UPDATE Sales.SalesOrderHeader
SET    Status       = 6,
    ShipDate     = GETDATE(),
    ModifiedDate = GETDATE()
WHERE Status = 2;
After waiting a few seconds for CDC to capture the changes, run the load.

USE Globomantics;
EXEC dbo.usp_IncrementalLoad_Sales;

-- Spot-check that the updated rows appear in the Data Warehouse.

SELECT SalesOrderID, Status, ShipDate
FROM   GlobomanticsDW.dbo.FactSalesOrder
WHERE  Status = 6
ORDER BY SalesOrderID DESC;

-- Insert a new order, then immediately update it.

USE Globomantics;
GO

INSERT INTO Sales.SalesOrderHeader (
    RevisionNumber, OrderDate, DueDate, ShipDate, Status, OnlineOrderFlag,
    PurchaseOrderNumber, AccountNumber, CustomerID,
    SalesPersonID, TerritoryID, BillToAddressID, ShipToAddressID,
    ShipMethodID, CreditCardID, CreditCardApprovalCode, CurrencyRateID,
    SubTotal, TaxAmt, Freight, Comment, rowguid, ModifiedDate
)
VALUES (
    1, GETDATE(), DATEADD(day,7,GETDATE()), NULL, 1, 1,
    'PO-LAB-002', '10-4020-000001', 29825,
    NULL, 1, 985, 985, 5, NULL, NULL, NULL,
    2000.00, 160.00, 50.00, 'CDC Lab cycle 3', NEWID(), GETDATE()
);

DECLARE @id2 INT = (SELECT MAX(SalesOrderID) FROM Sales.SalesOrderHeader);

INSERT INTO Sales.SalesOrderDetail (
    SalesOrderID, CarrierTrackingNumber, OrderQty, ProductID,
    SpecialOfferID, UnitPrice, UnitPriceDiscount, rowguid, ModifiedDate
)
VALUES (@id2, NULL, 4, 709, 1, 500.00, 0.00, NEWID(), GETDATE());

-- Immediately update status before the next load run
UPDATE Sales.SalesOrderHeader
SET    Status = 2, ModifiedDate = GETDATE()   -- Approved
WHERE  SalesOrderID = @id2;

-- Wait a few seconds, then run the load.

USE Globomantics;
EXEC dbo.usp_IncrementalLoad_Sales;

-- Verify the results.

SELECT SalesOrderID, Status
FROM   GlobomanticsDW.dbo.FactSalesOrder
WHERE  Status = 2
ORDER BY SalesOrderID DESC;

-- Expected result: The new order should appear in FactSalesOrder with Status = 2 (Approved), not Status = 1 (In process). 
-- This confirms that get_net_changes collapsed the insert + update into a single row reflecting the final state.
