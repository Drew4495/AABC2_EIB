#!/usr/bin/env python3

# ==============================
# Check Existing FA Sensitivity Analysis Outputs
# ==============================
# Purpose:
# Determine whether existing sensitivity reports match the
# requested analysis parameters and are complete enough for reuse.
# This script does not generate or modify files.
#
# Exit codes:
#   0 = Existing reports are reusable
#  10 = No reports exist or analysis parameters changed; regenerate
#  11 = Existing reports are incomplete or their metadata is unreadable




# ------------------------------
# Read requested analysis parameters
# ------------------------------
import argparse
import json
import sys
from pathlib import Path

parser = argparse.ArgumentParser(
    description="Check FA sensitivity outputs for reuse."
)

parser.add_argument("dti_prefix", type=Path)
parser.add_argument("atlas", type=Path)
parser.add_argument("--thresholds", type=float, nargs="+", required=True)
parser.add_argument("--focus", type=float, required=True)
parser.add_argument("--output-dir", type=Path, required=True)
parser.add_argument("--plot", action="store_true")

args = parser.parse_args()

stem = f"{args.dti_prefix.name}_FA_threshold"
parameters_path = args.output_dir / f"{stem}_parameters.json"

expected_parameters = {
    "dti_prefix": str(args.dti_prefix.resolve()),
    "atlas": str(args.atlas.resolve()),
    "thresholds": sorted(set(args.thresholds)),
    "focus": args.focus,
    "plot": args.plot,
}




# ------------------------------
# Check whether the requested analysis has been completed
# ------------------------------
# Older reports without parameter metadata cannot be safely reused.
# They can be regenerated without manually deleting previous files.
if not parameters_path.is_file():
    print("INFO: No parameter record found; sensitivity analysis needs to run.")
    sys.exit(10)

try:
    with parameters_path.open(encoding="utf-8") as file:
        saved_parameters = json.load(file)

except (OSError, ValueError) as error:
    print(f"ERROR: Cannot read sensitivity parameter record: {error}", file=sys.stderr)
    sys.exit(11)

if saved_parameters != expected_parameters:
    print("INFO: Sensitivity analysis parameters changed; regenerating reports.")
    sys.exit(10)




# ------------------------------
# Check expected reports
# ------------------------------
expected_outputs = [
    args.output_dir / f"{stem}_ROI_retention.csv",
    args.output_dir / f"{stem}_summary.csv",
]

if args.plot:
    expected_outputs.append(
        args.output_dir / f"{stem}_retention.png"
    )

for path in expected_outputs:
    if not path.is_file() or path.stat().st_size == 0:
        print(f"ERROR: Missing or empty sensitivity output: {path}", file=sys.stderr)
        sys.exit(11)

print("PASS: Existing sensitivity reports match the requested parameters and are reusable.")
