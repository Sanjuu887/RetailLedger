/*
===============================================================================
RetailLedger - Staging Load, Star Schema ETL & Data Quality Validation
File: sql/02_etl_load_and_dq.sql
Target Engine: Microsoft SQL Server 2019 / 2022 (T-SQL)

Instructions:
  - For Linux Docker SQL Server containers, copy the raw CSV once into the container:
      docker cp data/raw/retail_store_inventory.csv retailledger-sql:/tmp/retail_store_inventory.csv
  - For native Windows SQL Server, verify the fallback path under @CsvPath matches your repo.
  - This script is idempotent and safe to rerun (truncates staging/fact and upserts dimensions).
===============================================================================
*/

USE RetailLedgerDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------------
   1. Bulk Load Raw CSV into Staging (Auto-selects Linux Docker vs Windows path)
--------------------------------------------------------------------------- */
TRUNCATE TABLE stg.raw_retail_inventory;
GO

DECLARE @CsvPath NVARCHAR(400);
DECLARE @CodepageOpt NVARCHAR(50);
SELECT
    @CsvPath = CASE
        WHEN host_platform = 'Linux' THEN N'/tmp/retail_store_inventory.csv'
        ELSE N'C:\SANJU\OneDrive\Documents\phase\projects\RetailLodger\data\raw\retail_store_inventory.csv'
    END,
    @CodepageOpt = CASE
        WHEN host_platform = 'Linux' THEN N''
        ELSE N', CODEPAGE = ''65001'''
    END
FROM sys.dm_os_host_info;

DECLARE @BulkSql NVARCHAR(MAX) = N'
BULK INSERT stg.raw_retail_inventory
FROM ''' + @CsvPath + N'''
WITH (
    FIRSTROW = 2,
    FIELDTERMINATOR = '','',
    ROWTERMINATOR = ''0x0d0a'',
    TABLOCK' + @CodepageOpt + N'
);';

EXEC sp_executesql @BulkSql;
GO

-- Strip any residual carriage returns on cross-platform CSV loads
UPDATE stg.raw_retail_inventory
SET Seasonality = LTRIM(RTRIM(REPLACE(Seasonality, CHAR(13), '')));
GO

/* ---------------------------------------------------------------------------
   2. Populate Conformed Dimensions
--------------------------------------------------------------------------- */
INSERT INTO dw.dim_date (
    Date_Key, Full_Date, [Year], [Quarter], Year_Quarter,
    Month_Number, Month_Name, Month_Short, Year_Month,
    Day_of_Month, Day_of_Week_Num, Day_Name, Is_Weekend, Is_Complete_Month
)
SELECT DISTINCT
    CAST(CONVERT(CHAR(8), d.Parsed_Date, 112) AS INT) AS Date_Key,
    d.Parsed_Date AS Full_Date,
    YEAR(d.Parsed_Date) AS [Year],
    DATEPART(QUARTER, d.Parsed_Date) AS [Quarter],
    CONCAT(YEAR(d.Parsed_Date), 'Q', DATEPART(QUARTER, d.Parsed_Date)) AS Year_Quarter,
    MONTH(d.Parsed_Date) AS Month_Number,
    DATENAME(MONTH, d.Parsed_Date) AS Month_Name,
    LEFT(DATENAME(MONTH, d.Parsed_Date), 3) AS Month_Short,
    FORMAT(d.Parsed_Date, 'yyyy-MM') AS Year_Month,
    DAY(d.Parsed_Date) AS Day_of_Month,
    ((DATEPART(WEEKDAY, d.Parsed_Date) + @@DATEFIRST - 2) % 7) + 1 AS Day_of_Week_Num, -- ISO 1=Mon..7=Sun
    DATENAME(WEEKDAY, d.Parsed_Date) AS Day_Name,
    CASE WHEN (((DATEPART(WEEKDAY, d.Parsed_Date) + @@DATEFIRST - 2) % 7) + 1) IN (6, 7) THEN 1 ELSE 0 END AS Is_Weekend,
    CASE WHEN d.Parsed_Date <= '2023-12-31' THEN 1 ELSE 0 END AS Is_Complete_Month
FROM (
    SELECT DISTINCT CONVERT(DATE, Date_Str, 105) AS Parsed_Date
    FROM stg.raw_retail_inventory
) d
WHERE NOT EXISTS (
    SELECT 1 FROM dw.dim_date tgt WHERE tgt.Full_Date = d.Parsed_Date
);
GO

INSERT INTO dw.dim_store (Store_ID, Store_Name)
SELECT DISTINCT s.Store_ID, CONCAT('Store ', s.Store_ID)
FROM stg.raw_retail_inventory s
WHERE NOT EXISTS (SELECT 1 FROM dw.dim_store tgt WHERE tgt.Store_ID = s.Store_ID);
GO

INSERT INTO dw.dim_product (Product_ID, Product_Label)
SELECT DISTINCT s.Product_ID, CONCAT('SKU ', s.Product_ID)
FROM stg.raw_retail_inventory s
WHERE NOT EXISTS (SELECT 1 FROM dw.dim_product tgt WHERE tgt.Product_ID = s.Product_ID);
GO

