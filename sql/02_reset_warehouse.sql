TRUNCATE TABLE dw.FactSales, dw.DimProduct, dw.DimCustomer, dw.DimSalesTerritory, dw.DimDate,
               stg.Product_Raw, stg.Customer_Raw, stg.Territory_Raw, stg.Sales_Raw
RESTART IDENTITY;
