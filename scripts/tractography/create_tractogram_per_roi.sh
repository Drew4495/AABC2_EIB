#!/usr/bin/env bash
set -euo pipefail

# ==============================
# Generate Streamline Tractogram
# ==============================
# Purpose:
# Generate a visualizable streamline tractogram from
# existing ProbtrackX pathway distribution outputs.


# ------------------------------
# Set variables, directories, and load configuration
# ------------------------------
# Set subject, visit, and seed ROI
SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"
SEED_LABEL="${3:?Seed ROI label required}"

# Identify script directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Load shared configuration
source "$SCRIPTS_ROOT/config/config_common.sh"

# Define input and output directories
SEED_OUTPUT_DIR="$OUTPUT_ROOT/$SUBJECT_ID/$VISIT_ID/tractography/DK_ASEG/ROI_${SEED_LABEL}"
i


# ------------------------------
# Verify required tractogram inputs
# ------------------------------
# Check required ProbtrackX outputs
for filename in fdt_paths.nii.gz fdt_paths_localdir.nii.gz; do
    if [[ ! -f "$SEED_OUTPUT_DIR/$filename" ]]; then
        echo "ERROR: Missing required file: $SEED_OUTPUT_DIR/$filename"
        exit 1
    fi
done

# Check fsl_streamlines is available
if ! command -v fsl_streamlines >/dev/null 2>&1; then
    echo "ERROR: fsl_streamlines not found in PATH."
    exit 1
fi


# ------------------------------
# Generate streamline tractogram
# ------------------------------
echo ""
echo "===== Generating tractogram for ROI $SEED_LABEL ====="

fsl_streamlines \
    -o "$SEED_OUTPUT_DIR/streamlines" \
    -f trk \
    "$SEED_OUTPUT_DIR"


# ------------------------------
# Verify tractogram output
# ------------------------------
if [[ ! -s "$SEED_OUTPUT_DIR/streamlines.trk" ]]; then
    echo "ERROR: Tractogram missing or empty."
    exit 1
fi

echo "PASS: Tractogram generated for ROI $SEED_LABEL."
echo "Output: $SEED_OUTPUT_DIR/streamlines.trk"
