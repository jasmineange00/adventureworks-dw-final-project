-- Creates the staging and warehouse tables
CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS dw;

-- Staging tables
CREATE TABLE IF NOT EXISTS stg.Product_Raw (
    ProductID      INT,
    Name           VARCHAR(100),
    ProductNumber  VARCHAR(50),
    Color          VARCHAR(30),
    StandardCost   NUMERIC(19,4),
    ListPrice      NUMERIC(19,4),
    ModifiedDate   TIMESTAMP
);

CREATE TABLE IF NOT EXISTS stg.Customer_Raw (
    CustomerID    INT,
    PersonID      INT,
    StoreID       INT,
    TerritoryID   INT,
    FirstName     VARCHAR(100),
    LastName      VARCHAR(100),
    CustomerName  VARCHAR(200)
);

CREATE TABLE IF NOT EXISTS stg.Territory_Raw (
    TerritoryID        INT,
    Name               VARCHAR(100),
    CountryRegionCode  VARCHAR(10),
    TerritoryGroup     VARCHAR(50)
);

CREATE TABLE IF NOT EXISTS stg.Sales_Raw (
    SalesOrderID        INT,
    SalesOrderDetailID  INT,
    OrderDate           TIMESTAMP,
    CustomerID          INT,
    TerritoryID         INT,
    ProductID           INT,
    OrderQty            SMALLINT,
    UnitPrice           NUMERIC(19,4),
    UnitPriceDiscount   NUMERIC(19,4),
    LineTotal           NUMERIC(38,6)
);

-- DimProduct (SCD Type 2)
CREATE TABLE IF NOT EXISTS dw.DimProduct (
    ProductKey     SERIAL PRIMARY KEY,           -- surrogate key
    ProductID      INT NOT NULL,                 -- business key
    ProductName    VARCHAR(100),
    ProductNumber  VARCHAR(50),
    Color          VARCHAR(30),
    StandardCost   NUMERIC(19,4),
    ListPrice      NUMERIC(19,4),
    ValidFrom      TIMESTAMP NOT NULL,
    ValidTo        TIMESTAMP NOT NULL DEFAULT '9999-12-31',
    IsCurrent      BOOLEAN   NOT NULL DEFAULT TRUE
);
-- only one current row per product
CREATE UNIQUE INDEX IF NOT EXISTS ux_dimproduct_current
    ON dw.DimProduct (ProductID) WHERE IsCurrent;
-- for the time-aware join
CREATE INDEX IF NOT EXISTS ix_dimproduct_lookup
    ON dw.DimProduct (ProductID, ValidFrom, ValidTo);

-- DimCustomer (SCD Type 1)
CREATE TABLE IF NOT EXISTS dw.DimCustomer (
    CustomerKey   SERIAL PRIMARY KEY,
    CustomerID    INT NOT NULL UNIQUE,
    PersonID      INT,
    StoreID       INT,
    FirstName     VARCHAR(100),
    LastName      VARCHAR(100),
    CustomerName  VARCHAR(200),
    TerritoryID   INT,
    LastUpdated   TIMESTAMP NOT NULL DEFAULT NOW()
);

-- DimSalesTerritory (SCD Type 1)
CREATE TABLE IF NOT EXISTS dw.DimSalesTerritory (
    TerritoryKey       SERIAL PRIMARY KEY,
    TerritoryID        INT NOT NULL UNIQUE,
    TerritoryName      VARCHAR(100),
    CountryRegionCode  VARCHAR(10),
    TerritoryGroup     VARCHAR(50),
    LastUpdated        TIMESTAMP NOT NULL DEFAULT NOW()
);

-- DimDate
CREATE TABLE IF NOT EXISTS dw.DimDate (
    DateKey    INT PRIMARY KEY,          -- YYYYMMDD
    FullDate   DATE NOT NULL UNIQUE,
    Year       INT,
    Quarter    INT,
    Month      INT,
    MonthName  VARCHAR(10),
    Day        INT,
    DayOfWeek  INT,
    DayName    VARCHAR(10),
    IsWeekend  BOOLEAN
);

-- FactSales
CREATE TABLE IF NOT EXISTS dw.FactSales (
    SalesKey            BIGSERIAL PRIMARY KEY,
    SalesOrderID        INT NOT NULL,
    SalesOrderDetailID  INT NOT NULL UNIQUE,
    DateKey             INT NOT NULL REFERENCES dw.DimDate(DateKey),
    ProductKey          INT NOT NULL REFERENCES dw.DimProduct(ProductKey),
    CustomerKey         INT NOT NULL REFERENCES dw.DimCustomer(CustomerKey),
    TerritoryKey        INT NOT NULL REFERENCES dw.DimSalesTerritory(TerritoryKey),
    OrderQty            SMALLINT,
    UnitPrice           NUMERIC(19,4),
    UnitPriceDiscount   NUMERIC(19,4),
    LineTotal           NUMERIC(38,6),
    LoadedAt            TIMESTAMP NOT NULL DEFAULT NOW()
);