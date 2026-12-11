#!/usr/bin/env bash

# ============================================================
# CONVERT SELECTED ROI TRACTOGRAMS TO 3D MP4 VIDEOS
# ============================================================
# PURPOSE:
# Generate rotating 3D MP4 videos for selected ROI
# tractograms for a given subject and visit.
#
# USAGE:
#   bash convert_selected_roi_tractograms_to_3D_mp4s.sh \
#       SUBJECT_ID VISIT_ID ROI_LABEL [ROI_LABEL ...]
#
# EXAMPLE:
#   bash convert_selected_roi_tractograms_to_3D_mp4s.sh \
#       HCA6000030 V1 10 11 17 24 53
#
# RESPONSIBILITIES:
#   - Accept a list of requested ROI labels.
#   - Skip ROIs with existing nonempty MP4s.
#   - Call render_roi_3D_video.sh for each requested ROI.
#   - Report progress and total runtime.
#
# NOTES:
#   - Processes ROIs sequentially in the requested order.
#   - Does not generate tractograms itself.
#   - Visualization settings are controlled by
#     render_roi_3D_video.sh.
# ============================================================

set -euo pipefail




# ============================================================
# INPUT ARGUMENTS AND CONFIGURATION
# ============================================================

if [[ $# -lt 3 ]]; then
    echo "Usage: bash $0 SUBJECT_ID VISIT_ID ROI_LABEL [ROI_LABEL ...]"
    exit 1
fi

SUBJECT_ID="$1"
VISIT_ID="$2"

# Remove the subject and visit arguments, leaving only ROI labels.
shift 2

ROI_LABELS=("$@")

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
# INITIALIZE BATCH RENDERING
# ============================================================

START_EPOCH=$(date +%s)

TOTAL_ROIS=${#ROI_LABELS[@]}

ROI_COUNTER=0
COMPLETED_ROIS=0
SKIPPED_ROIS=0
FAILED_ROIS=0

FAILED_ROI_LABELS=()

echo "============================================================"
echo "CONVERT SELECTED ROI TRACTOGRAMS TO 3D MP4 VIDEOS"
echo "============================================================"
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "Start time: $(date)"
echo "Tractogram directory: $TRACT_DIR"
echo "Movie directory: $MOVIE_DIR"
echo "Requested ROI labels: ${ROI_LABELS[*]}"
echo "Total requested ROIs: $TOTAL_ROIS"
echo ""




# ============================================================
# RENDER VIDEO FOR EACH REQUESTED ROI
# ============================================================

for ROI_LABEL in "${ROI_LABELS[@]}"; do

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

done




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
echo "Total requested ROIs: $TOTAL_ROIS"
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