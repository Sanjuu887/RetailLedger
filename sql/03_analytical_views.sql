/*
===============================================================================
RetailLedger - Reusable Analytical Views
File: sql/03_analytical_views.sql
Target Engine: Microsoft SQL Server 2019 / 2022 (T-SQL)
===============================================================================
*/

USE RetailLedgerDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER VIEW dw.vw_executive_kpi_summary AS
SELECT
    COUNT(*)                                                AS Total_Records,
    COUNT(DISTINCT Date_Key)                                AS Active_Days,
    SUM(CAST(Units_Sold AS BIGINT))                         AS Total_Units_Sold,
    SUM(CAST(Units_Ordered AS BIGINT))                      AS Total_Units_Ordered,
    SUM(CAST(Inventory_Level AS BIGINT))                    AS Total_Inventory_Units,
    AVG(CAST(Inventory_Level AS DECIMAL(10, 2)))            AS Avg_Inventory_Level,
    SUM(Gross_Revenue)                                      AS Total_Gross_Revenue,
    SUM(Discount_Amount)                                    AS Total_Discount_Leakage,
    SUM(Net_Revenue)                                        AS Total_Net_Revenue,
    CAST(SUM(Discount_Amount) * 100.0 / NULLIF(SUM(Gross_Revenue), 0) AS DECIMAL(5, 2)) AS Discount_Leakage_Pct,
    CAST(SUM(Net_Revenue) / NULLIF(SUM(Units_Sold), 0) AS DECIMAL(10, 2))                AS Weighted_Avg_Net_Price,
    CAST(SUM(Units_Sold) * 100.0 / NULLIF(SUM(Inventory_Level), 0) AS DECIMAL(5, 2))     AS Overall_Sell_Through_Pct,
    SUM(CAST(Is_Inventory_Depletion_Day AS INT))            AS Inventory_Depletion_Days,
    SUM(CAST(Is_Negative_Forecast AS INT))                  AS Negative_Forecast_Rows,
    SUM(CAST(Is_Zero_Forecast AS INT))                      AS Zero_Forecast_Rows,
    SUM(CAST(Is_Valid_Forecast AS INT))                     AS Valid_Forecast_Rows,
    CAST(AVG(Abs_Forecast_Error) AS DECIMAL(10, 3))         AS Forecast_MAE,
    CAST(AVG(Forecast_Error) AS DECIMAL(10, 3))             AS Forecast_Mean_Bias
FROM dw.fact_daily_inventory_sales;
GO

CREATE OR ALTER VIEW dw.vw_monthly_performance AS
SELECT
    d.[Year],
    d.Month_Number,
    d.Year_Month,
    COUNT(DISTINCT d.Full_Date)                              AS Days_In_Month,
    SUM(CAST(f.Units_Sold AS BIGINT))                        AS Total_Units_Sold,
    CAST(SUM(f.Units_Sold) * 1.0 / COUNT(DISTINCT d.Full_Date) AS DECIMAL(10, 2)) AS Daily_Avg_Units_Sold,
    SUM(f.Gross_Revenue)                                     AS Gross_Revenue,
    SUM(f.Discount_Amount)                                   AS Discount_Leakage,
    SUM(f.Net_Revenue)                                       AS Net_Revenue,
    CAST(SUM(f.Net_Revenue) / COUNT(DISTINCT d.Full_Date) AS DECIMAL(14, 2)) AS Daily_Avg_Net_Revenue,
    AVG(CAST(f.Inventory_Level AS DECIMAL(10, 2)))           AS Avg_Inventory_Level,
    SUM(CAST(f.Is_Inventory_Depletion_Day AS INT))           AS Inventory_Depletion_Days
FROM dw.fact_daily_inventory_sales f
INNER JOIN dw.dim_date d ON f.Date_Key = d.Date_Key
WHERE d.Is_Complete_Month = 1
GROUP BY d.[Year], d.Month_Number, d.Year_Month;
GO

CREATE OR ALTER VIEW dw.vw_inventory_replenishment_alerts AS
SELECT
    d.Full_Date,
    s.Store_ID,
    p.Product_ID,
    c.Category_Name,
    r.Region_Name,
    f.Inventory_Level,
    f.Units_Sold,
    f.Units_Ordered,
    f.Demand_Forecast_Raw,
    f.Is_Valid_Forecast,
    CASE
        WHEN f.Is_Inventory_Depletion_Day = 1 THEN 'Inventory Depletion (100% Sold)'
        WHEN f.Is_Valid_Forecast = 0          THEN 'Invalid/Zero Forecast'
        WHEN f.Inventory_Level < f.Demand_Forecast_Raw THEN 'Understocked (< Forecast)'
        WHEN f.Inventory_Level > 2.0 * f.Demand_Forecast_Raw THEN 'Overstocked (>2x Forecast)'
        ELSE 'Balanced'
    END AS Stock_Health_Status,
    CASE
        WHEN f.Is_Valid_Forecast = 1 AND f.Demand_Forecast_Raw > f.Inventory_Level
        THEN f.Demand_Forecast_Raw - f.Inventory_Level
        ELSE 0.00
    END AS Shortage_Units,
    CASE
        WHEN f.Is_Valid_Forecast = 1 AND f.Inventory_Level > f.Demand_Forecast_Raw
        THEN f.Inventory_Level - f.Demand_Forecast_Raw
        ELSE 0.00
    END AS Excess_Units
FROM dw.fact_daily_inventory_sales f
INNER JOIN dw.dim_date d     ON f.Date_Key = d.Date_Key
INNER JOIN dw.dim_store s    ON f.Store_Key = s.Store_Key
INNER JOIN dw.dim_product p  ON f.Product_Key = p.Product_Key
INNER JOIN dw.dim_category c ON f.Category_Key = c.Category_Key
INNER JOIN dw.dim_region r   ON f.Region_Key = r.Region_Key;
GO

CREATE OR ALTER VIEW dw.vw_discount_margin_audit AS
SELECT
    f.Discount_Pct,
    COUNT(*)                                                AS Transaction_Rows,
    AVG(CAST(f.Units_Sold AS DECIMAL(10, 2)))               AS Avg_Units_Sold,
    AVG(f.Gross_Revenue)                                    AS Avg_Gross_Revenue,
    AVG(f.Net_Revenue)                                      AS Avg_Net_Revenue,
    SUM(f.Net_Revenue)                                      AS Total_Net_Revenue,
    SUM(f.Discount_Amount)                                  AS Total_Discount_Cost
FROM dw.fact_daily_inventory_sales f
GROUP BY f.Discount_Pct;
GO
