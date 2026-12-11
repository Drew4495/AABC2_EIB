
#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# AABC2 STRUCTURAL CONNECTOME NORMALIZATION
# ============================================================
# PURPOSE:
# Generate all predefined normalization variants from an
# existing raw directed structural connectivity matrix.
#
# RESPONSIBILITY:
# Handle AABC2-specific paths, logging, and execution.
# Scientific calculations are performed by Python.
#
# INPUTS:
#   - SUBJECT_ID, VISIT_ID, CONFIG_PATH
#   - SC_raw_directed.csv
#   - roi_metadata.csv
#   - raw_SC_provenance.json
#
# OUTPUTS:
#   - Normalized SC matrices
#   - normalization_provenance.json
#   - SC_normalization.log
# ============================================================




# ============================================================
# 1. READ PIPELINE ARGUMENTS
# ============================================================

SUBJECT_ID="${1:?SUBJECT_ID required}"
VISIT_ID="${2:?VISIT_ID required}"
CONFIG_PATH="${3:?CONFIG_PATH required}"




# ============================================================
# 2. LOAD SHARED CONFIGURATION
# ============================================================

source "$CONFIG_PATH"




# ============================================================
# 3. DEFINE INPUT AND OUTPUT DIRECTORIES
# ============================================================

# Existing raw structural connectivity outputs.
SC_DIR="$SC_OUTPUT_DIR/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

# Destination for all normalized matrices.
NORMALIZED_SC_DIR="$SC_DIR/normalized"




# ============================================================
# 4. INITIALIZE STAGE LOGGING
# ============================================================

SC_NORMALIZATION_LOG="$RUN_LOG_DIR/SC_normalization.log"

# Capture output in the stage log while preserving pipeline logging.
exec > >(tee -a "$SC_NORMALIZATION_LOG") 2>&1

SC_NORMALIZATION_START_EPOCH=$(date +%s)

echo ""
echo "============================================"
echo "Structural Connectivity Normalization"
echo "============================================"
echo "Subject:       $SUBJECT_ID"
echo "Visit:         $VISIT_ID"
echo "Start:         $(date '+%Y-%m-%d %H:%M:%S')"
echo "Input:         $SC_DIR"
echo "Output:        $NORMALIZED_SC_DIR"
echo "============================================"




# ============================================================
# 5. EXECUTE SC NORMALIZATION
# ============================================================

python3 "$SCRIPTS_ROOT/pipelines/pipeline_AABC2_bedpostx_to_SC/SC_normalization/build_normalized_SC_all.py" \
    --sc-dir "$SC_DIR" \
    --output-dir "$NORMALIZED_SC_DIR"




# ============================================================
# 6. FINALIZE LOGGING AND REPORT STATUS
# ============================================================

SC_NORMALIZATION_END_EPOCH=$(date +%s)

echo ""
echo "SC normalization completed successfully."
echo "End:       $(date '+%Y-%m-%d %H:%M:%S')"
echo "Runtime:   $((SC_NORMALIZATION_END_EPOCH - SC_NORMALIZATION_START_EPOCH)) seconds"
echo "Output:    $NORMALIZED_SC_DIR"
echo ""
