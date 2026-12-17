/*
===============================================================================
RetailLedger - Demand Forecast Audit & Bias Calibration Queries
File: sql/06_demand_forecast_audit_queries.sql
Target Engine: Microsoft SQL Server 2019 / 2022 (T-SQL)
===============================================================================
*/

USE RetailLedgerDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1. Overall Forecast Error, Bias & Negative Forecast Anomaly Summary
SELECT
    COUNT(*) AS Total_Records,
    CAST(AVG(Forecast_Error) AS DECIMAL(10, 3))                                   AS Mean_Bias,
    CAST(AVG(Abs_Forecast_Error) AS DECIMAL(10, 3))                               AS MAE,
    CAST(SQRT(AVG(POWER(CAST(Forecast_Error AS FLOAT), 2))) AS DECIMAL(10, 3))    AS RMSE,
    MIN(Forecast_Error)                                                           AS Min_Error,
    MAX(Forecast_Error)                                                           AS Max_Error,
    SUM(CAST(Is_Negative_Forecast AS INT))                                        AS Negative_Forecast_Records,
    SUM(CAST(Is_Zero_Forecast AS INT))                                            AS Zero_Forecast_Records,
    SUM(CAST(Is_Valid_Forecast AS INT))                                           AS Valid_Forecast_Records
FROM dw.fact_daily_inventory_sales;
GO

-- 2. Forecast Direction Breakdown (Over vs Under vs Exact)
SELECT
    CASE
        WHEN Forecast_Error > 0 THEN 'Over-Forecasted'
        WHEN Forecast_Error < 0 THEN 'Under-Forecasted'
        ELSE 'Exact'
    END AS Forecast_Direction,
    COUNT(*) AS Record_Count,
    CAST(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER () AS DECIMAL(5, 2)) AS Share_Pct,
    CAST(AVG(Abs_Forecast_Error) AS DECIMAL(10, 3)) AS Avg_Abs_Error
FROM dw.fact_daily_inventory_sales
GROUP BY
    CASE
        WHEN Forecast_Error > 0 THEN 'Over-Forecasted'
        WHEN Forecast_Error < 0 THEN 'Under-Forecasted'
        ELSE 'Exact'
    END
ORDER BY Record_Count DESC;
GO

-- 3. Forecast Error Comparison Across Stores and Categories
SELECT
    s.Store_ID,
    c.Category_Name,
    COUNT(*) AS Records,
    CAST(AVG(f.Forecast_Error) AS DECIMAL(10, 3)) AS Mean_Bias,
    CAST(AVG(f.Abs_Forecast_Error) AS DECIMAL(10, 3)) AS MAE
FROM dw.fact_daily_inventory_sales f
INNER JOIN dw.dim_store s    ON f.Store_Key = s.Store_Key
INNER JOIN dw.dim_category c ON f.Category_Key = c.Category_Key
GROUP BY s.Store_ID, c.Category_Name
ORDER BY MAE DESC;
GO

-- 4. Counterfactual Simulation: Debiased & Non-Negative Clamped Forecast
--    Demonstrates removing the +5.03 systematic upward bias & clamping >= 0
WITH Adjusted AS (
    SELECT
        Units_Sold,
        Demand_Forecast_Raw,
        CASE
            WHEN (Demand_Forecast_Raw - 5.03) < 0 THEN 0.00
            ELSE (Demand_Forecast_Raw - 5.03)
        END AS Debiased_Forecast
    FROM dw.fact_daily_inventory_sales
)
SELECT
    CAST(AVG(Demand_Forecast_Raw - Units_Sold) AS DECIMAL(10, 3))     AS Raw_Mean_Bias,
    CAST(AVG(ABS(Demand_Forecast_Raw - Units_Sold)) AS DECIMAL(10, 3)) AS Raw_MAE,
    CAST(AVG(Debiased_Forecast - Units_Sold) AS DECIMAL(10, 3))       AS Debiased_Mean_Bias,
    CAST(AVG(ABS(Debiased_Forecast - Units_Sold)) AS DECIMAL(10, 3))   AS Debiased_MAE
FROM Adjusted;
GO
