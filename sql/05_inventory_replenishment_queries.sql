/*
===============================================================================
RetailLedger - Inventory Health, Stockout & Replenishment Calibration Queries
File: sql/05_inventory_replenishment_queries.sql
Target Engine: Microsoft SQL Server 2019 / 2022 (T-SQL)
===============================================================================
*/

USE RetailLedgerDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1. Stock Health Status Summary (Both All-Record & Valid-Forecast Denominators)
SELECT
    Stock_Health_Status,
    COUNT(*) AS Record_Count,
    CAST(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER () AS DECIMAL(5, 2)) AS Share_Pct_All_Records,
    CAST(
        CASE
            WHEN Stock_Health_Status = 'Invalid/Zero Forecast' THEN NULL
            ELSE COUNT(*) * 100.0 / SUM(SUM(CASE WHEN Is_Valid_Forecast = 1 THEN 1 ELSE 0 END)) OVER ()
        END
        AS DECIMAL(5, 2)
    ) AS Share_Pct_Valid_Forecast_Only,
    SUM(CAST(Inventory_Level AS BIGINT)) AS Total_Inventory_Held,
    SUM(Shortage_Units) AS Total_Estimated_Shortage_Units,
    SUM(Excess_Units) AS Total_Excess_Above_1x_Valid_Forecast,
    SUM(CASE
            WHEN Stock_Health_Status = 'Overstocked (>2x Forecast)'
            THEN Inventory_Level - (2.0 * Demand_Forecast_Raw)
            ELSE 0.00
        END) AS Excess_Above_2x_Threshold
FROM dw.vw_inventory_replenishment_alerts
GROUP BY Stock_Health_Status
ORDER BY Record_Count DESC;
GO

-- 2. Category-Level Inventory Turnover, Sell-Through & Potential Stockout / Shortage Exposure
SELECT
    c.Category_Name,
    COUNT(*) AS SKU_Store_Days,
    AVG(CAST(f.Inventory_Level AS DECIMAL(10, 2))) AS Avg_Inventory,
    SUM(CAST(f.Units_Sold AS BIGINT)) AS Total_Units_Sold,
    SUM(CAST(f.Inventory_Level AS BIGINT)) AS Total_Inventory_Sum,
    CAST(SUM(f.Units_Sold) * 1.0 / NULLIF(SUM(f.Inventory_Level), 0) AS DECIMAL(6, 4)) AS Inventory_Turnover_Ratio,
    SUM(CAST(f.Is_Inventory_Depletion_Day AS INT)) AS Inventory_Depletion_Days,
    SUM(CASE WHEN f.Is_Inventory_Depletion_Day = 0 AND f.Is_Valid_Forecast = 1 AND f.Inventory_Level < f.Demand_Forecast_Raw THEN 1 ELSE 0 END) AS Understocked_Only_Days,
    SUM(CASE WHEN f.Is_Valid_Forecast = 1 AND f.Inventory_Level < f.Demand_Forecast_Raw THEN 1 ELSE 0 END) AS Shortage_Exposed_Days
FROM dw.fact_daily_inventory_sales f
INNER JOIN dw.dim_category c ON f.Category_Key = c.Category_Key
GROUP BY c.Category_Name
ORDER BY Inventory_Turnover_Ratio DESC;
GO

-- 3. Store x Product Replenishment Risk Matrix (Top 20 Highest Depletion & Shortage Pairs)
WITH PairRisk AS (
    SELECT
        s.Store_ID,
        p.Product_ID,
        COUNT(*) AS Observed_Days,
        AVG(CAST(f.Inventory_Level AS DECIMAL(10, 2))) AS Avg_Inventory,
        AVG(CAST(f.Units_Sold AS DECIMAL(10, 2))) AS Avg_Daily_Sales,
        AVG(CAST(f.Units_Ordered AS DECIMAL(10, 2))) AS Avg_Units_Ordered,
        SUM(CAST(f.Is_Inventory_Depletion_Day AS INT)) AS Inventory_Depletion_Days,
        SUM(CASE WHEN f.Is_Inventory_Depletion_Day = 0 AND f.Is_Valid_Forecast = 1 AND f.Inventory_Level < f.Demand_Forecast_Raw THEN 1 ELSE 0 END) AS Understocked_Only_Days,
        SUM(CASE WHEN f.Is_Valid_Forecast = 1 AND f.Demand_Forecast_Raw > f.Inventory_Level
                 THEN f.Demand_Forecast_Raw - f.Inventory_Level ELSE 0 END) AS Estimated_Shortage_Units
    FROM dw.fact_daily_inventory_sales f
    INNER JOIN dw.dim_store s   ON f.Store_Key = s.Store_Key
    INNER JOIN dw.dim_product p ON f.Product_Key = p.Product_Key
    GROUP BY s.Store_ID, p.Product_ID
)
SELECT TOP 20
    DENSE_RANK() OVER (ORDER BY Inventory_Depletion_Days DESC, Estimated_Shortage_Units DESC) AS Risk_Rank,
    Store_ID,
    Product_ID,
    Observed_Days,
    Avg_Inventory,
    Avg_Daily_Sales,
    Avg_Units_Ordered,
    Inventory_Depletion_Days,
    Understocked_Only_Days,
    Estimated_Shortage_Units
FROM PairRisk
ORDER BY Risk_Rank;
GO

-- 4. Replenishment Ordering Calibration Audit: Do Units_Ordered Respond to Stock Status?
SELECT
    Stock_Health_Status,
    COUNT(*) AS Records,
    AVG(CAST(Inventory_Level AS DECIMAL(10, 2))) AS Avg_Opening_Inventory,
    AVG(CAST(Units_Sold AS DECIMAL(10, 2)))      AS Avg_Units_Sold,
    AVG(CAST(Units_Ordered AS DECIMAL(10, 2)))   AS Avg_Units_Ordered,
    MIN(Units_Ordered) AS Min_Ordered,
    MAX(Units_Ordered) AS Max_Ordered
FROM dw.vw_inventory_replenishment_alerts
GROUP BY Stock_Health_Status
ORDER BY Avg_Opening_Inventory ASC;
GO
