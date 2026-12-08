-- Q1. Row counts (dimension screenshot + fact screenshot)
SELECT 'DimProduct (all versions)' AS table_name, COUNT(*) AS row_count FROM dw.DimProduct
UNION ALL SELECT 'DimProduct (current only)', COUNT(*) FROM dw.DimProduct WHERE IsCurrent
UNION ALL SELECT 'DimCustomer',       COUNT(*) FROM dw.DimCustomer
UNION ALL SELECT 'DimSalesTerritory', COUNT(*) FROM dw.DimSalesTerritory
UNION ALL SELECT 'DimDate',           COUNT(*) FROM dw.DimDate
UNION ALL SELECT 'stg.Sales_Raw',     COUNT(*) FROM stg.Sales_Raw
UNION ALL SELECT 'FactSales',         COUNT(*) FROM dw.FactSales;

-- Q2. SCD Type 2 history: every product that has more than one version
SELECT ProductKey, ProductID, ProductName, ListPrice, ValidFrom, ValidTo, IsCurrent
FROM dw.DimProduct
WHERE ProductID IN (SELECT ProductID FROM dw.DimProduct GROUP BY ProductID HAVING COUNT(*) > 1)
ORDER BY ProductID, ValidFrom;

-- Q2b. (initial load) no history yet, so show a sample of the dimension
SELECT ProductKey, ProductID, ProductName, ListPrice, ValidFrom, ValidTo, IsCurrent
FROM dw.DimProduct ORDER BY ProductID LIMIT 20;

-- Q3. Products sold at more than one unit price, and how many versions those sales link to
--     After the incremental load, the 40 re-priced products show versions_used = 2.
SELECT p.ProductID, MAX(p.ProductName) AS product_name,
       COUNT(DISTINCT f.UnitPrice)  AS distinct_unit_prices,
       COUNT(DISTINCT f.ProductKey) AS versions_used,
       COUNT(*)                     AS sales_lines
FROM dw.FactSales f
JOIN dw.DimProduct p ON p.ProductKey = f.ProductKey
GROUP BY p.ProductID
HAVING COUNT(DISTINCT f.UnitPrice) > 1
ORDER BY versions_used DESC, sales_lines DESC
LIMIT 15;

-- Q4. One product, summarised per version (screenshot-friendly: one row per ProductKey)
--     974 = Road-350-W Yellow, 42 (re-priced 1700.99 -> 1871.089 in Source 2). Change the ID to use another product.
SELECT p.ProductID, p.ProductName, f.ProductKey, p.ListPrice AS version_list_price,
       p.ValidFrom, p.ValidTo, p.IsCurrent,
       COUNT(*)                    AS sales_lines,
       COUNT(DISTINCT f.UnitPrice) AS distinct_unit_prices,
       MIN(f.UnitPrice)            AS min_unit_price,
       MAX(f.UnitPrice)            AS max_unit_price,
       MIN(d.FullDate)             AS first_order,
       MAX(d.FullDate)             AS last_order
FROM dw.FactSales f
JOIN dw.DimProduct p ON p.ProductKey = f.ProductKey
JOIN dw.DimDate    d ON d.DateKey    = f.DateKey
WHERE p.ProductID = 974            -- <== product to show
GROUP BY p.ProductID, p.ProductName, f.ProductKey, p.ListPrice, p.ValidFrom, p.ValidTo, p.IsCurrent
ORDER BY p.ValidFrom;

-- Q4b. The same product's most common unit prices and the ProductKey each sale is linked to
SELECT p.ProductID, f.UnitPrice, f.ProductKey, p.ListPrice AS version_list_price, COUNT(*) AS sales_lines
FROM dw.FactSales f
JOIN dw.DimProduct p ON p.ProductKey = f.ProductKey
WHERE p.ProductID = 974            -- <== same product as Q4
GROUP BY p.ProductID, f.UnitPrice, f.ProductKey, p.ListPrice
ORDER BY sales_lines DESC
LIMIT 10;

-- Q4c. (incremental load) The last 5 sales on the OLD version and the first 5 on the NEW version
(SELECT d.FullDate, f.SalesOrderID, f.ProductKey, p.ListPrice AS version_list_price, f.UnitPrice, p.IsCurrent
 FROM dw.FactSales f
 JOIN dw.DimProduct p ON p.ProductKey = f.ProductKey
 JOIN dw.DimDate    d ON d.DateKey    = f.DateKey
 WHERE p.ProductID = 974 AND NOT p.IsCurrent
 ORDER BY d.FullDate DESC, f.SalesOrderID DESC LIMIT 5)
UNION ALL
(SELECT d.FullDate, f.SalesOrderID, f.ProductKey, p.ListPrice, f.UnitPrice, p.IsCurrent
 FROM dw.FactSales f
 JOIN dw.DimProduct p ON p.ProductKey = f.ProductKey
 JOIN dw.DimDate    d ON d.DateKey    = f.DateKey
 WHERE p.ProductID = 974 AND p.IsCurrent
 ORDER BY d.FullDate, f.SalesOrderID LIMIT 5)
ORDER BY 1, 2;

-- Q5. Orphan check: staged sales lines that would NOT find a dimension row (all should be 0)
SELECT 'no product version' AS problem, COUNT(*) FROM stg.Sales_Raw s
 WHERE NOT EXISTS (SELECT 1 FROM dw.DimProduct p WHERE p.ProductID = s.ProductID
                   AND s.OrderDate >= p.ValidFrom AND s.OrderDate < p.ValidTo)
UNION ALL SELECT 'no customer', COUNT(*) FROM stg.Sales_Raw s
 WHERE NOT EXISTS (SELECT 1 FROM dw.DimCustomer c WHERE c.CustomerID = s.CustomerID)
UNION ALL SELECT 'no territory', COUNT(*) FROM stg.Sales_Raw s
 WHERE NOT EXISTS (SELECT 1 FROM dw.DimSalesTerritory t WHERE t.TerritoryID = s.TerritoryID)
UNION ALL SELECT 'no date', COUNT(*) FROM stg.Sales_Raw s
 WHERE NOT EXISTS (SELECT 1 FROM dw.DimDate d WHERE d.FullDate = s.OrderDate::DATE);

-- Q6. (incremental load) Sales of re-priced products dated on/after the change:
--     they must use the NEW (current) version. Expected: 1,427 rows, all IsCurrent = true
SELECT d.FullDate, p.ProductID, p.ProductName, f.ProductKey,
       p.ListPrice AS version_list_price, f.UnitPrice, p.IsCurrent
FROM dw.FactSales f
JOIN dw.DimDate    d ON d.DateKey    = f.DateKey
JOIN dw.DimProduct p ON p.ProductKey = f.ProductKey
WHERE p.ProductID IN (SELECT ProductID FROM dw.DimProduct GROUP BY ProductID HAVING COUNT(*) > 1)
  AND d.FullDate >= (SELECT MIN(ValidFrom) FROM dw.DimProduct WHERE ValidFrom > '1900-01-01')
ORDER BY p.ProductID, d.FullDate;
