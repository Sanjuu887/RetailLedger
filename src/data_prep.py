"""Data loading, quality validation, feature engineering, and star-schema export for RetailLedger."""

from __future__ import annotations

from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
from typing import Any

import numpy as np
import pandas as pd

from src.config import COMPLETE_PERIOD_END, OVERSTOCK_MULTIPLIER, PROCESSED_DIR, RAW_DATA_PATH


EXPECTED_COLUMNS = [
    "Date",
    "Store ID",
    "Product ID",
    "Category",
    "Region",
    "Inventory Level",
    "Units Sold",
    "Units Ordered",
    "Demand Forecast",
    "Price",
    "Discount",
    "Weather Condition",
    "Holiday/Promotion",
    "Competitor Pricing",
    "Seasonality",
]


def load_raw_data(path: Path = RAW_DATA_PATH) -> pd.DataFrame:
    """Load the raw retail store inventory CSV and validate schema."""
    df = pd.read_csv(path)
    missing_cols = [c for c in EXPECTED_COLUMNS if c not in df.columns]
    if missing_cols:
        raise ValueError(f"Missing expected columns: {missing_cols}")

    # Raw CSV stores dates as DD-MM-YYYY (e.g., 01-01-2022 .. 01-01-2024)
    df["Date_Parsed"] = pd.to_datetime(df["Date"], format="%d-%m-%Y", errors="raise")
    return df


def run_data_quality_audit(df: pd.DataFrame) -> dict[str, Any]:
    """Run deterministic data quality checks and return an audit summary dictionary."""
    null_counts = df[EXPECTED_COLUMNS].isnull().sum().to_dict()
    total_nulls = int(sum(null_counts.values()))
    exact_duplicates = int(df.duplicated(subset=EXPECTED_COLUMNS).sum())
    grain_duplicates = int(df.duplicated(subset=["Date_Parsed", "Store ID", "Product ID"]).sum())

    negative_inventory = int((df["Inventory Level"] < 0).sum())
    negative_units_sold = int((df["Units Sold"] < 0).sum())
    negative_units_ordered = int((df["Units Ordered"] < 0).sum())
    non_positive_price = int((df["Price"] <= 0).sum())
    sales_exceed_inventory = int((df["Units Sold"] > df["Inventory Level"]).sum())
    negative_demand_forecast = int((df["Demand Forecast"] < 0).sum())
    zero_demand_forecast = int((df["Demand Forecast"] == 0).sum())
    partial_month_rows = int((df["Date_Parsed"] > pd.Timestamp(COMPLETE_PERIOD_END)).sum())

    # Structural relationship checks (critical for dimensional modeling)
    regions_per_store = df.groupby("Store ID")["Region"].nunique().to_dict()
    categories_per_product = df.groupby("Product ID")["Category"].nunique().to_dict()

    audit = {
        "row_count": int(len(df)),
        "column_count": int(len(EXPECTED_COLUMNS)),
        "date_min": df["Date_Parsed"].min().strftime("%Y-%m-%d"),
        "date_max": df["Date_Parsed"].max().strftime("%Y-%m-%d"),
        "unique_dates": int(df["Date_Parsed"].nunique()),
        "unique_stores": int(df["Store ID"].nunique()),
        "unique_products": int(df["Product ID"].nunique()),
        "unique_categories": int(df["Category"].nunique()),
        "unique_regions": int(df["Region"].nunique()),
        "total_nulls": total_nulls,
        "exact_duplicates": exact_duplicates,
        "grain_duplicates": grain_duplicates,
        "negative_inventory": negative_inventory,
        "negative_units_sold": negative_units_sold,
        "negative_units_ordered": negative_units_ordered,
        "non_positive_price": non_positive_price,
        "sales_exceed_inventory": sales_exceed_inventory,
        "negative_demand_forecast": negative_demand_forecast,
        "zero_demand_forecast": zero_demand_forecast,
        "invalid_or_zero_demand_forecast": negative_demand_forecast + zero_demand_forecast,
        "valid_positive_demand_forecast": int(len(df) - negative_demand_forecast - zero_demand_forecast),
        "partial_month_rows_2024": partial_month_rows,
        "max_regions_per_store": int(max(regions_per_store.values())),
        "max_categories_per_product": int(max(categories_per_product.values())),
    }
    return audit


