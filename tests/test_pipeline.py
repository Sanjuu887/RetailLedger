"""Automated data quality, metric parity, edge-case, and star-schema tests."""

from __future__ import annotations

from decimal import Decimal, ROUND_HALF_UP
import json
import sqlite3
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from src.analytics import compute_executive_kpis, load_fact_table
from src.config import PROCESSED_DIR, RAW_DATA_PATH
from src.data_prep import load_raw_data, run_data_quality_audit


def test_raw_dataset_dimensions_and_quality() -> None:
    df = load_raw_data(RAW_DATA_PATH)
    audit = run_data_quality_audit(df)
    assert audit["row_count"] == 73100
    assert audit["column_count"] == 15
    assert audit["unique_dates"] == 731
    assert audit["unique_stores"] == 5
    assert audit["unique_products"] == 20
    assert audit["unique_categories"] == 5
    assert audit["unique_regions"] == 4
    assert audit["total_nulls"] == 0
    assert audit["exact_duplicates"] == 0
    assert audit["grain_duplicates"] == 0
    assert audit["sales_exceed_inventory"] == 0
    assert audit["negative_demand_forecast"] == 673
    assert audit["zero_demand_forecast"] == 0
    assert audit["invalid_or_zero_demand_forecast"] == 673
    assert audit["valid_positive_demand_forecast"] == 72427


def test_star_schema_referential_integrity() -> None:
    fact = pd.read_csv(PROCESSED_DIR / "fact_daily_inventory_sales.csv")
    dim_date = pd.read_csv(PROCESSED_DIR / "dim_date.csv")
    dim_store = pd.read_csv(PROCESSED_DIR / "dim_store.csv")
    dim_product = pd.read_csv(PROCESSED_DIR / "dim_product.csv")
    dim_category = pd.read_csv(PROCESSED_DIR / "dim_category.csv")
    dim_region = pd.read_csv(PROCESSED_DIR / "dim_region.csv")
    dim_ctx = pd.read_csv(PROCESSED_DIR / "dim_market_context.csv")

    assert len(fact) == 73100
    assert set(fact["Date_Key"]).issubset(set(dim_date["Date_Key"]))
    assert set(fact["Store_Key"]).issubset(set(dim_store["Store_Key"]))
    assert set(fact["Product_Key"]).issubset(set(dim_product["Product_Key"]))
    assert set(fact["Category_Key"]).issubset(set(dim_category["Category_Key"]))
    assert set(fact["Region_Key"]).issubset(set(dim_region["Region_Key"]))
    assert set(fact["Context_Key"]).issubset(set(dim_ctx["Context_Key"]))


def test_independent_metric_and_inventory_edge_cases() -> None:
    """Independently recalculate KPIs from raw CSV and verify invalid-forecast exclusion & depletion proxy."""
    raw = pd.read_csv(RAW_DATA_PATH)
    fact = load_fact_table(PROCESSED_DIR)
    kpis = compute_executive_kpis(fact)

    raw_gross = round(float((raw["Units Sold"] * raw["Price"]).sum()), 2)
    assert abs(raw_gross - kpis["gross_revenue"]) < 0.01
    assert abs((kpis["gross_revenue"] - kpis["discount_leakage"]) - kpis["net_revenue"]) < 0.01

    # Invalid/zero forecast records must be preserved raw, flagged, and excluded from Overstocked & Excess_Units
    invalid_rows = fact[fact["Demand_Forecast"] <= 0]
    assert len(invalid_rows) == 673
    assert (invalid_rows["Is_Valid_Forecast"] == 0).all()
    assert (invalid_rows["Stock_Health_Status"] == "Invalid/Zero Forecast").all()
    assert (invalid_rows["Shortage_Units"] == 0.0).all()
    assert (invalid_rows["Excess_Units"] == 0.0).all()
    assert invalid_rows["Stock_Gap_vs_Forecast"].isna().all()
    assert int((fact["Units_Sold"] == 0).sum()) == 360

    # Reconciled stock health counts & recalculated excess/shortage KPIs
    assert kpis["inventory_depletion_days_count"] == 369
    assert kpis["understocked_only_days_count"] == 2351
    assert kpis["depletion_and_understocked_overlap_count"] == 234
    assert kpis["shortage_exposed_days_count"] == 2585
    assert kpis["total_at_risk_days_count"] == 2720
    assert kpis["stock_health_counts"]["Balanced"] == 35341
    assert kpis["stock_health_counts"]["Overstocked (>2x Forecast)"] == 34366
    assert kpis["stock_health_counts"]["Invalid/Zero Forecast"] == 673
    assert abs(kpis["total_shortage_units"] - 17293.56) < 0.01
    assert abs(kpis["total_excess_units_above_1x_valid"] - 9600925.64) < 0.01
    assert abs(kpis["forecast_mae"] - 8.338) < 0.001
    assert abs(kpis["forecast_rmse"] - 10.015) < 0.001


