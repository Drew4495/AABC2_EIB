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

# Define atlas and ROI output paths
ATLAS_DIR="$ATLAS_OUTPUT_DIR/DK_ASEG"
ATLAS_DWI="$ATLAS_DIR/DK_ASEG_in_DWI.nii.gz"

ROI_DIR="$ROI_OUTPUT_DIR/DK_ASEG"

mkdir -p "$ATLAS_DIR" "$ROI_DIR"


# ------------------------------
# Verify required inputs
# ------------------------------
for file in "$ATLAS_DK_ASEG" "$BEDPOSTX_MASK"; do
    if [[ ! -f "$file" ]]; then
        echo "ERROR: Required input not found: $file" >&2
        exit 1
    fi
done

echo "===== DK + aseg atlas preparation ====="
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "Original atlas: $ATLAS_DK_ASEG"
echo "Diffusion reference: $BEDPOSTX_MASK"
echo "Resampled atlas: $ATLAS_DWI"
echo "ROI directory: $ROI_DIR"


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


# ------------------------------
# Check anatomical ROI coverage
# ------------------------------
echo ""
echo "===== Checking anatomical ROI coverage ====="

python3 -u "$SCRIPT_DIR/check_roi_coverage.py" \
    "$ATLAS_DWI" \
    "$BEDPOSTX_MASK"


# ------------------------------
# Generate individual anatomical ROI masks
# ------------------------------
echo ""
echo "===== Generating anatomical ROI masks ====="

python3 -u "$SCRIPT_DIR/create_DK_aseg_anatomical_roi_masks.py" \
    "$ATLAS_DWI" \
    "$ROI_DIR"


# ------------------------------
# Verify anatomical ROI masks
# ------------------------------
echo ""
echo "===== Verifying anatomical ROI masks ====="

python3 -u "$SCRIPT_DIR/verify_anatomical_roi_masks_DK_aseg.py" \
    "$ATLAS_DWI" \
    "$ROI_DIR"


# ------------------------------
# Completion
# ------------------------------
echo ""
echo "PASS: Anatomical atlas preparation completed."
echo "Resampled atlas: $ATLAS_DWI"
echo "Anatomical ROI masks: $ROI_DIR"
echo "ROI manifest: $ROI_DIR/roi_manifest.csv"
