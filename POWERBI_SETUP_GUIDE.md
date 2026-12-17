# RetailLedger — Power BI Setup & Visual Audit Guide

## 1. Project Format & Architecture

The report is built in **Power BI Project (PBIP)** format using the enhanced **PBIR** report definition (`powerbi/RetailLedger.pbip`):

- `powerbi/RetailLedger.pbip` — PBIP entry point
- `powerbi/RetailLedger.SemanticModel/model.bim` — 7-table star schema (`dim_date`, `dim_store`, `dim_product`, `dim_category`, `dim_region`, `dim_market_context`, `fact_daily_inventory_sales`) + `_Measures` (**32 DAX measures**)
- `powerbi/RetailLedger.Report/definition/` — 4 interactive report pages and visual definitions
- `powerbi/RetailLedger.Report/StaticResources/RegisteredResources/RetailLedgerTheme.json` — Custom corporate theme

## 2. Opening & Refreshing Locally

1. Ensure the processed star-schema CSVs exist under `data/processed/` (run `python -m src.data_prep` if needed).
2. Double-click `powerbi/RetailLedger.pbip` to open in **Power BI Desktop**.
3. Click **Refresh** on the Home ribbon to reload `data/processed/*.csv` from disk.
4. Keep the repository folder name `RetailLodger` unchanged so Power Query `File.Contents` paths remain valid.

## 3. Report Pages

1. **Executive Overview** (`ReportSectionExec`): Net Revenue, Gross Revenue, Discount Leakage ($), Total Units Sold, Sell-Through Rate, 24-month Net vs Gross Revenue trend (`Is_Complete_Month = 1`), Store & Category revenue rankings, and Daily-Normalized Unit Velocity.
2. **Inventory & Replenishment** (`ReportSectionInv`): Avg Opening Inventory, Avg Units Ordered, Depletion Days (Proxy), Understocked Days, Overstocked % (Valid FC), Stock Health distribution (`Invalid/Zero Forecast` isolated), Replenishment Disconnect, Category depletion/understocked comparison, and Store × Product risk detail.
3. **Pricing & Products** (`ReportSectionPricing`): Discount Leakage ($ & %), Weighted Avg Net Price, Avg List Price, Discount Tier volume vs net revenue erosion, SKU portfolio ranking, and Competitor Price Position × Promo summary.
4. **Forecast Audit & Context** (`ReportSectionForecast`): Forecast MAE, Mean Bias, Over-Forecasted Share %, Negative Forecast Rows, Total Records Audited, Forecast Direction distribution, Category MAE & Bias, Season × Weather sales comparison, and Store × Category error audit.

## 4. Exported PDF & Visual Inspection Status

- **Exported PDF:** [reports/screenshots/all_four_pages.pdf](reports/screenshots/all_four_pages.pdf) (`4` pages, exported from Power BI Desktop on `2026-12-17`).
- **Rendered Page Screenshots:**
  - [page01_executive_overview.png](reports/screenshots/page01_executive_overview.png)
  - [page02_inventory_replenishment.png](reports/screenshots/page02_inventory_replenishment.png)
  - [page03_pricing_products.png](reports/screenshots/page03_pricing_products.png)
  - [page04_forecast_audit_context.png](reports/screenshots/page04_forecast_audit_context.png)
- **Visual Inspection Findings (Actual PDF Review):**
  - All 4 pages render populated visuals, slicers, and measures with **0 blank visuals**.
  - **Page 1:** `Discount Leakage ($)` (`$55.26M`), `Total Units Sold` (`9.98M`), and `Sell-Through Rate` (`49.72%`) display cleanly; `Net Revenue` (`$494.97...`) and `Gross Revenue` (`$550.2...`) truncate the trailing characters because Power BI's default card callout font overflows the `238×90` card width. Cards display `$M` Auto units (`2` decimals), while full-cent precision (`$550,228,884.91` / `$55,257,528.65` / `$494,971,356.26`) is verified in Python, SQLite, and SQL Server.
  - **Page 2:** All 5 KPI cards (`274.5`, `110.0`, `369`, `2,351`, `47.45%`) render cleanly; `Record Volume by Stock Health` truncates long Y-axis labels (`Overstocked (>2x F...`, `Inventory Depletion...`), and the `Store × Product Replenishment Risk Detail` table scrolls horizontally (`Understocked Days` and `Estimated Shortage Units` clipped).
  - **Page 3:** All 4 KPI cards (`$55.26M`, `10.04%`, `$49.62`, `$55.14`) and all 3 charts render cleanly; the `Competitor Price Position & Promo Summary` table scrolls horizontally (`Avg Net Revenue per Record` and `Net Revenue` clipped).
  - **Page 4:** All 5 KPI cards (`8.34`, `+5.03`, `66.7%`, `673`, `73,100`) and all 4 visuals render cleanly with no truncation.
- **Note for Next Polish Pass (Optional):** Reducing card callout font size to `28pt` on Page 1 (`Net Revenue`, `Gross Revenue`) and widening table/axis margins on Pages 2–3 in Power BI Desktop before re-exporting will eliminate the remaining label clipping.
