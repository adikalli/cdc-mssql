
-- Simulate changes.

-- Save this value for later
DECLARE @before_lsn BINARY(10) = sys.fn_cdc_get_max_lsn();
SELECT @before_lsn AS before_lsn;

-- Simulate a new sale
USE Globomantics;
GO

-- Insert a header row
INSERT INTO Sales.SalesOrderHeader (
    RevisionNumber, OrderDate, DueDate, ShipDate, Status, OnlineOrderFlag,
    PurchaseOrderNumber, AccountNumber, CustomerID,
    SalesPersonID, TerritoryID, BillToAddressID, ShipToAddressID,
    ShipMethodID, CreditCardID, CreditCardApprovalCode, CurrencyRateID,
    SubTotal, TaxAmt, Freight, Comment, rowguid, ModifiedDate
)
VALUES (
    1, GETDATE(), DATEADD(day, 7, GETDATE()), NULL, 1, 1,
    'PO-LAB-001', '10-4020-000000', 29825,
    NULL, 1, 985, 985,
    5, NULL, NULL, NULL,
    1000.00, 80.00, 25.00, 'CDC Lab test order', NEWID(), GETDATE()
);

-- Capture the new SalesOrderID and display it
DECLARE @new_order_id INT = (SELECT MAX(SalesOrderID) FROM Sales.SalesOrderHeader);
SELECT @new_order_id AS new_order_id;

-- Insert a detail row for that order (run with the declare above)
INSERT INTO Sales.SalesOrderDetail (
    SalesOrderID, CarrierTrackingNumber, OrderQty, ProductID,
    SpecialOfferID, UnitPrice, UnitPriceDiscount, rowguid, ModifiedDate
)
VALUES (
    @new_order_id, NULL, 2, 776, 1, 500.00, 0.00, NEWID(), GETDATE()
);

-- Simulate a sale update
-- Update the Status and ShipDate on an existing order
UPDATE Sales.SalesOrderHeader
SET    Status   = 2,                    -- Shipped
    ShipDate = GETDATE(),
    ModifiedDate = GETDATE()
WHERE  SalesOrderID = (
    SELECT TOP 1 SalesOrderID
    FROM Sales.SalesOrderHeader
    WHERE Status = 1               -- In process
    ORDER BY SalesOrderID
);

-- Simulate an order removal
-- Delete the detail row first (FK constraint)
DELETE FROM Sales.SalesOrderDetail
WHERE SalesOrderID = '43659';

DELETE FROM Sales.SalesOrderHeader
WHERE SalesOrderID = '43659';

-- Confirm that CDC captured all three change types (this may take a moment to populate). Replace the text <paste your saved value here> with the LSN you saved earlier.

DECLARE @before_lsn BINARY(10) = <paste your saved value here>;
DECLARE @after_lsn  BINARY(10) = sys.fn_cdc_get_max_lsn();

-- Check SalesOrderHeader changes
SELECT
    __$operation,          -- 1=delete, 2=insert, 3=before-update, 4=after-update
    __$start_lsn,
    SalesOrderID,
    Status,
    ShipDate
FROM cdc.fn_cdc_get_all_changes_Sales_SalesOrderHeader(
    @before_lsn, @after_lsn, 'all update old'
)
ORDER BY __$start_lsn, __$seqval;

-- Check SalesOrderDetail changes
SELECT
    __$operation,
    SalesOrderID,
    SalesOrderDetailID,
    ProductID,
    OrderQty
FROM cdc.fn_cdc_get_all_changes_Sales_SalesOrderDetail(
    @before_lsn, @after_lsn, 'all update old'
)
ORDER BY __$start_lsn, __$seqval;

-- You should see rows for all three operations across both change functions.

-- Interpreting __$operation:

-- Value	Meaning
-- 1	DELETE
-- 2	INSERT
-- 3	UPDATE (before-image)
-- 4	UPDATE (after-image)
-- The 'all update old' filter flag returns both the before- and after-image for updates. The 'all' flag returns only the after-image. For an incremental load, 'all' is usually sufficient; 'all update old' is useful for auditing.
