"""
sql_queries.py - every SQL statement used by the adventureworks_full_etl DAG.
Owned by Partner B. Imported by dags/adventureworks_full_etl.py.
"""

# 1. EXTRACT queries (T-SQL, executed on SQL Server)
EXTRACT_PRODUCT_SQL = """
SELECT ProductID, Name, ProductNumber, Color, StandardCost, ListPrice, ModifiedDate
FROM Production.Product;
"""

# LEFT JOINs keep store (reseller) customers, who have no Person row.
# An inner join would drop them, and then their sales could not be loaded.
EXTRACT_CUSTOMER_SQL = """
SELECT c.CustomerID, c.PersonID, c.StoreID, c.TerritoryID,
       p.FirstName, p.LastName,
       COALESCE(p.FirstName + ' ' + p.LastName, st.Name) AS CustomerName
FROM Sales.Customer c
LEFT JOIN Person.Person p ON p.BusinessEntityID = c.PersonID
LEFT JOIN Sales.Store  st ON st.BusinessEntityID = c.StoreID;
"""

EXTRACT_TERRITORY_SQL = """
SELECT TerritoryID, Name, CountryRegionCode, [Group] AS TerritoryGroup
FROM Sales.SalesTerritory;
"""

# Header + detail joined in the source query (required by the brief)
EXTRACT_SALES_SQL = """
SELECT d.SalesOrderID, d.SalesOrderDetailID, h.OrderDate, h.CustomerID, h.TerritoryID,
       d.ProductID, d.OrderQty, d.UnitPrice, d.UnitPriceDiscount, d.LineTotal
FROM Sales.SalesOrderHeader h
JOIN Sales.SalesOrderDetail d ON d.SalesOrderID = h.SalesOrderID;
"""

# 2. DIMENSION SQL (PostgreSQL)

# Change date for this run = day after the latest order already loaded.
# First run: FactSales is empty -> NOW() (nothing gets expired on the first run anyway).
EFFECTIVE_TS_SQL = """
SELECT COALESCE(MAX(d.FullDate) + INTERVAL '1 day', NOW()::timestamp)::timestamp
FROM dw.FactSales f
JOIN dw.DimDate d ON d.DateKey = f.DateKey;
"""

# SCD2 step A - EXPIRE: close the current version of every product whose price changed
SCD2_EXPIRE_SQL = """
UPDATE dw.DimProduct d
SET    ValidTo   = %(eff)s,
       IsCurrent = FALSE
FROM   stg.Product_Raw s
WHERE  d.ProductID = s.ProductID
  AND  d.IsCurrent = TRUE
  AND  d.ListPrice IS DISTINCT FROM s.ListPrice;
"""

# SCD2 step B - INSERT: any staged product that now has no current row gets one.
#   * product seen before (it was just expired) -> new version starts at the change date
#   * brand-new product                          -> valid for all history (1900-01-01)
SCD2_INSERT_SQL = """
INSERT INTO dw.DimProduct
       (ProductID, ProductName, ProductNumber, Color, StandardCost, ListPrice,
        ValidFrom, ValidTo, IsCurrent)
SELECT s.ProductID, s.Name, s.ProductNumber, s.Color, s.StandardCost, s.ListPrice,
       CASE WHEN EXISTS (SELECT 1 FROM dw.DimProduct h WHERE h.ProductID = s.ProductID)
            THEN %(eff)s::timestamp
            ELSE TIMESTAMP '1900-01-01'
       END,
       TIMESTAMP '9999-12-31',
       TRUE
FROM stg.Product_Raw s
WHERE NOT EXISTS (SELECT 1 FROM dw.DimProduct c
                  WHERE c.ProductID = s.ProductID AND c.IsCurrent);
"""

