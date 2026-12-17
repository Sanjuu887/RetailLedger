"""Project paths and analytical thresholds for RetailLedger."""

from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
RAW_DATA_PATH = ROOT_DIR / "data" / "raw" / "retail_store_inventory.csv"
PROCESSED_DIR = ROOT_DIR / "data" / "processed"
FIGURES_DIR = ROOT_DIR / "reports" / "figures"
REPORTS_DIR = ROOT_DIR / "reports"

# Operational thresholds
OVERSTOCK_MULTIPLIER = 2.0
COMPLETE_PERIOD_END = "2023-12-31"
RANDOM_SEED = 42