def test_relational_sql_parity_via_sqlite() -> None:
    """
    Load star-schema CSVs into an in-memory SQLite relational database and verify
    that relational SQL joins/aggregations match Python KPIs identically.
    """
    fact = load_fact_table(PROCESSED_DIR)
    py_kpis = compute_executive_kpis(fact)

    conn = sqlite3.connect(":memory:")
    for tbl in [
        "dim_date",
        "dim_store",
        "dim_product",
        "dim_category",
        "dim_region",
        "dim_market_context",
        "fact_daily_inventory_sales",
    ]:
        pd.read_csv(PROCESSED_DIR / f"{tbl}.csv").to_sql(tbl, conn, index=False)

    row = conn.execute(
        """
        SELECT
            COUNT(*) AS total_records,
            SUM(f.Units_Sold) AS total_units_sold,
            ROUND(SUM(f.Gross_Revenue), 2) AS gross_revenue,
            ROUND(SUM(f.Discount_Amount), 2) AS discount_leakage,
            ROUND(SUM(f.Net_Revenue), 2) AS net_revenue,
            SUM(f.Is_Inventory_Depletion_Day) AS depletion_days,
            SUM(CASE WHEN f.Is_Valid_Forecast = 1 AND f.Inventory_Level < f.Demand_Forecast THEN 1 ELSE 0 END) AS shortage_exposed_days,
            ROUND(SUM(f.Excess_Units), 2) AS total_excess_units,
            ROUND(AVG(f.Abs_Forecast_Error), 3) AS forecast_mae,
            ROUND(AVG(f.Forecast_Error), 3) AS forecast_bias
        FROM fact_daily_inventory_sales f
        INNER JOIN dim_date d ON f.Date_Key = d.Date_Key
        INNER JOIN dim_store s ON f.Store_Key = s.Store_Key
        INNER JOIN dim_product p ON f.Product_Key = p.Product_Key
        """
    ).fetchone()

    assert row[0] == py_kpis["total_records"]
    assert row[1] == py_kpis["total_units_sold"]
    assert abs(row[2] - py_kpis["gross_revenue"]) < 0.05
    assert abs(row[3] - py_kpis["discount_leakage"]) < 0.05
    assert abs(row[4] - py_kpis["net_revenue"]) < 0.05
    assert row[5] == py_kpis["inventory_depletion_days_count"]
    assert row[6] == py_kpis["shortage_exposed_days_count"]
    assert abs(row[7] - py_kpis["total_excess_units_above_1x_valid"]) < 0.05
    assert abs(row[8] - py_kpis["forecast_mae"]) < 0.002
    assert abs(row[9] - py_kpis["forecast_mean_bias"]) < 0.002
    conn.close()


def test_financial_precision_and_discount_tier_consistency() -> None:
    """Verify exact base-10 ROUND_HALF_UP financial math and SQL Server DECIMAL parity."""
    fact = load_fact_table(PROCESSED_DIR)
    kpis = compute_executive_kpis(fact)

    # Row-level accounting invariant: Gross_Revenue - Discount_Amount == Net_Revenue
    row_diff = (fact["Gross_Revenue"] - fact["Discount_Amount"] - fact["Net_Revenue"]).abs().max()
    assert row_diff < 1e-6

    # 0% discount tier must have zero discount leakage
    assert (fact.loc[fact["Discount_Pct"] == 0, "Discount_Amount"] == 0.0).all()
    assert set(fact["Discount_Pct"].unique()) == {0, 5, 10, 15, 20}

    # Exact parity with T-SQL DECIMAL(14, 2) commercial rounding ($0.00 discrepancy)
    assert kpis["gross_revenue"] == 550228884.91
    assert kpis["discount_leakage"] == 55257528.65
    assert kpis["net_revenue"] == 494971356.26

    # Spot-check Net_Unit_Price exact half-up rounding to 4 decimals
    sample = fact.head(200)
    cent_unit = Decimal("0.0001")
    for price, disc, net_u in zip(sample["Price"], sample["Discount_Pct"], sample["Net_Unit_Price"]):
        expected = float((Decimal(str(price)) * Decimal(100 - int(disc)) / Decimal(100)).quantize(cent_unit, rounding=ROUND_HALF_UP))
        assert abs(net_u - expected) < 1e-7