# SCD1 upsert: insert new customers, overwrite names of existing ones (only if something changed)
LOAD_DIM_CUSTOMER_SQL = """
INSERT INTO dw.DimCustomer AS t (CustomerID, PersonID, StoreID, FirstName, LastName, CustomerName, TerritoryID, LastUpdated)
SELECT CustomerID, PersonID, StoreID, FirstName, LastName, CustomerName, TerritoryID, NOW()
FROM stg.Customer_Raw
ON CONFLICT (CustomerID) DO UPDATE
SET FirstName    = EXCLUDED.FirstName,
    LastName     = EXCLUDED.LastName,
    CustomerName = EXCLUDED.CustomerName,
    PersonID     = EXCLUDED.PersonID,
    StoreID      = EXCLUDED.StoreID,
    TerritoryID  = EXCLUDED.TerritoryID,
    LastUpdated  = NOW()
WHERE (t.FirstName, t.LastName, t.CustomerName, t.TerritoryID)
      IS DISTINCT FROM
      (EXCLUDED.FirstName, EXCLUDED.LastName, EXCLUDED.CustomerName, EXCLUDED.TerritoryID);
"""

# SCD1 upsert for territories
LOAD_DIM_TERRITORY_SQL = """
INSERT INTO dw.DimSalesTerritory AS t (TerritoryID, TerritoryName, CountryRegionCode, TerritoryGroup, LastUpdated)
SELECT TerritoryID, Name, CountryRegionCode, TerritoryGroup, NOW()
FROM stg.Territory_Raw
ON CONFLICT (TerritoryID) DO UPDATE
SET TerritoryName     = EXCLUDED.TerritoryName,
    CountryRegionCode = EXCLUDED.CountryRegionCode,
    TerritoryGroup    = EXCLUDED.TerritoryGroup,
    LastUpdated       = NOW()
WHERE (t.TerritoryName, t.CountryRegionCode, t.TerritoryGroup)
      IS DISTINCT FROM
      (EXCLUDED.TerritoryName, EXCLUDED.CountryRegionCode, EXCLUDED.TerritoryGroup);
"""

# One row per calendar day between the first and last order date (re-runs only add missing days)
LOAD_DIM_DATE_SQL = """
INSERT INTO dw.DimDate (DateKey, FullDate, Year, Quarter, Month, MonthName, Day, DayOfWeek, DayName, IsWeekend)
SELECT TO_CHAR(g.dt, 'YYYYMMDD')::INT,
       g.dt::DATE,
       EXTRACT(YEAR    FROM g.dt)::INT,
       EXTRACT(QUARTER FROM g.dt)::INT,
       EXTRACT(MONTH   FROM g.dt)::INT,
       TO_CHAR(g.dt, 'FMMonth'),
       EXTRACT(DAY     FROM g.dt)::INT,
       EXTRACT(ISODOW  FROM g.dt)::INT,
       TO_CHAR(g.dt, 'FMDay'),
       EXTRACT(ISODOW  FROM g.dt) IN (6, 7)
FROM generate_series(
        (SELECT MIN(OrderDate)::DATE FROM stg.Sales_Raw),
        (SELECT MAX(OrderDate)::DATE FROM stg.Sales_Raw),
        INTERVAL '1 day') AS g(dt)
ON CONFLICT (DateKey) DO NOTHING;
"""

# 3. FACT SQL (PostgreSQL) - reload with the time-aware join

LOAD_FACT_SALES_SQL = """
INSERT INTO dw.FactSales
       (SalesOrderID, SalesOrderDetailID, DateKey, ProductKey, CustomerKey, TerritoryKey,
        OrderQty, UnitPrice, UnitPriceDiscount, LineTotal)
SELECT s.SalesOrderID, s.SalesOrderDetailID,
       dd.DateKey, dp.ProductKey, dc.CustomerKey, dt.TerritoryKey,
       s.OrderQty, s.UnitPrice, s.UnitPriceDiscount, s.LineTotal
FROM stg.Sales_Raw s
JOIN dw.DimDate           dd ON dd.FullDate    = s.OrderDate::DATE
JOIN dw.DimCustomer       dc ON dc.CustomerID  = s.CustomerID
JOIN dw.DimSalesTerritory dt ON dt.TerritoryID = s.TerritoryID
-- THE HARD PART: pick the product version that was valid on the order date
JOIN dw.DimProduct        dp ON dp.ProductID   = s.ProductID
                            AND s.OrderDate   >= dp.ValidFrom
                            AND s.OrderDate   <  dp.ValidTo;
"""