def _compute_exact_financials(
    units_sold: pd.Series,
    price: pd.Series,
    discount_pct: pd.Series,
    competitor_price: pd.Series,
) -> dict[str, np.ndarray]:
    """
    Compute exact base-10 financials using commercial rounding (ROUND_HALF_UP).

    Using Decimal arithmetic avoids IEEE-754 binary float64 drift and half-even
    banker's rounding differences so Python matches T-SQL DECIMAL(14, 2) and
    DECIMAL(12, 4) persisted columns down to the exact cent ($0.00 discrepancy).
    """
    cent = Decimal("0.01")
    four_dp = Decimal("0.0001")
    hundred = Decimal("100")

    net_unit_prices: list[float] = []
    gross_revs: list[float] = []
    disc_amts: list[float] = []
    net_revs: list[float] = []
    net_vs_comp: list[float] = []

    for u_val, p_val, d_val, c_val in zip(units_sold, price, discount_pct, competitor_price):
        u_dec = Decimal(int(u_val))
        p_dec = Decimal(str(p_val))
        d_dec = Decimal(int(d_val))
        c_dec = Decimal(str(c_val))

        net_unit = (p_dec * (hundred - d_dec) / hundred).quantize(four_dp, rounding=ROUND_HALF_UP)
        gross = (u_dec * p_dec).quantize(cent, rounding=ROUND_HALF_UP)
        disc = (u_dec * p_dec * d_dec / hundred).quantize(cent, rounding=ROUND_HALF_UP)
        net = gross - disc
        net_comp = (net_unit - c_dec).quantize(cent, rounding=ROUND_HALF_UP)

        net_unit_prices.append(float(net_unit))
        gross_revs.append(float(gross))
        disc_amts.append(float(disc))
        net_revs.append(float(net))
        net_vs_comp.append(float(net_comp))

    return {
        "Net_Unit_Price": np.array(net_unit_prices, dtype=float),
        "Gross_Revenue": np.array(gross_revs, dtype=float),
        "Discount_Amount": np.array(disc_amts, dtype=float),
        "Net_Revenue": np.array(net_revs, dtype=float),
        "Net_Price_vs_Competitor": np.array(net_vs_comp, dtype=float),
    }


def enrich_transactions(df: pd.DataFrame) -> pd.DataFrame:
    """Derive clean financial, inventory health, pricing, and forecast audit columns."""
    out = df.copy()
    out = out.rename(
        columns={
            "Store ID": "Store_ID",
            "Product ID": "Product_ID",
            "Inventory Level": "Inventory_Level",
            "Units Sold": "Units_Sold",
            "Units Ordered": "Units_Ordered",
            "Demand Forecast": "Demand_Forecast",
            "Discount": "Discount_Pct",
            "Weather Condition": "Weather_Condition",
            "Holiday/Promotion": "Holiday_Promotion",
            "Competitor Pricing": "Competitor_Pricing",
        }
    )

    out["Date"] = out["Date_Parsed"].dt.strftime("%Y-%m-%d")
    out["Date_Key"] = out["Date_Parsed"].dt.strftime("%Y%m%d").astype(int)
    out["Is_Complete_Month"] = (out["Date_Parsed"] <= pd.Timestamp(COMPLETE_PERIOD_END)).astype(int)

    # Exact base-10 commercial-rounded pricing & revenue derivations (matches T-SQL DECIMAL)
    fin = _compute_exact_financials(
        out["Units_Sold"],
        out["Price"],
        out["Discount_Pct"],
        out["Competitor_Pricing"],
    )
    out["Net_Unit_Price"] = fin["Net_Unit_Price"]
    out["Gross_Revenue"] = fin["Gross_Revenue"]
    out["Discount_Amount"] = fin["Discount_Amount"]
    out["Net_Revenue"] = fin["Net_Revenue"]

    out["Competitor_Price_Diff"] = (out["Price"] - out["Competitor_Pricing"]).round(2)
    out["Net_Price_vs_Competitor"] = fin["Net_Price_vs_Competitor"]
    out["Price_Position"] = np.select(
        [out["Price"] < out["Competitor_Pricing"], out["Price"] > out["Competitor_Pricing"]],
        ["Undercutting Competitor", "Premium vs Competitor"],
        default="At Parity",
    )

    # Demand forecast validity & audit derivations (preserve raw Demand_Forecast verbatim)
    out["Is_Negative_Forecast"] = (out["Demand_Forecast"] < 0).astype(int)
    out["Is_Zero_Forecast"] = (out["Demand_Forecast"] == 0).astype(int)
    out["Is_Valid_Forecast"] = (out["Demand_Forecast"] > 0).astype(int)
    out["Forecast_Validity_Status"] = np.select(
        [out["Demand_Forecast"] < 0, out["Demand_Forecast"] == 0],
        ["Negative (<0)", "Zero (=0)"],
        default="Valid (>0)",
    )
    out["Forecast_Error"] = (out["Demand_Forecast"] - out["Units_Sold"]).round(2)
    out["Abs_Forecast_Error"] = out["Forecast_Error"].abs().round(2)
    out["Forecast_Status"] = np.select(
        [out["Forecast_Error"] > 0, out["Forecast_Error"] < 0],
        ["Over-Forecasted", "Under-Forecasted"],
        default="Exact",
    )

    # Inventory health & replenishment derivations
    # Note: Units_Sold == Inventory_Level is an inventory depletion proxy (potential stockout),
    # because the dataset has no explicit unmet-demand or lost-sales column.
    # Invalid/zero forecast rows (Demand_Forecast <= 0) are excluded from forecast-ratio metrics.
    out["Ending_Inventory_Est"] = (out["Inventory_Level"] - out["Units_Sold"]).astype(int)
    out["Sell_Through_Rate"] = np.where(
        out["Inventory_Level"] > 0,
        (out["Units_Sold"] / out["Inventory_Level"]).round(4),
        0.0,
    )
    valid_fc = out["Demand_Forecast"] > 0
    out["Stock_Gap_vs_Forecast"] = np.where(
        valid_fc,
        (out["Inventory_Level"] - out["Demand_Forecast"]).round(2),
        np.nan,
    )
    out["Shortage_Units"] = np.where(
        valid_fc,
        np.maximum(0.0, out["Demand_Forecast"] - out["Inventory_Level"]).round(2),
        0.0,
    )
    out["Excess_Units"] = np.where(
        valid_fc,
        np.maximum(0.0, out["Inventory_Level"] - out["Demand_Forecast"]).round(2),
        0.0,
    )

    out["Is_Inventory_Depletion_Day"] = (out["Units_Sold"] == out["Inventory_Level"]).astype(int)
    out["Is_Zero_Sales_Day"] = (out["Units_Sold"] == 0).astype(int)
    out["Stock_Health_Status"] = np.select(
        [
            out["Units_Sold"] == out["Inventory_Level"],
            out["Demand_Forecast"] <= 0,
            out["Inventory_Level"] < out["Demand_Forecast"],
            out["Inventory_Level"] > OVERSTOCK_MULTIPLIER * out["Demand_Forecast"],
        ],
        [
            "Inventory Depletion (100% Sold)",
            "Invalid/Zero Forecast",
            "Understocked (< Forecast)",
            "Overstocked (>2x Forecast)",
        ],
        default="Balanced",
    )

    return out


