CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS dw;

-- ---------- STAGING: raw copies of the source, truncated every run ----------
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

-- ---------- DIMENSIONS ----------
-- SCD Type 2: one row per VERSION of a product
CREATE TABLE IF NOT EXISTS dw.DimProduct (
    ProductKey     SERIAL PRIMARY KEY,           -- surrogate key (new for every version)
    ProductID      INT NOT NULL,                 -- business key from SQL Server
    ProductName    VARCHAR(100),
    ProductNumber  VARCHAR(50),
    Color          VARCHAR(30),
    StandardCost   NUMERIC(19,4),
    ListPrice      NUMERIC(19,4),
    ValidFrom      TIMESTAMP NOT NULL,
    ValidTo        TIMESTAMP NOT NULL DEFAULT '9999-12-31',
    IsCurrent      BOOLEAN   NOT NULL DEFAULT TRUE
);
-- only 1 current row per product is allowed
CREATE UNIQUE INDEX IF NOT EXISTS ux_dimproduct_current
    ON dw.DimProduct (ProductID) WHERE IsCurrent;
-- speeds up the time-aware lookup in the fact load
CREATE INDEX IF NOT EXISTS ix_dimproduct_lookup
    ON dw.DimProduct (ProductID, ValidFrom, ValidTo);

-- SCD Type 1: one row per customer, overwritten on change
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

-- SCD Type 1
CREATE TABLE IF NOT EXISTS dw.DimSalesTerritory (
    TerritoryKey       SERIAL PRIMARY KEY,
    TerritoryID        INT NOT NULL UNIQUE,
    TerritoryName      VARCHAR(100),
    CountryRegionCode  VARCHAR(10),
    TerritoryGroup     VARCHAR(50),
    LastUpdated        TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS dw.DimDate (
    DateKey    INT PRIMARY KEY,          -- e.g. 20130615
    FullDate   DATE NOT NULL UNIQUE,
    Year       INT,
    Quarter    INT,
    Month      INT,
    MonthName  VARCHAR(10),
    Day        INT,
    DayOfWeek  INT,                      -- 1 = Monday ... 7 = Sunday
    DayName    VARCHAR(10),
    IsWeekend  BOOLEAN
);

-- ---------- FACT ----------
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
