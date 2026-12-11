#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# RUN SCIENTIFIC QC FOR ALL NORMALIZED SC MATRICES
# ============================================================
# Generate three QC figures for each normalized SC matrix.
# Scientific QC calculations are handled by QC_SC_normalized.py.




# ============================================================
# 1. READ ARGUMENTS AND CONFIGURATION
# ============================================================

SUBJECT_ID="$1"
VISIT_ID="$2"
CONFIG_PATH="$3"

source "$CONFIG_PATH"




# ============================================================
# 2. DEFINE INPUT AND OUTPUT DIRECTORIES
# ============================================================

SC_DIR="$SC_OUTPUT_DIR/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"
NORMALIZED_SC_DIR="$SC_DIR/normalized"

QC_OUTPUT_DIR="$PROJECT_ROOT/qc/normalized_SC/$SUBJECT_ID/$VISIT_ID/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

QC_SCRIPT="$SCRIPTS_ROOT/qc/QC_SC_normalized.py"




# ============================================================
# 3. GENERATE QC FOR EACH NORMALIZED SC
# ============================================================

for SC_FILE in "$NORMALIZED_SC_DIR"/SC_*.csv; do

    SC_NAME="$(basename "$SC_FILE" .csv)"

    echo "Generating QC: $SC_NAME"

    python3 "$QC_SCRIPT" \
        --sc "$SC_FILE" \
        --roi-metadata "$SC_DIR/roi_metadata.csv" \
        --output-dir "$QC_OUTPUT_DIR/$SC_NAME"

done




# ============================================================
# 4. REPORT COMPLETION
# ============================================================

echo ""
echo "SC normalization QC complete."
echo "Output: $QC_OUTPUT_DIR"
