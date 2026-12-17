# RetailLedger — Executive Business Insights & Operational Recommendations

## 1. Executive Summary
An independent audit of **73,100 daily SKU-store observations** (`5 stores × 20 SKUs × 731 days`, Jan 1, 2022 – Jan 1, 2024) reveals **$494.97M in Net Revenue** on **$550.23M Gross Revenue** (`9,975,582` units sold) with an aggregate sell-through rate of **49.72%**.

Beneath steady top-line velocity (`~13,649` units/day across the 24 complete months of 2022–2023), three structural operational findings emerge:
1. **Unproductive Discount Leakage (`$55.26M`):** Across pooled ANOVA (`p = 0.9183`), Levene-validated Kruskal-Wallis (`H = 1.69, p = 0.7919`), exact 100-pair `(Store_ID × Product_ID)` fixed-effects OLS with cluster-robust standard errors (`all |t| <= 0.70, p >= 0.49`), and within-`(SKU-Store-Month)` paired tests (`p = 0.2108`), we fail to detect any statistically significant positive association between discount tier (`5%–20%`) and `Units_Sold`. Meanwhile, realized net revenue per record declines monotonically by **18.6%** at the `20%` discount tier (`$7,465.53` at `0%` vs `$6,074.56` at `20%`; `-$1,484.22` after full controls, `p < 0.0001`).
2. **Uncalibrated Replenishment & Forecast-Validity Isolation (`47.45%` Valid-FC Overstocked vs `369` Depletion Days):** Isolating the **673 negative forecast records** (`0` zero-forecast rows) as `Invalid/Zero Forecast` prevents falsely inflating overstock counts (`34,366` Overstocked rows = `47.01%` of all records, `47.45%` of `72,427` valid-forecast records) and removes `134,366` spurious excess units (`9,600,925.64` excess above `1x` valid forecast). Simultaneously, `369` **Inventory Depletion Days** (`Units_Sold == Inventory_Level`, a potential stockout proxy since lost sales are unrecorded) and `2,351` Understocked-only days occur alongside `Units_Ordered` (`r = 0.0011` vs `Inventory_Level`).
3. **Systematically Biased Supplied Forecast (`MAE = 8.338`, `Bias = +5.030`) & ML Feasibility:** Across all `73,100` observations, raw `Demand_Forecast` exhibits `MAE = 8.338` and `RMSE = 10.015` (`8.383` and `10.053` on the `9,200`-row Oct–Dec 2023 holdout window), matching `Units_Sold + Uniform(-10, +20)` (KS `p = 0.4578`). Symmetric chronological testing proves both `Ridge` and `HistGBR` hold `R² ≈ 0.000` without opening `Inventory_Level`.

---

## 2. Structural Data Integrity & Stockout Proxy Definitions
- **Non-Hierarchical Store/Region & Product/Category Mapping:** Every `Store_ID` appears across all 4 regions and every `Product_ID` appears across all 5 categories; RetailLedger models `dim_store`, `dim_product`, `dim_category`, and `dim_region` as independent conformed dimensions.
- **Partial Period Boundary (`2024-01-01`):** Contains only 1 day (`100` rows). Complete-month trends filter `Is_Complete_Month = 1` (`2022-01`–`2023-12`) and normalize by calendar days per month.
- **Stockout & Shortage Terminology (No Unmet-Demand Column in Dataset):**
  - *Observed Stockout / Lost Sales:* Not directly observable (`Units_Sold <= Inventory_Level` on 100% of rows; no lost-sales field exists).
  - *Inventory Depletion Days (Potential Stockout Proxy):* `Units_Sold == Inventory_Level` (`369` records = `0.50%` of all rows).
  - *Shortage-Exposed Days:* Valid-forecast (`Demand_Forecast > 0`) rows where `Inventory_Level < Demand_Forecast` (`2,585` rows = `2,351` non-depletion Understocked + `234` overlapping Inventory Depletion days).
  - *Estimated Shortage Units:* `SUM(MAX(0, Demand_Forecast - Inventory_Level))` on valid forecasts = `17,293.56` units.

---

## 3. Commercial, Pricing & Portfolio Insights
### 3.1 Discount Elasticity & Margin Audit (Association vs Causality)
| Discount Tier | Records | Mean Units Sold | Median (IQR) Units | Avg Net Revenue / Record | Pair-FE OLS Coef (Units) | Pair-FE OLS Coef (Net Rev) |
| :---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **0%** | 14,662 | 135.69 | 106.0 (153.0) | $7,465.53 | Reference | Reference |
| **5%** | 14,591 | 136.57 | 107.0 (154.0) | $7,172.55 | -0.745 (`p=0.489`) | -$392.97 (`p<0.001`) |
| **10%** | 14,508 | 136.77 | 108.0 (154.0) | $6,734.85 | +0.672 (`p=0.540`) | -$736.37 (`p<0.001`) |
| **15%** | 14,624 | 136.66 | 107.0 (156.0) | $6,411.43 | +0.006 (`p=0.996`) | -$1,115.08 (`p<0.001`) |
| **20%** | 14,715 | 136.64 | 108.0 (154.0) | $6,074.56 | -0.515 (`p=0.626`) | -$1,484.22 (`p<0.001`) |