def build_star_schema(enriched: pd.DataFrame) -> dict[str, pd.DataFrame]:
    """Build conformed dimension tables and fact table reflecting actual data relationships."""
    # 1. DimDate (covering all 731 unique dates cleanly)
    unique_dates = pd.DataFrame({"Full_Date": pd.to_datetime(enriched["Date"].unique())}).sort_values("Full_Date")
    dim_date = pd.DataFrame(
        {
            "Date_Key": unique_dates["Full_Date"].dt.strftime("%Y%m%d").astype(int),
            "Full_Date": unique_dates["Full_Date"].dt.strftime("%Y-%m-%d"),
            "Year": unique_dates["Full_Date"].dt.year,
            "Quarter": unique_dates["Full_Date"].dt.quarter,
            "Year_Quarter": unique_dates["Full_Date"].dt.to_period("Q").astype(str),
            "Month_Number": unique_dates["Full_Date"].dt.month,
            "Month_Name": unique_dates["Full_Date"].dt.strftime("%B"),
            "Month_Short": unique_dates["Full_Date"].dt.strftime("%b"),
            "Year_Month": unique_dates["Full_Date"].dt.strftime("%Y-%m"),
            "Day_of_Month": unique_dates["Full_Date"].dt.day,
            "Day_of_Week_Num": unique_dates["Full_Date"].dt.dayofweek + 1,
            "Day_Name": unique_dates["Full_Date"].dt.strftime("%A"),
            "Is_Weekend": (unique_dates["Full_Date"].dt.dayofweek >= 5).astype(int),
            "Is_Complete_Month": (unique_dates["Full_Date"] <= pd.Timestamp(COMPLETE_PERIOD_END)).astype(int),
        }
    ).reset_index(drop=True)

    # 2. Independent conformed dimensions (because Store_ID !=> Region and Product_ID !=> Category)
    stores = sorted(enriched["Store_ID"].unique())
    dim_store = pd.DataFrame(
        {
            "Store_Key": range(1, len(stores) + 1),
            "Store_ID": stores,
            "Store_Name": [f"Store {s}" for s in stores],
        }
    )

    products = sorted(enriched["Product_ID"].unique())
    dim_product = pd.DataFrame(
        {
            "Product_Key": range(1, len(products) + 1),
            "Product_ID": products,
            "Product_Label": [f"SKU {p}" for p in products],
        }
    )

    categories = sorted(enriched["Category"].unique())
    dim_category = pd.DataFrame(
        {
            "Category_Key": range(1, len(categories) + 1),
            "Category_Name": categories,
        }
    )

    regions = sorted(enriched["Region"].unique())
    dim_region = pd.DataFrame(
        {
            "Region_Key": range(1, len(regions) + 1),
            "Region_Name": regions,
        }
    )

    # 3. DimMarketContext (Weather x Seasonality x Holiday_Promotion)
    ctx_combos = (
        enriched[["Weather_Condition", "Seasonality", "Holiday_Promotion"]]
        .drop_duplicates()
        .sort_values(["Seasonality", "Weather_Condition", "Holiday_Promotion"])
        .reset_index(drop=True)
    )
    ctx_combos.insert(0, "Context_Key", range(1, len(ctx_combos) + 1))
    ctx_combos["Promo_Label"] = np.where(ctx_combos["Holiday_Promotion"] == 1, "Promo/Holiday", "Regular Day")

    # Map surrogate keys onto Fact table
    fact = enriched.merge(dim_store[["Store_Key", "Store_ID"]], on="Store_ID", how="left")
    fact = fact.merge(dim_product[["Product_Key", "Product_ID"]], on="Product_ID", how="left")
    fact = fact.merge(dim_category[["Category_Key", "Category_Name"]], left_on="Category", right_on="Category_Name", how="left")
    fact = fact.merge(dim_region[["Region_Key", "Region_Name"]], left_on="Region", right_on="Region_Name", how="left")
    fact = fact.merge(
        ctx_combos[["Context_Key", "Weather_Condition", "Seasonality", "Holiday_Promotion"]],
        on=["Weather_Condition", "Seasonality", "Holiday_Promotion"],
        how="left",
    )

    fact = fact.sort_values(["Date_Key", "Store_Key", "Product_Key"]).reset_index(drop=True)
    fact.insert(0, "Inventory_Fact_Key", range(1, len(fact) + 1))

    fact_cols = [
        "Inventory_Fact_Key",
        "Date_Key",
        "Store_Key",
        "Product_Key",
        "Category_Key",
        "Region_Key",
        "Context_Key",
        "Date",
        "Store_ID",
        "Product_ID",
        "Category",
        "Region",
        "Weather_Condition",
        "Seasonality",
        "Holiday_Promotion",
        "Inventory_Level",
        "Units_Sold",
        "Units_Ordered",
        "Ending_Inventory_Est",
        "Demand_Forecast",
        "Is_Negative_Forecast",
        "Is_Zero_Forecast",
        "Is_Valid_Forecast",
        "Forecast_Validity_Status",
        "Forecast_Error",
        "Abs_Forecast_Error",
        "Forecast_Status",
        "Price",
        "Discount_Pct",
        "Net_Unit_Price",
        "Competitor_Pricing",
        "Competitor_Price_Diff",
        "Net_Price_vs_Competitor",
        "Price_Position",
        "Gross_Revenue",
        "Discount_Amount",
        "Net_Revenue",
        "Sell_Through_Rate",
        "Stock_Gap_vs_Forecast",
        "Shortage_Units",
        "Excess_Units",
        "Is_Inventory_Depletion_Day",
        "Is_Zero_Sales_Day",
        "Stock_Health_Status",
        "Is_Complete_Month",
    ]
    fact = fact[fact_cols]

    return {
        "dim_date": dim_date,
        "dim_store": dim_store,
        "dim_product": dim_product,
        "dim_category": dim_category,
        "dim_region": dim_region,
        "dim_market_context": ctx_combos,
        "fact_daily_inventory_sales": fact,
    }