INSERT INTO dw.dim_category (Category_Name)
SELECT DISTINCT s.Category
FROM stg.raw_retail_inventory s
WHERE NOT EXISTS (SELECT 1 FROM dw.dim_category tgt WHERE tgt.Category_Name = s.Category);
GO

INSERT INTO dw.dim_region (Region_Name)
SELECT DISTINCT s.Region
FROM stg.raw_retail_inventory s
WHERE NOT EXISTS (SELECT 1 FROM dw.dim_region tgt WHERE tgt.Region_Name = s.Region);
GO

INSERT INTO dw.dim_market_context (Weather_Condition, Seasonality, Holiday_Promotion, Promo_Label)
SELECT DISTINCT
    s.Weather_Condition,
    s.Seasonality,
    s.Holiday_Promotion,
    CASE WHEN s.Holiday_Promotion = 1 THEN 'Promo/Holiday' ELSE 'Regular Day' END
FROM stg.raw_retail_inventory s
WHERE NOT EXISTS (
    SELECT 1
    FROM dw.dim_market_context tgt
    WHERE tgt.Weather_Condition = s.Weather_Condition
      AND tgt.Seasonality = s.Seasonality
      AND tgt.Holiday_Promotion = s.Holiday_Promotion
);
GO

/* ---------------------------------------------------------------------------
   3. Populate Fact Table (Idempotent Reload)
--------------------------------------------------------------------------- */
TRUNCATE TABLE dw.fact_daily_inventory_sales;
GO

INSERT INTO dw.fact_daily_inventory_sales (
    Date_Key, Store_Key, Product_Key, Category_Key, Region_Key, Context_Key,
    Inventory_Level, Units_Sold, Units_Ordered,
    Demand_Forecast_Raw, Price, Discount_Pct, Competitor_Pricing
)
SELECT
    dd.Date_Key,
    ds.Store_Key,
    dp.Product_Key,
    dc.Category_Key,
    dr.Region_Key,
    dm.Context_Key,
    s.Inventory_Level,
    s.Units_Sold,
    s.Units_Ordered,
    s.Demand_Forecast AS Demand_Forecast_Raw,
    s.Price,
    s.Discount,
    s.Competitor_Pricing
FROM stg.raw_retail_inventory s
INNER JOIN dw.dim_date dd ON dd.Full_Date = CONVERT(DATE, s.Date_Str, 105)
INNER JOIN dw.dim_store ds ON ds.Store_ID = s.Store_ID
INNER JOIN dw.dim_product dp ON dp.Product_ID = s.Product_ID
INNER JOIN dw.dim_category dc ON dc.Category_Name = s.Category
INNER JOIN dw.dim_region dr ON dr.Region_Name = s.Region
INNER JOIN dw.dim_market_context dm
    ON dm.Weather_Condition = s.Weather_Condition
   AND dm.Seasonality = s.Seasonality
   AND dm.Holiday_Promotion = s.Holiday_Promotion;
GO

/* ---------------------------------------------------------------------------
   4. Post-Load Data Quality & Integrity Verification
--------------------------------------------------------------------------- */
SELECT
    (SELECT COUNT(*) FROM stg.raw_retail_inventory)       AS Staging_Row_Count,
    (SELECT COUNT(*) FROM dw.fact_daily_inventory_sales) AS Fact_Row_Count,
    (SELECT COUNT(*) FROM dw.dim_date)                   AS Dim_Date_Count,
    (SELECT COUNT(*) FROM dw.dim_store)                  AS Dim_Store_Count,
    (SELECT COUNT(*) FROM dw.dim_product)                AS Dim_Product_Count,
    (SELECT COUNT(*) FROM dw.dim_category)               AS Dim_Category_Count,
    (SELECT COUNT(*) FROM dw.dim_region)                 AS Dim_Region_Count,
    (SELECT COUNT(*) FROM dw.dim_market_context)         AS Dim_Context_Count;

-- Check anomalies preserved & flagged cleanly
SELECT
    SUM(CASE WHEN Is_Negative_Forecast = 1 THEN 1 ELSE 0 END)       AS Negative_Forecast_Rows,
    SUM(CASE WHEN Is_Zero_Forecast = 1 THEN 1 ELSE 0 END)           AS Zero_Forecast_Rows,
    SUM(CASE WHEN Is_Valid_Forecast = 1 THEN 1 ELSE 0 END)          AS Valid_Forecast_Rows,
    SUM(CASE WHEN Is_Inventory_Depletion_Day = 1 THEN 1 ELSE 0 END) AS Inventory_Depletion_Days,
    SUM(CASE WHEN Units_Sold = 0 THEN 1 ELSE 0 END)                 AS Zero_Sales_Days,
    MIN(Demand_Forecast_Raw)                                        AS Min_Raw_Forecast,
    MAX(Demand_Forecast_Raw)                                        AS Max_Raw_Forecast
FROM dw.fact_daily_inventory_sales;
GO
