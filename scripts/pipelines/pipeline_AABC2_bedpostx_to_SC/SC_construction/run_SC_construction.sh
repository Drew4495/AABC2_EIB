#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# AABC2 STRUCTURAL CONNECTOME CONSTRUCTION
# ============================================================
#
# PURPOSE:
# Construct structural connectivity matrices from existing
# probabilistic tractography outputs.
#
# RESPONSIBILITY:
# This script handles AABC2-specific stage orchestration.
# It does NOT implement scientific connectivity calculations.
#
# EXPECTED INPUTS:
#   1. Subject ID
#   2. Visit ID
#   3. Configuration file
#   4. Completed Probtrackx --os2t outputs
#   5. ROI manifest and FA-restricted ROI masks
#
# EXPECTED OUTPUTS:
#   - SC_raw_directed.csv
#   - roi_metadata.csv
#   - raw_SC_provenance.json
#
# Normalization and symmetrization are performed separately.
#
# ============================================================




# ============================================================
# 1. READ PIPELINE ARGUMENTS
# ============================================================
# RESPONSIBILITY:
# Receive information from the MASTER pipeline.

# Require exactly 3 arguments: SUBJECT_ID, VISIT_ID, CONFIG_PATH
if [[ $# -ne 3 ]]; then
  echo "ERROR: Expected exactly 3 arguments: SUBJECT_ID VISIT_ID CONFIG_PATH" >&2
  echo "Usage: bash $(basename "$0") <SUBJECT_ID> <VISIT_ID> <CONFIG_PATH>" >&2
  exit 1
fi

# Assign the arguments to descriptive variable names
SUBJECT_ID="$1"
VISIT_ID="$2"
CONFIG_PATH="$3"

# Ensure none of the arguments are empty
if [[ -z "$SUBJECT_ID" || -z "$VISIT_ID" || -z "$CONFIG_PATH" ]]; then
  echo "ERROR: SUBJECT_ID, VISIT_ID, and CONFIG_PATH must not be empty." >&2
  exit 1
fi




# ============================================================
# 2. LOAD SHARED CONFIGURATION
# ============================================================
# RESPONSIBILITY:
# Load global settings and identify the scripts required for SC construction.
source "$CONFIG_PATH"




# ============================================================
# 3. DEFINE INPUT AND OUTPUT DIRECTORIES
# ============================================================
# RESPONSIBILITY:
# Translate AABC2 configuration into the appropriate paths.

# Existing probabilistic tractography outputs
TRACT_DIR="$TRACTOGRAPHY_OUTPUT_DIR/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

# ROI manifest defining anatomical labels and ordering
ROI_MANIFEST="$ROI_OUTPUT_DIR/$ATLAS_NAME/roi_manifest.csv"

# Destination for structural connectivity matrices
SC_DIR="$SC_OUTPUT_DIR/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"




# ============================================================
# 4. VALIDATE REQUIRED INPUTS
# ============================================================
# RESPONSIBILITY:
# Confirm that the required inputs are available.

# 1)Tractography directory and 2) ROI manifest
[[ -d "$TRACT_DIR" ]] || { echo "ERROR: Tractography directory not found: $TRACT_DIR" >&2; exit 1; }
[[ -f "$ROI_MANIFEST" ]] || { echo "ERROR: ROI manifest not found: $ROI_MANIFEST" >&2; exit 1; }




# ============================================================
# 5. INITIALIZE STAGE LOGGING
# ============================================================
# RESPONSIBILITY:
# Record the execution of this particular pipeline stage.

# Define the stage-specific log file.
SC_LOG="$RUN_LOG_DIR/SC_construction.log"

# Capture all subsequent output in the stage log while preserving
# the existing pipeline log and Terminal output
exec 1> >(tee -a "$SC_LOG") 2>&1

# Record the stage start time
SC_START_EPOCH=$(date +%s)

# Print the stage information.
echo ""
echo "============================================"
echo "Structural Connectivity Construction"
echo "============================================"
echo "Subject:       $SUBJECT_ID"
echo "Visit:         $VISIT_ID"
echo "Start:         $(date '+%Y-%m-%d %H:%M:%S')"
echo "Input:         $TRACT_DIR"
echo "Output:        $SC_DIR"
echo "============================================"




# ============================================================
# 6. EXECUTE RAW STRUCTURAL CONNECTOME CONSTRUCTION
# ============================================================

echo "Calculating raw directed structural connectivity..."

python3 "$SCRIPTS_ROOT/pipelines/pipeline_AABC2_bedpostx_to_SC/SC_construction/build_raw_SC.py" \
    --tract-dir "$TRACT_DIR" \
    --roi-manifest "$ROI_MANIFEST" \
    --output-dir "$SC_DIR"




# ============================================================
# 7. FINALIZE LOGGING AND REPORT STATUS
# ============================================================

SC_END_EPOCH=$(date +%s)

echo ""
echo "Raw SC construction completed successfully."
echo "End:       $(date '+%Y-%m-%d %H:%M:%S')"
echo "Runtime:   $((SC_END_EPOCH - SC_START_EPOCH)) seconds"
echo "Output:    $SC_DIR"
echo ""

