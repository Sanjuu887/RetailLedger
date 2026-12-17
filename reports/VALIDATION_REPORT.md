# RetailLedger — Deep Technical Audit & Validation Report

This report records verified outcomes across Python, statistical testing, forecasting evaluation, Microsoft SQL Server 2022 T-SQL execution, Power BI PBIP static validation, and repository hygiene.

---

## 1. Verification Status Summary

| Component | Verification Scope | Status | Evidence & Audit Notes |
| :--- | :--- | :--- | :--- |
| **Python Data Pipeline (`src/data_prep.py`)** | Schema, `73,100` rows, exact base-10 `ROUND_HALF_UP` financials, invalid/zero forecast isolation, depletion proxy, star-schema CSV export | **COMPLETED AND VERIFIED** | Exit code 0; 7 CSVs exported (`dim_date`: 731, `dim_store`: 5, `dim_product`: 20, `dim_category`: 5, `dim_region`: 4, `dim_market_context`: 32, `fact_daily_inventory_sales`: 73,100). |
| **Statistical & Forecasting Audit (`src/analytics.py`)** | Executive KPIs, Levene + Kruskal-Wallis, 100-pair FE cluster-robust OLS, within-cell paired test, symmetric 2×2 ML holdout | **COMPLETED AND VERIFIED** | Exit code 0; `reports/analytics_summary.json` regenerated with exact SQL-aligned financials (`$550,228,884.91` gross, `$55,257,528.65` discount, `$494,971,356.26` net). |
| **Diagnostic Figures (`src/charts.py`)** | 5 multi-panel high-resolution PNG figures in `reports/figures/` | **COMPLETED AND VERIFIED** | All 5 PNGs regenerated (`fig01`–`fig05`). |
| **Automated Test Suite (`tests/test_pipeline.py`)** | 7 test suites: raw DQ, FK integrity, inventory edge cases, SQLite parity, base-10 financial precision & T-SQL parity, stock-health boundaries, PBIP static integrity | **COMPLETED AND VERIFIED** | `ALL_RETAILLEDGER_TESTS_PASSED` (exit code 0). |
| **Jupyter Notebooks (`notebooks/*.ipynb`)** | Full non-interactive execution via `jupyter nbconvert --execute` | **COMPLETED AND VERIFIED** | `01_data_audit_and_eda.ipynb` and `02_inventory_demand_and_pricing_deep_dive.ipynb` executed cleanly after financial reconciliation with persisted outputs. |
| **Microsoft SQL Server 2022 (`sql/*.sql`, `retailledger-sql`)** | Container (`16.0.4335.5`), `RetailLedgerDB`, `/tmp/retail_store_inventory.csv`, live execution log (`reports/sql_execution_log.txt`) & Python parity | **PARTIALLY COMPLETED** *(Live log verified & reconciled; fresh post-closure `sqlcmd` query requires private SA auth)* | `retailledger-sql` is running with `RetailLedgerDB` and staged CSV verified; `reports/sql_execution_log.txt` records all 6 scripts (`73,100` rows, `0` FK orphans, `0` grain duplicates, exact `$0.00` parity with updated Python). Fresh non-interactive `sqlcmd` query was not executed without private SA credentials. |
| **Power BI PBIP Model & PBIR Report (`powerbi/`)** | Static JSON parsing, 7 data tables + `_Measures`, 6 core relationships, `32` DAX measures, 4 PBIR pages, `0` broken column/measure refs | **COMPLETED AND VERIFIED** | Static schema & PBIR reference validation passed in `tests/test_pipeline.py` after Power BI Desktop PBIR migration. |
| **Power BI PDF Export & Visual Inspection (`reports/screenshots/`)** | `all_four_pages.pdf` (4 pages) + `page01`–`page04` PNGs visually inspected | **PARTIALLY COMPLETED** *(Exported & inspected; minor label/table clipping observed)* | All 4 pages render populated visuals (`0` blank visuals). **Visual findings:** Page 1 cards truncate `$494.97...` / `$550.2...` (while `$55.26M`, `9.98M`, `49.72%` fit cleanly) and use `$M` Auto units rather than full cents; Page 2 bar Y-axis labels & Page 2–3 tables have minor clipping/scrollbars; Page 4 renders with zero clipping. |

---

## 2. Resolution of the $16.17 Financial Precision Discrepancy

- **Root Cause Verified:** Prior to reconciliation, Python (`src/data_prep.py`) computed `Discount_Amount = (Units_Sold * Price * (Discount_Pct / 100.0)).round(2)` using **IEEE-754 float64** arithmetic and **round-half-to-even** (`$55,257,512.48` discount / `$494,971,372.43` net), whereas SQL Server (`sql/01_schema_ddl.sql`) computed `CAST(Units_Sold * Price * (Discount_Pct / 100.0) AS DECIMAL(14, 2))` using **exact base-10 arithmetic with round-half-away-from-zero** (`$55,257,528.65` discount / `$494,971,356.26` net), producing an exact `$16.17` aggregate difference.
- **Adopted Precision Strategy:** Both Python (`decimal.Decimal` with `ROUND_HALF_UP` in `src/data_prep.py`) and T-SQL (`DECIMAL(14, 2)`) now apply **exact base-10 commercial rounding per transaction row**, preserving exact row-level ledger accounting (`Gross_Revenue - Discount_Amount = Net_Revenue` across all `73,100` rows) and **`$0.00` discrepancy** across Python, SQL Server, SQLite, and Power BI.
- **Reference Comparison:** Unrounded 4-decimal aggregation sums to `$55,257,509.96` discount and `$494,971,374.95` net (`$18.69` / `0.0000038%` row-rounding variance).

---

## 3. Core Analytical Corrections Preserved

1. **Invalid/Zero Forecast Isolation (`673` negative, `0` zero):** Excluded from forecast-ratio stock health & excess/shortage sums; `Overstocked (>2x Forecast)` = `34,366` (`47.01%` of all `73,100` / `47.45%` of `72,427` valid forecasts), and `Excess_Units` = `9,600,925.64`.
2. **Forecast Metric Reconciliation:** Full-dataset (`n = 73,100`) raw `Demand_Forecast` metrics are `MAE = 8.338, RMSE = 10.015, Bias = +5.030`; the `9,200`-row Oct–Dec 2023 chronological holdout yields `MAE = 8.383, RMSE = 10.053, Bias = +5.002`.
3. **Stockout Terminology:** Relabeled `Units_Sold == Inventory_Level` (`369` days) as **Inventory Depletion Days (Potential Stockout Proxy)** because no unmet-demand or lost-sales column exists in the source data.
4. **Statistical Methodology:** Exact within-`(Store_ID × Product_ID)` pair fixed-effects OLS (100 clusters, `p >= 0.489` on `Units_Sold`; `-$392.97` to `-$1,484.22`, `p < 0.0001` on `Net_Revenue`) and Levene-validated Kruskal-Wallis (`W = 0.3350, p = 0.8545`; `H = 1.6936, p = 0.7919`). No causal claims are made from synthetic observational data.