def export_star_schema(tables: dict[str, pd.DataFrame], output_dir: Path = PROCESSED_DIR) -> dict[str, Path]:
    """Export all star-schema DataFrames to CSV inside output_dir."""
    output_dir.mkdir(parents=True, exist_ok=True)
    written: dict[str, Path] = {}
    for name, table_df in tables.items():
        target = output_dir / f"{name}.csv"
        table_df.to_csv(target, index=False)
        written[name] = target
    return written


def run_pipeline() -> dict[str, Any]:
    """Execute full data preparation pipeline and return audit + table row counts."""
    raw_df = load_raw_data()
    audit = run_data_quality_audit(raw_df)
    enriched_df = enrich_transactions(raw_df)
    tables = build_star_schema(enriched_df)
    written = export_star_schema(tables)
    return {
        "audit": audit,
        "table_rows": {k: int(len(v)) for k, v in tables.items()},
        "files_written": {k: str(v) for k, v in written.items()},
    }


if __name__ == "__main__":
    result = run_pipeline()
    print("=== DATA QUALITY AUDIT ===")
    for k, v in result["audit"].items():
        print(f"  {k}: {v}")
    print("\n=== STAR SCHEMA ROW COUNTS ===")
    for k, v in result["table_rows"].items():
        print(f"  {k}: {v:,}")
