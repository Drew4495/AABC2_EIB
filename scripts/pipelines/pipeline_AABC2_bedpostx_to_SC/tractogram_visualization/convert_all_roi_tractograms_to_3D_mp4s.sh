#!/usr/bin/env bash

# ============================================================
# CONVERT ALL ROI TRACTOGRAMS TO 3D MP4 VIDEOS
# ============================================================
# PURPOSE:
# Generate rotating 3D MP4 videos for all existing ROI
# tractograms for a given subject and visit.
#
# USAGE:
#   bash convert_all_roi_tractograms_to_3D_mp4s.sh SUBJECT_ID VISIT_ID
#
# RESPONSIBILITIES:
#   - Discover existing ROI tractograms.
#   - Call render_roi_3D_video.sh for each ROI.
#   - Report progress and total runtime.
#
# NOTES:
#   - Processes ROIs sequentially in numerical order.
#   - Does not generate tractograms itself.
#   - Visualization settings are controlled by
#     render_roi_3D_video.sh.
# ============================================================

set -euo pipefail




# ============================================================
# INPUT ARGUMENTS AND CONFIGURATION
# ============================================================

if [[ $# -ne 2 ]]; then
    echo "Usage: bash $0 SUBJECT_ID VISIT_ID"
    exit 1
fi

SUBJECT_ID="$1"
VISIT_ID="$2"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPTS_ROOT")"

CONFIG_PATH="${CONFIG_PATH:-$SCRIPTS_ROOT/config/config_common.sh}"

source "$CONFIG_PATH"

export CONFIG_PATH




# ============================================================
# INPUT AND OUTPUT PATHS
# ============================================================

TRACT_DIR="$TRACTOGRAPHY_OUTPUT_DIR/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

MOVIE_DIR="$PROJECT_ROOT/figures_movies/$SUBJECT_ID/$VISIT_ID/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

VIDEO_SCRIPT="$SCRIPT_DIR/render_roi_3D_video.sh"




# ============================================================
# DISCOVER AVAILABLE ROI TRACTOGRAMS
# ============================================================

shopt -s nullglob

TRACTOGRAMS=("$TRACT_DIR"/ROI_*/ROI_*_streamlines.trk)

TOTAL_ROIS=${#TRACTOGRAMS[@]}

if [[ "$TOTAL_ROIS" -eq 0 ]]; then
    echo "ERROR: No ROI tractograms found in:"
    echo "$TRACT_DIR"
    exit 1
fi

ROI_LABELS=()

for TRACTOGRAM in "${TRACTOGRAMS[@]}"; do

    ROI_NAME="$(basename "$(dirname "$TRACTOGRAM")")"
    ROI_LABEL="${ROI_NAME#ROI_}"

    ROI_LABELS+=("$ROI_LABEL")

done




# ============================================================
# INITIALIZE BATCH RENDERING
# ============================================================

START_EPOCH=$(date +%s)

ROI_COUNTER=0
COMPLETED_ROIS=0
SKIPPED_ROIS=0
FAILED_ROIS=0

FAILED_ROI_LABELS=()

echo "============================================================"
echo "CONVERT ALL ROI TRACTOGRAMS TO 3D MP4 VIDEOS"
echo "============================================================"
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "Start time: $(date)"
echo "Tractogram directory: $TRACT_DIR"
echo "Movie directory: $MOVIE_DIR"
echo "Total ROI tractograms: $TOTAL_ROIS"
echo ""




# ============================================================
# RENDER VIDEO FOR EACH ROI
# ============================================================

while IFS= read -r ROI_LABEL; do

    ROI_COUNTER=$((ROI_COUNTER + 1))

    # Skip ROIs with an existing nonempty MP4.
    VIDEO_PATH="$MOVIE_DIR/ROI_${ROI_LABEL}_3D.mp4"

    if [[ -s "$VIDEO_PATH" ]]; then
        SKIPPED_ROIS=$((SKIPPED_ROIS + 1))

        echo "SKIPPING ROI $ROI_LABEL ($ROI_COUNTER/$TOTAL_ROIS): MP4 already exists"
        continue
    fi

    echo ""
    echo "============================================================"
    echo "PROCESSING ROI $ROI_LABEL ($ROI_COUNTER/$TOTAL_ROIS)"
    echo "============================================================"

    if bash "$VIDEO_SCRIPT" \
        "$SUBJECT_ID" \
        "$VISIT_ID" \
        "$ROI_LABEL" < /dev/null; then

        COMPLETED_ROIS=$((COMPLETED_ROIS + 1))

    else

        FAILED_ROIS=$((FAILED_ROIS + 1))
        FAILED_ROI_LABELS+=("$ROI_LABEL")

        echo "ERROR: Video generation failed for ROI $ROI_LABEL"

    fi

done < <(printf '%s\n' "${ROI_LABELS[@]}" | sort -n)




# ============================================================
# FINAL SUMMARY
# ============================================================

END_EPOCH=$(date +%s)
RUNTIME_SEC=$((END_EPOCH - START_EPOCH))

echo ""
echo "============================================================"
echo "ROI VIDEO GENERATION SUMMARY"
echo "============================================================"
echo "End time: $(date)"
echo "Total ROI tractograms: $TOTAL_ROIS"
echo "Newly generated: $COMPLETED_ROIS"
echo "Skipped (existing MP4s): $SKIPPED_ROIS"
echo "Failed: $FAILED_ROIS"
echo "Total runtime: ${RUNTIME_SEC} seconds"
echo "Total runtime: $((RUNTIME_SEC / 60)) minutes"
echo "Movie directory: $MOVIE_DIR"

if [[ "$FAILED_ROIS" -gt 0 ]]; then
    echo "Failed ROI labels: ${FAILED_ROI_LABELS[*]}"
    exit 1
fi