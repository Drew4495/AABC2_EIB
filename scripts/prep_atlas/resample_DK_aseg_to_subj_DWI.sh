#!/usr/bin/env bash
set -euo pipefail

# ==============================
# Prepare DK + aseg Anatomical Atlas
# ==============================
# Purpose:
# Resample the DK + aseg anatomical atlas into
# the subject's diffusion space, verify atlas
# integrity, generate individual anatomical ROI
# masks, and verify the generated masks.




# ------------------------------
# Set variables, directories, and load configuration
# ------------------------------
SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Use the 3rd argument as the configuration file path, or default to config_common.sh
CONFIG_PATH="${3:-$SCRIPTS_ROOT/config/config_common.sh}"

source "$CONFIG_PATH"

# Read the execution mode passed by the master script.
# If run independently, use the atlas mode defined in the configuration.
STAGE_MODE="${PIPELINE_STAGE_MODE:-${ATLAS_PREP_MODE:-AUTO}}"

case "$STAGE_MODE" in
    SKIP|AUTO|FORCE) ;;
    *) echo "ERROR: Invalid atlas preparation mode: $STAGE_MODE" >&2; exit 1 ;;
esac

# Define atlas and ROI output paths
ATLAS_DIR="$ATLAS_OUTPUT_DIR/DK_ASEG"
ATLAS_DWI="$ATLAS_DIR/DK_ASEG_in_DWI.nii.gz"

ROI_DIR="$ROI_OUTPUT_DIR/DK_ASEG"




# ------------------------------
# Initialize stage logging
# ------------------------------
# When called by the master, save all atlas preparation output to a
# separate stage log while also forwarding it to the pipeline log.
# When run independently, output is displayed in the terminal.

if [[ -n "${RUN_LOG_DIR:-}" ]]; then
    mkdir -p "$RUN_LOG_DIR"
    exec > >(tee -a "$RUN_LOG_DIR/atlas_preparation.log") 2>&1
fi

echo "===== DK + aseg atlas preparation ====="
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "Execution mode: $STAGE_MODE"
echo "Original atlas: $ATLAS_DK_ASEG"
echo "Diffusion reference: $BEDPOSTX_MASK"
echo "Resampled atlas: $ATLAS_DWI"
echo "ROI directory: $ROI_DIR"




# ------------------------------
# Check stage execution mode
# ------------------------------
# The master script normally decides whether to run or reuse atlas outputs.
# This child script processes the atlas whenever it is invoked in AUTO or FORCE.
# FORCE overwrites the expected outputs; it does not delete other files.

if [[ "$STAGE_MODE" == "SKIP" ]]; then
    echo "Action: SKIP | Reason: Atlas preparation disabled."
    exit 0
fi

echo "Action: RUN | Reason: Atlas preparation requested ($STAGE_MODE)."




# ------------------------------
# Verify required inputs
# ------------------------------
for file in "$ATLAS_DK_ASEG" "$BEDPOSTX_MASK"; do
    if [[ ! -s "$file" ]]; then
        echo "ERROR: Required input missing or empty: $file" >&2
        exit 1
    fi
done

mkdir -p "$ATLAS_DIR" "$ROI_DIR"

echo "PASS: Required atlas preparation inputs found."




# ------------------------------
# Resample atlas into diffusion space
# ------------------------------
echo ""
echo "===== Resampling anatomical atlas ====="

flirt \
    -in "$ATLAS_DK_ASEG" \
    -ref "$BEDPOSTX_MASK" \
    -out "$ATLAS_DWI" \
    -applyxfm \
    -usesqform \
    -interp nearestneighbour

if [[ ! -s "$ATLAS_DWI" ]]; then
    echo "ERROR: Resampled atlas not generated." >&2
    exit 1
fi

echo "PASS: Anatomical atlas resampled."




# ------------------------------
# Verify atlas label integrity
# ------------------------------
echo ""
echo "===== Checking atlas label integrity ====="

python3 -u "$SCRIPT_DIR/check_atlas_labels.py" \
    "$ATLAS_DK_ASEG" \
    "$ATLAS_DWI"

echo "PASS: Atlas label integrity verified."




# ------------------------------
# Check anatomical ROI coverage
# ------------------------------
echo ""
echo "===== Checking anatomical ROI coverage ====="

python3 -u "$SCRIPT_DIR/check_roi_coverage.py" \
    "$ATLAS_DWI" \
    "$BEDPOSTX_MASK"

echo "PASS: Anatomical ROI coverage assessment completed."




# ------------------------------
# Generate individual anatomical ROI masks
# ------------------------------
echo ""
echo "===== Generating anatomical ROI masks ====="

python3 -u "$SCRIPT_DIR/create_DK_aseg_anatomical_roi_masks.py" \
    "$ATLAS_DWI" \
    "$ROI_DIR"

if [[ ! -s "$ROI_DIR/roi_manifest.csv" ]]; then
    echo "ERROR: Anatomical ROI manifest was not generated." >&2
    exit 1
fi

echo "PASS: Anatomical ROI masks and manifest generated."




# ------------------------------
# Verify anatomical ROI masks
# ------------------------------
echo ""
echo "===== Verifying anatomical ROI masks ====="

python3 -u "$SCRIPT_DIR/verify_anatomical_roi_masks_DK_aseg.py" \
    "$ATLAS_DWI" \
    "$ROI_DIR"

echo "PASS: Anatomical ROI masks verified."




# ------------------------------
# Completion
# ------------------------------
echo ""
echo "PASS: Anatomical atlas preparation completed."
echo "Resampled atlas: $ATLAS_DWI"
echo "Anatomical ROI masks: $ROI_DIR"
echo "ROI manifest: $ROI_DIR/roi_manifest.csv"

