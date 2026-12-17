/*
===============================================================================
RetailLedger - Microsoft SQL Server Star Schema DDL
File: sql/01_schema_ddl.sql
Target Engine: Microsoft SQL Server 2019 / 2022 (T-SQL)

Design Notes:
  Profiling of the 73,100-row dataset confirmed that Store_ID does not uniquely
  determine Region (each store appears across all 4 regions) and Product_ID
  does not uniquely determine Category (each product appears across all 5
  categories). Therefore, Category and Region are modeled as independent
  conformed dimensions rather than attributes of Dim_Store or Dim_Product.
===============================================================================
*/

IF DB_ID('RetailLedgerDB') IS NULL
BEGIN
    CREATE DATABASE RetailLedgerDB;
END;
GO

USE RetailLedgerDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'stg')
    EXEC('CREATE SCHEMA stg');
GO

IF NOT EXISTS (SELECT 1 FROM sys.schemas WHERE name = 'dw')
    EXEC('CREATE SCHEMA dw');
GO

/* ---------------------------------------------------------------------------
   1. Staging Table (Matches raw CSV structure verbatim for safe ingestion)
--------------------------------------------------------------------------- */
IF OBJECT_ID('stg.raw_retail_inventory', 'U') IS NOT NULL
    DROP TABLE stg.raw_retail_inventory;
GO

CREATE TABLE stg.raw_retail_inventory (
    Date_Str            VARCHAR(20)     NOT NULL,
    Store_ID            VARCHAR(10)     NOT NULL,
    Product_ID          VARCHAR(10)     NOT NULL,
    Category            VARCHAR(50)     NOT NULL,
    Region              VARCHAR(20)     NOT NULL,
    Inventory_Level     INT             NOT NULL,
    Units_Sold          INT             NOT NULL,
    Units_Ordered       INT             NOT NULL,
    Demand_Forecast     DECIMAL(10, 2)  NOT NULL,
    Price               DECIMAL(10, 2)  NOT NULL,
    Discount            INT             NOT NULL,
    Weather_Condition   VARCHAR(20)     NOT NULL,
    Holiday_Promotion   BIT             NOT NULL,
    Competitor_Pricing  DECIMAL(10, 2)  NOT NULL,
    Seasonality         VARCHAR(20)     NOT NULL
);
GO

/* ---------------------------------------------------------------------------
   2. Conformed Dimension Tables (dw schema)
--------------------------------------------------------------------------- */
IF OBJECT_ID('dw.fact_daily_inventory_sales', 'U') IS NOT NULL
    DROP TABLE dw.fact_daily_inventory_sales;
GO

IF OBJECT_ID('dw.dim_date', 'U') IS NOT NULL DROP TABLE dw.dim_date;
IF OBJECT_ID('dw.dim_store', 'U') IS NOT NULL DROP TABLE dw.dim_store;
IF OBJECT_ID('dw.dim_product', 'U') IS NOT NULL DROP TABLE dw.dim_product;
IF OBJECT_ID('dw.dim_category', 'U') IS NOT NULL DROP TABLE dw.dim_category;
IF OBJECT_ID('dw.dim_region', 'U') IS NOT NULL DROP TABLE dw.dim_region;
IF OBJECT_ID('dw.dim_market_context', 'U') IS NOT NULL DROP TABLE dw.dim_market_context;
GO

CREATE TABLE dw.dim_date (
    Date_Key            INT         NOT NULL PRIMARY KEY, -- YYYYMMDD
    Full_Date           DATE        NOT NULL UNIQUE,
    [Year]              SMALLINT    NOT NULL,
    [Quarter]           TINYINT     NOT NULL,
    Year_Quarter        CHAR(6)     NOT NULL,
    Month_Number        TINYINT     NOT NULL,
    Month_Name          VARCHAR(15) NOT NULL,
    Month_Short         CHAR(3)     NOT NULL,
    Year_Month          CHAR(7)     NOT NULL,
    Day_of_Month        TINYINT     NOT NULL,
    Day_of_Week_Num     TINYINT     NOT NULL,
    Day_Name            VARCHAR(15) NOT NULL,
    Is_Weekend          BIT         NOT NULL,
    Is_Complete_Month   BIT         NOT NULL -- 0 for partial 2024-01-01
);
GO

CREATE TABLE dw.dim_store (
    Store_Key           INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Store_ID            VARCHAR(10)       NOT NULL UNIQUE,
    Store_Name          VARCHAR(30)       NOT NULL
);
GO

CREATE TABLE dw.dim_product (
    Product_Key         INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Product_ID          VARCHAR(10)       NOT NULL UNIQUE,
    Product_Label       VARCHAR(30)       NOT NULL
);
GO

CREATE TABLE dw.dim_category (
    Category_Key        INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Category_Name       VARCHAR(50)       NOT NULL UNIQUE
);
GO

CREATE TABLE dw.dim_region (
    Region_Key          INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Region_Name         VARCHAR(20)       NOT NULL UNIQUE
);
GO

