# RetailLedger – Retail Inventory & Sales Analytics

RetailLedger is an end-to-end retail data analytics project built to analyze daily store sales, discount margin loss, inventory health, and demand forecast accuracy across multiple stores and products. I developed it using Python, Microsoft SQL Server, and Power BI to turn 73,100 daily inventory records into clear commercial and operational insights.

---

## 🔍 What This Project Covers

- **Overall sales and revenue performance:** Tracking gross revenue, discount costs, net revenue, and daily sales trends across 24 full months.
- **Store-wise and product-wise sales:** Comparing revenue share, sell-through rate, and SKU contribution across stores and categories.
- **Discount and pricing analysis:** Measuring how 5%–20% discounts affect unit sales and net revenue per transaction, alongside competitor pricing position.
- **Inventory availability and stock health:** Classifying daily records into balanced, overstocked, understocked, inventory depletion, and invalid forecast groups.
- **Replenishment and shortage analysis:** Checking whether daily purchase orders respond to low stock or high inventory levels.
- **Demand forecast accuracy:** Auditing bias, error rates, negative forecast anomalies, and whether historical data supports machine learning forecasting.

---

## 🛠️ Tools & Technologies

- **Python:** Pandas, NumPy, SciPy, scikit-learn, Matplotlib, Seaborn
- **Database:** Microsoft SQL Server 2022 (T-SQL, Docker)
- **Business Intelligence:** Power BI Desktop (PBIP/PBIR, DAX)
- **Notebooks & Testing:** Jupyter Notebook, automated Python validation tests
- **Version Control:** Git, GitHub

---

## 📊 Dashboard Preview

### Executive Overview
![Executive Overview](assets/dashboard/01_executive_overview.png)

### Inventory & Replenishment
![Inventory & Replenishment](assets/dashboard/02_inventory_replenishment.png)

### Pricing & Products
![Pricing & Products](assets/dashboard/03_pricing_products.png)

### Forecast Audit & Context
![Forecast Audit & Context](assets/dashboard/04_forecast_audit_context.png)

---

## 📁 Dataset Overview

The dataset covers daily retail store inventory activity from **January 2022 to January 2024**:

- **73,100** daily records
- **5** stores (`S001`–`S005`)
- **20** products (`P0001`–`P0020`)
- **5** product categories
- **4** regions
- **731** dates (January 1, 2022 to January 1, 2024)

Each record represents one daily snapshot for a specific store and product, containing opening inventory, units sold, units ordered, list price, discount percentage, competitor price, weather, season, holiday promotion status, and demand forecast.

---

## 💡 Key Findings

| Metric | Result | What It Shows |
| :--- | :--- | :--- |
| Gross Revenue | $550,228,884.91 | Total list-price value across all units sold. |
| Discount Amount | $55,257,528.65 | 10.04% of gross revenue went to discounts. |
| Net Revenue | $494,971,356.26 | Realized revenue after applying discounts. |
| Units Sold | 9,975,582 | Steady volume averaging about 13,649 units per day across 2022–2023. |
| Sell-Through Rate | 49.72% | Nearly half of total opening stock sold on the same day. |
| Inventory Depletion Days | 369 | Days where 100% of opening stock was sold (used as a stockout proxy, since lost sales are not recorded). |
| Overstocked Records | 34,366 | 47.45% of valid-forecast rows held more than 2x the forecasted demand. |
| Estimated Shortage | 17,293.56 units | Total gap on valid-forecast days where opening stock fell below forecast. |

**Main takeaways:**
- **Discounts eroded margin without lifting volume:** In this observational dataset, 5%–20% discounts showed no measurable association with higher unit sales, while net revenue per record dropped by 18.6% at the 20% tier.
- **Ordering ignored current stock levels:** Average `Units_Ordered` stayed flat (~110 units) whether stock was depleted or heavily overstocked (`r = 0.0011`).
- **Forecast bias and invalid values:** The supplied forecast averaged +5.03 units above actual sales and included 673 negative values, which were separated rather than counted as overstock. Without same-day opening stock, machine learning models achieved near-zero predictive power (`R² ≈ 0.00`).

---

## 📂 Project Structure

```text
RetailLedger/
├── assets/
│   └── dashboard/         # Dashboard images shown in this README
├── config/                # Sample configuration settings
├── data/
│   ├── raw/               # Original retail inventory CSV
│   └── processed/         # Cleaned star-schema tables (fact and dimensions)
├── notebooks/             # Exploratory audit and statistical analysis notebooks
├── powerbi/               # Power BI PBIP project, semantic model, and 32 DAX measures
├── reports/
│   ├── figures/           # Charts generated in Python
│   ├── screenshots/       # Exported Power BI PDF and page screenshots
│   └── ...                # Business insights, KPI dictionary, SQL log, validation report
├── sql/                   # SQL Server DDL, ETL load, views, and analysis queries
├── src/                   # Python data prep, analytics, and chart scripts
├── tests/                 # Automated data quality and parity tests
└── requirements.txt       # Python package dependencies
```

---

## ▶️ How to Run

### 1. Install Python dependencies

```powershell
pip install -r requirements.txt
```

### 2. Run the Python pipeline

Build the processed star-schema tables:

```powershell
python -m src.data_prep
```

Run statistical and forecasting diagnostics:

```powershell
python -m src.analytics
```

Generate Python analytical charts:

```powershell
python -m src.charts
```

### 3. Run automated tests

```powershell
python tests/test_pipeline.py
```

### 4. Set up SQL Server and run SQL scripts

Copy the raw CSV into your SQL Server 2022 Docker container:

```powershell
docker cp data/raw/retail_store_inventory.csv retailledger-sql:/tmp/retail_store_inventory.csv
```

Run the six scripts inside `sql/` in order against `RetailLedgerDB` using `sqlcmd` or SSMS:
1. `sql/01_schema_ddl.sql`
2. `sql/02_etl_load_and_dq.sql`
3. `sql/03_analytical_views.sql`
4. `sql/04_sales_and_pricing_queries.sql`
5. `sql/05_inventory_replenishment_queries.sql`
6. `sql/06_demand_forecast_audit_queries.sql`

### 5. Open the Power BI report

Open `powerbi/RetailLedger.pbip` in Power BI Desktop and click **Refresh** to load the CSV files from `data/processed/`.
