#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# GENERATE TRACTOGRAMS FOR ALL ROIs
# ============================================================
# PURPOSE:
# Reconstruct visualizable .trk files from existing Probtrackx
# outputs for every ROI in the selected tractography directory.
#
# INPUTS:
#   - Existing fdt_paths.nii.gz
#   - Existing fdt_paths_localdir.nii.gz
#
# OUTPUTS:
#   - ROI_*/streamlines.trk
#
# NOTES:
#   - Does not rerun Probtrackx.
#   - Skips existing nonempty tractograms.
#   - Independent of the MASTER pipeline.
# ============================================================




# ============================================================
# 1. LOAD ARGUMENTS AND CONFIGURATION
# ============================================================

SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

source "$SCRIPTS_ROOT/config/config_common.sh"




# ============================================================
# 2. DEFINE INPUTS AND PARAMETERS
# ============================================================

TRACT_DIR="$TRACTOGRAPHY_OUTPUT_DIR/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

# Use every eligible seed voxel for reconstruction.
SEED_SUBSAMPLE=1

[[ -d "$TRACT_DIR" ]] || {
    echo "ERROR: Tractography directory not found: $TRACT_DIR"
    exit 1
}




# ============================================================
# 3. GENERATE TRACTOGRAM FOR EACH ROI
# ============================================================

CREATED=0
SKIPPED=0

for ROI_DIR in "$TRACT_DIR"/ROI_*; do

    [[ -d "$ROI_DIR" ]] || continue

    ROI_NAME="$(basename "$ROI_DIR")"
    TRACTOGRAM="$ROI_DIR/${ROI_NAME}_streamlines.trk"

    # Reuse an existing tractogram.
    if [[ -s "$TRACTOGRAM" ]]; then
        echo "SKIP: $ROI_NAME"
        ((SKIPPED+=1))
        continue
    fi

    # Check that the required Probtrackx outputs exist.
    for FILE in fdt_paths.nii.gz fdt_paths_localdir.nii.gz; do
        [[ -s "$ROI_DIR/$FILE" ]] || {
            echo "ERROR: Missing $FILE in $ROI_NAME"
            exit 1
        }
    done

    echo "Generating tractogram: $ROI_NAME"

    fsl_streamlines \
        -o "$ROI_DIR/${ROI_NAME}_streamlines" \
        -f trk \
        -ss "$SEED_SUBSAMPLE" \
        "$ROI_DIR"

    ((CREATED+=1))

done




# ============================================================
# 4. REPORT COMPLETION
# ============================================================

echo ""
echo "===== ROI Tractogram Summary ====="
echo "Generated: $CREATED"
echo "Reused:    $SKIPPED"
echo "Total:     $((CREATED + SKIPPED))"
echo "Directory: $TRACT_DIR"