- **Statistical Methodology Validation:** Levene's test on `Units_Sold` (`W = 0.3350, p = 0.8545`) verifies homogeneity of variance across discount tiers, supporting Kruskal-Wallis (`H = 1.6936, p = 0.7919`). Within-`(Store_ID × Product_ID)` pair fixed-effects OLS (absorbing all 100 SKU-Store FEs plus `Year_Month`, `Category`, `Region`, `Weather_Condition`, `Seasonality`, `Price`, `Competitor_Pricing`, `Holiday_Promotion`, and `Inventory_Level`, with 100-cluster SEs) confirms no significant unit-volume difference across tiers (`p >= 0.489`).
- **Accurate Interpretation:** Failing to reject the null hypothesis does not prove zero causal effect in real retail stores—especially because this dataset is observational and synthetically generated without randomized pricing trials. It does establish that within this dataset, discounts exhibit no detectable association with higher unit sales while mechanically reducing realized net revenue by **`$55,257,528.65` (`10.04%` of Gross Revenue)**.
- **Recommendation:** Pilot controlled A/B markdown tests before deploying blanket `15%–20%` discounts (`$38.89M` combined discount cost), targeting markdowns exclusively to verified overstocked slow movers.

### 3.2 Store, Category & Product Balance
- **Stores:** **S005 (`$100.50M`, 20.30%)** and **S003 (`$100.03M`, 20.21%)** lead **S002 (`$98.95M`)**, **S004 (`$98.06M`)**, and **S001 (`$97.43M`)**.
- **Categories:** **Furniture (`$100.23M`, 49.9% sell-through)** and **Groceries (`$99.95M`, 49.7%)** lead **Electronics (`$97.39M`, 49.5%)**.
- **Products:** All 20 SKUs contribute `4.87%–5.15%` (`$24.11M–$25.50M`) of net revenue.

---

## 4. Inventory Health & Replenishment Calibration
| Stock Health Classification | Records | % of All (`73,100`) | % of Valid FC (`72,427`) | Notes |
| :--- | ---: | ---: | ---: | :--- |
| **Balanced** (`FC <= Inv <= 2x FC`) | 35,341 | 48.35% | 48.80% | Non-depletion valid-forecast rows |
| **Overstocked** (`Inv > 2x FC`) | 34,366 | 47.01% | 47.45% | `7,129,570.72` excess above `1x` FC (`4,613,287.44` above `2x`) |
| **Understocked** (`Inv < FC`) | 2,351 | 3.22% | 3.25% | Non-depletion rows below valid forecast |
| **Inventory Depletion (100% Sold)** | 369 | 0.50% | 0.51% | Potential stockout proxy (`234` also `< FC`; `135` `>= FC`) |
| **Invalid/Zero Forecast** (`FC <= 0`) | 673 | 0.92% | Excluded | Preserved raw (`-9.99` to `-0.01`); excluded from ratio KPIs |

- **Replenishment Disconnect:** `Units_Ordered` (`8.04M` units) averages `~110` units across all stock health buckets (`r = 0.0011` vs `Inventory_Level`), and day-`t` `Inventory_Level` shows zero continuity from `Ending_Inventory_{t-1} + Units_Ordered_{t-1}` (`r = -0.00107`). While correlation does not prove causation, it confirms ordering rules in the source data are uncalibrated to stock depletion.
- **Recommendation:** Adopt a dynamic **Reorder Point (`ROP`) / Days-of-Cover** policy tied to valid positive forecasts and opening inventory, halting replenishment when `Inventory_Level > 2x Demand_Forecast`.

---

### 5. Demand Forecast Audit & Symmetric Model Evaluation
- **Authoritative Full-Dataset Metrics (`n = 73,100`, raw `Demand_Forecast`):** `MAE = 8.338`, `RMSE = 10.015`, `Mean Bias = +5.030` (`66.73%` Over-Forecasted, `33.23%` Under-Forecasted, `0.03%` Exact). *(On the `9,200`-row Oct–Dec 2023 chronological holdout window, raw `Demand_Forecast` yields `MAE = 8.383`, `RMSE = 10.053`, `Bias = +5.002`.)*
- **Symmetric Chronological Holdout Evaluation (`Train: 60,800 rows`, `Test: 9,200 rows`):**

| Model / Baseline | Opening Stock Used? | Holdout MAE | Holdout RMSE | Holdout R² |
| :--- | :---: | ---: | ---: | ---: |
| Historical SKU-Store Mean | No | 88.521 | 108.189 | -0.00079 |
| 7-Day Rolling Lag Mean | No | 93.482 | 115.662 | -0.14383 |
| **Ridge (Lags + Market Only)** | No | 88.439 | 108.134 | **0.00024** |
| **HistGBR (Lags + Market Only)** | No | 88.522 | 108.123 | **0.00044** |
| **Ridge (With Opening Stock)** | Yes (Day `t`) | 68.939 | 87.921 | **0.33906** |
| **HistGBR (With Opening Stock)** | Yes (Day `t`) | 68.998 | 88.063 | **0.33693** |
| Supplied `Demand_Forecast` *(Holdout n=9,200)* | N/A (Target-derived) | 8.383 | 10.053 | 0.99136 |

- **Verdict:** Opening `Inventory_Level` lifts `R²` identically for `Ridge` and `HistGBR` solely because `Units_Sold <= Inventory_Level` (same-day inventory-constrained sales realization, not ex-ante demand). Because `Inventory_Level` itself cannot be predicted from `t-1` (`R² = 0.00077`) and ex-ante demand features yield `R² ≈ 0.000`, ML demand forecasting is **not justified** on this dataset.