def test_inventory_health_and_forecast_validity_boundaries() -> None:
    """Verify mutually exclusive stock-health classification and forecast validity isolation."""
    fact = load_fact_table(PROCESSED_DIR)
    counts = fact["Stock_Health_Status"].value_counts().to_dict()
    assert sum(counts.values()) == 73100
    assert counts == {
        "Balanced": 35341,
        "Overstocked (>2x Forecast)": 34366,
        "Understocked (< Forecast)": 2351,
        "Invalid/Zero Forecast": 673,
        "Inventory Depletion (100% Sold)": 369,
    }

    # Depletion proxy never exceeds opening inventory and matches Units_Sold == Inventory_Level
    assert (fact["Units_Sold"] <= fact["Inventory_Level"]).all()
    assert int((fact["Units_Sold"] == fact["Inventory_Level"]).sum()) == 369
    assert int((fact["Stock_Health_Status"] == "Inventory Depletion (100% Sold)").sum()) == 369

    # Valid forecast flag and excess/shortage isolation
    assert int((fact["Is_Valid_Forecast"] == 1).sum()) == 72427
    assert int((fact["Is_Negative_Forecast"] == 1).sum()) == 673
    assert int((fact["Is_Zero_Forecast"] == 1).sum()) == 0
    assert (fact.loc[fact["Inventory_Level"] <= fact["Demand_Forecast"], "Excess_Units"] == 0.0).all()
    assert (fact.loc[fact["Is_Valid_Forecast"] == 0, "Shortage_Units"] == 0.0).all()


def test_powerbi_pbip_static_integrity() -> None:
    """Verify Power BI PBIP semantic model tables, 32 DAX measures, and 4-page PBIR visual references."""
    pbip_dir = ROOT / "powerbi"
    model = json.loads((pbip_dir / "RetailLedger.SemanticModel" / "model.bim").read_text(encoding="utf-8"))
    pages_dir = pbip_dir / "RetailLedger.Report" / "definition" / "pages"
    pages_meta = json.loads((pages_dir / "pages.json").read_text(encoding="utf-8"))

    tables = {t["name"]: t for t in model["model"]["tables"]}
    expected_tables = {
        "dim_date",
        "dim_store",
        "dim_product",
        "dim_category",
        "dim_region",
        "dim_market_context",
        "fact_daily_inventory_sales",
        "_Measures",
    }
    assert expected_tables.issubset(set(tables.keys()))
    core_rels = [
        r for r in model["model"]["relationships"]
        if r["fromTable"] == "fact_daily_inventory_sales" and not r["toTable"].startswith("LocalDateTable_")
    ]
    assert len(core_rels) == 6
    assert len(tables["_Measures"]["measures"]) == 32
    assert len(pages_meta["pageOrder"]) == 4

    table_cols = {name: {c["name"] for c in tbl.get("columns", [])} for name, tbl in tables.items()}
    measure_names = {m["name"] for m in tables["_Measures"]["measures"]}

    page_titles = []
    for page_id in pages_meta["pageOrder"]:
        page_json = json.loads((pages_dir / page_id / "page.json").read_text(encoding="utf-8"))
        page_titles.append(page_json["displayName"])
        for v_file in (pages_dir / page_id / "visuals").glob("*/visual.json"):
            vis = json.loads(v_file.read_text(encoding="utf-8")).get("visual", {})
            qstate = vis.get("query", {}).get("queryState", {})
            for bucket in qstate.values():
                for proj in bucket.get("projections", []):
                    field = proj.get("field", {})
                    if "Column" in field:
                        src = field["Column"]["Expression"]["SourceRef"]["Entity"]
                        prop = field["Column"]["Property"]
                        assert prop in table_cols[src], f"Missing column {src}.{prop}"
                    elif "Measure" in field:
                        prop = field["Measure"]["Property"]
                        assert prop in measure_names, f"Missing measure {prop}"

    assert page_titles == [
        "Executive Overview",
        "Inventory & Replenishment",
        "Pricing & Products",
        "Forecast Audit & Context",
    ]


if __name__ == "__main__":
    test_raw_dataset_dimensions_and_quality()
    test_star_schema_referential_integrity()
    test_independent_metric_and_inventory_edge_cases()
    test_relational_sql_parity_via_sqlite()
    test_financial_precision_and_discount_tier_consistency()
    test_inventory_health_and_forecast_validity_boundaries()
    test_powerbi_pbip_static_integrity()
    print("ALL_RETAILLEDGER_TESTS_PASSED")