CREATE TABLE dw.dim_market_context (
    Context_Key         INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Weather_Condition   VARCHAR(20)       NOT NULL,
    Seasonality         VARCHAR(20)       NOT NULL,
    Holiday_Promotion   BIT               NOT NULL,
    Promo_Label         VARCHAR(20)       NOT NULL,
    CONSTRAINT UQ_Market_Context UNIQUE (Weather_Condition, Seasonality, Holiday_Promotion)
);
GO

/* ---------------------------------------------------------------------------
   3. Fact Table (Grain: 1 row per Date x Store x Product = 73,100 rows)
--------------------------------------------------------------------------- */
CREATE TABLE dw.fact_daily_inventory_sales (
    Inventory_Fact_Key      BIGINT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    Date_Key                INT             NOT NULL,
    Store_Key               INT             NOT NULL,
    Product_Key             INT             NOT NULL,
    Category_Key            INT             NOT NULL,
    Region_Key              INT             NOT NULL,
    Context_Key             INT             NOT NULL,

    -- Base Operational Measures (raw Demand_Forecast preserved verbatim)
    Inventory_Level             INT             NOT NULL CHECK (Inventory_Level >= 0),
    Units_Sold                  INT             NOT NULL CHECK (Units_Sold >= 0),
    Units_Ordered               INT             NOT NULL CHECK (Units_Ordered >= 0),
    Demand_Forecast_Raw         DECIMAL(10, 2)  NOT NULL,
    Price                       DECIMAL(10, 2)  NOT NULL CHECK (Price > 0),
    Discount_Pct                INT             NOT NULL CHECK (Discount_Pct BETWEEN 0 AND 100),
    Competitor_Pricing          DECIMAL(10, 2)  NOT NULL CHECK (Competitor_Pricing >= 0),

    -- Derived Financial, Forecast-Validity & Depletion Proxy Measures
    Net_Unit_Price              AS CAST(Price * (1.0 - Discount_Pct / 100.0) AS DECIMAL(12, 4)) PERSISTED,
    Gross_Revenue               AS CAST(Units_Sold * Price AS DECIMAL(14, 2)) PERSISTED,
    Discount_Amount             AS CAST(Units_Sold * Price * (Discount_Pct / 100.0) AS DECIMAL(14, 2)) PERSISTED,
    Net_Revenue                 AS CAST(Units_Sold * Price AS DECIMAL(14, 2)) - CAST(Units_Sold * Price * (Discount_Pct / 100.0) AS DECIMAL(14, 2)) PERSISTED,
    Forecast_Error              AS CAST(Demand_Forecast_Raw - Units_Sold AS DECIMAL(10, 2)) PERSISTED,
    Abs_Forecast_Error          AS CAST(ABS(Demand_Forecast_Raw - Units_Sold) AS DECIMAL(10, 2)) PERSISTED,
    Ending_Inventory_Est        AS (Inventory_Level - Units_Sold) PERSISTED,
    Is_Inventory_Depletion_Day  AS CAST(CASE WHEN Units_Sold = Inventory_Level THEN 1 ELSE 0 END AS BIT) PERSISTED,
    Is_Negative_Forecast        AS CAST(CASE WHEN Demand_Forecast_Raw < 0 THEN 1 ELSE 0 END AS BIT) PERSISTED,
    Is_Zero_Forecast            AS CAST(CASE WHEN Demand_Forecast_Raw = 0 THEN 1 ELSE 0 END AS BIT) PERSISTED,
    Is_Valid_Forecast           AS CAST(CASE WHEN Demand_Forecast_Raw > 0 THEN 1 ELSE 0 END AS BIT) PERSISTED,

    CONSTRAINT UQ_Fact_Grain UNIQUE (Date_Key, Store_Key, Product_Key),
    CONSTRAINT CK_Sales_LE_Inventory CHECK (Units_Sold <= Inventory_Level),
    CONSTRAINT FK_Fact_Date     FOREIGN KEY (Date_Key)     REFERENCES dw.dim_date (Date_Key),
    CONSTRAINT FK_Fact_Store    FOREIGN KEY (Store_Key)    REFERENCES dw.dim_store (Store_Key),
    CONSTRAINT FK_Fact_Product  FOREIGN KEY (Product_Key)  REFERENCES dw.dim_product (Product_Key),
    CONSTRAINT FK_Fact_Category FOREIGN KEY (Category_Key) REFERENCES dw.dim_category (Category_Key),
    CONSTRAINT FK_Fact_Region   FOREIGN KEY (Region_Key)   REFERENCES dw.dim_region (Region_Key),
    CONSTRAINT FK_Fact_Context  FOREIGN KEY (Context_Key)  REFERENCES dw.dim_market_context (Context_Key)
);
GO

CREATE NONCLUSTERED INDEX IX_Fact_Store_Product ON dw.fact_daily_inventory_sales (Store_Key, Product_Key)
    INCLUDE (Inventory_Level, Units_Sold, Net_Revenue, Demand_Forecast_Raw);
GO

CREATE NONCLUSTERED INDEX IX_Fact_Category_Date ON dw.fact_daily_inventory_sales (Category_Key, Date_Key)
    INCLUDE (Units_Sold, Net_Revenue, Discount_Amount, Inventory_Level);
GO
