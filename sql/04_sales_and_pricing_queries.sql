/*
===============================================================================
RetailLedger - Sales, Revenue, Pricing & Margin Leakage Queries
File: sql/04_sales_and_pricing_queries.sql
Target Engine: Microsoft SQL Server 2019 / 2022 (T-SQL)
===============================================================================
*/

USE RetailLedgerDB;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- 1. Store-Level Commercial Performance & Ranking
WITH StoreMetrics AS (
    SELECT
        s.Store_ID,
        COUNT(*) AS Active_SKU_Days,
        SUM(CAST(f.Units_Sold AS BIGINT)) AS Total_Units_Sold,
        SUM(f.Gross_Revenue) AS Gross_Revenue,
        SUM(f.Discount_Amount) AS Discount_Leakage,
        SUM(f.Net_Revenue) AS Net_Revenue,
        AVG(CAST(f.Inventory_Level AS DECIMAL(10, 2))) AS Avg_Inventory,
        SUM(CAST(f.Is_Inventory_Depletion_Day AS INT)) AS Inventory_Depletion_Days
    FROM dw.fact_daily_inventory_sales f
    INNER JOIN dw.dim_store s ON f.Store_Key = s.Store_Key
    GROUP BY s.Store_ID
)
SELECT
    DENSE_RANK() OVER (ORDER BY Net_Revenue DESC) AS Revenue_Rank,
    Store_ID,
    Total_Units_Sold,
    Gross_Revenue,
    Discount_Leakage,
    Net_Revenue,
    CAST(Net_Revenue * 100.0 / SUM(Net_Revenue) OVER () AS DECIMAL(5, 2)) AS Net_Revenue_Share_Pct,
    Avg_Inventory,
    Inventory_Depletion_Days
FROM StoreMetrics
ORDER BY Revenue_Rank;
GO

-- 2. Month-over-Month Revenue & Daily Velocity Trend (Complete Months Only)
WITH Monthly AS (
    SELECT
        Year_Month,
        Days_In_Month,
        Total_Units_Sold,
        Daily_Avg_Units_Sold,
        Net_Revenue,
        Daily_Avg_Net_Revenue
    FROM dw.vw_monthly_performance
)
SELECT
    Year_Month,
    Days_In_Month,
    Total_Units_Sold,
    Daily_Avg_Units_Sold,
    Net_Revenue,
    Daily_Avg_Net_Revenue,
    LAG(Daily_Avg_Net_Revenue) OVER (ORDER BY Year_Month) AS Prev_Month_Daily_Rev,
    CAST(
        (Daily_Avg_Net_Revenue - LAG(Daily_Avg_Net_Revenue) OVER (ORDER BY Year_Month)) * 100.0
        / NULLIF(LAG(Daily_Avg_Net_Revenue) OVER (ORDER BY Year_Month), 0)
        AS DECIMAL(6, 2)
    ) AS MoM_Daily_Rev_Growth_Pct
FROM Monthly
ORDER BY Year_Month;
GO

-- 3. Product ABC Revenue Classification (Pareto Analysis)
WITH ProductRev AS (
    SELECT
        p.Product_ID,
        SUM(CAST(f.Units_Sold AS BIGINT)) AS Total_Units_Sold,
        SUM(f.Net_Revenue) AS Net_Revenue,
        CAST(SUM(f.Units_Sold) * 100.0 / NULLIF(SUM(f.Inventory_Level), 0) AS DECIMAL(5, 2)) AS Sell_Through_Pct
    FROM dw.fact_daily_inventory_sales f
    INNER JOIN dw.dim_product p ON f.Product_Key = p.Product_Key
    GROUP BY p.Product_ID
),
Pareto AS (
    SELECT
        Product_ID,
        Total_Units_Sold,
        Net_Revenue,
        Sell_Through_Pct,
        CAST(Net_Revenue * 100.0 / SUM(Net_Revenue) OVER () AS DECIMAL(6, 2)) AS Rev_Share_Pct,
        CAST(
            SUM(Net_Revenue) OVER (ORDER BY Net_Revenue DESC ROWS UNBOUNDED PRECEDING) * 100.0
            / SUM(Net_Revenue) OVER ()
            AS DECIMAL(6, 2)
        ) AS Cum_Rev_Share_Pct
    FROM ProductRev
)
SELECT
    Product_ID,
    Total_Units_Sold,
    Net_Revenue,
    Sell_Through_Pct,
    Rev_Share_Pct,
    Cum_Rev_Share_Pct,
    CASE
        WHEN Cum_Rev_Share_Pct <= 80.00 THEN 'A'
        WHEN Cum_Rev_Share_Pct <= 95.00 THEN 'B'
        ELSE 'C'
    END AS ABC_Tier
FROM Pareto
ORDER BY Net_Revenue DESC;
GO

-- 4. Discount Margin Leakage vs Volume Lift Audit
SELECT
    Discount_Pct,
    Transaction_Rows,
    Avg_Units_Sold,
    Avg_Gross_Revenue,
    Avg_Net_Revenue,
    Total_Net_Revenue,
    Total_Discount_Cost,
    CAST(Avg_Net_Revenue - FIRST_VALUE(Avg_Net_Revenue) OVER (ORDER BY Discount_Pct) AS DECIMAL(10, 2)) AS Rev_Impact_vs_No_Discount
FROM dw.vw_discount_margin_audit
ORDER BY Discount_Pct;
GO

-- 5. Competitor Price Positioning & Promotion Effectiveness
SELECT
    CASE
        WHEN f.Price < f.Competitor_Pricing THEN 'Undercutting Competitor'
        WHEN f.Price > f.Competitor_Pricing THEN 'Premium vs Competitor'
        ELSE 'At Parity'
    END AS Price_Position,
    dm.Promo_Label,
    COUNT(*) AS Records,
    AVG(CAST(f.Units_Sold AS DECIMAL(10, 2))) AS Avg_Units_Sold,
    AVG(f.Net_Revenue) AS Avg_Net_Revenue,
    SUM(f.Net_Revenue) AS Total_Net_Revenue
FROM dw.fact_daily_inventory_sales f
INNER JOIN dw.dim_market_context dm ON f.Context_Key = dm.Context_Key
GROUP BY
    CASE
        WHEN f.Price < f.Competitor_Pricing THEN 'Undercutting Competitor'
        WHEN f.Price > f.Competitor_Pricing THEN 'Premium vs Competitor'
        ELSE 'At Parity'
    END,
    dm.Promo_Label
ORDER BY Total_Net_Revenue DESC;
GO
