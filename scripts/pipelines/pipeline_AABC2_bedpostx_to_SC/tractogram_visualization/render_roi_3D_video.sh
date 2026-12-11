#!/usr/bin/env bash

# ============================================================
# RENDER 3D MP4 VIDEO FOR ONE ROI TRACTOGRAM
# ============================================================
# PURPOSE:
# Generate a rotating 3D MP4 video for one ROI tractogram.
#
# USAGE:
#   bash render_roi_3D_video.sh SUBJECT_ID VISIT_ID ROI_LABEL
#
# RESPONSIBILITIES:
#   - Define visualization parameters.
#   - Call the Python frame renderer.
#   - Encode PNG frames into an MP4 using FFmpeg.
#   - Remove temporary frames.
#   - Record rendering progress and runtime.
#
# OUTPUT:
#   - MP4 video saved locally under figures_movies.
# ============================================================

set -euo pipefail




# ============================================================
# INPUT ARGUMENTS AND CONFIGURATION
# ============================================================

if [[ $# -ne 3 ]]; then
    echo "Usage: bash $0 SUBJECT_ID VISIT_ID ROI_LABEL"
    exit 1
fi

SUBJECT_ID="$1"
VISIT_ID="$2"
ROI_LABEL="$3"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPTS_ROOT")"

CONFIG_PATH="${CONFIG_PATH:-$SCRIPTS_ROOT/config/config_common.sh}"

source "$CONFIG_PATH"

FSLDIR="${FSLDIR:-$HOME/fsl}"




# ============================================================
# VISUALIZATION PARAMETERS
# ============================================================

# Background image
B0_INDEX=0
B0_ALPHA=75

# Camera and image settings
ZOOM=105
PITCH=15
IMAGE_SIZE=900

# Video settings
FPS=12
DURATION_SEC=6
FRAME_COUNT=$((FPS * DURATION_SEC))

# FFmpeg compression quality
CRF=18




# ============================================================
# INPUT PATHS
# ============================================================

TRACT_DIR="$TRACTOGRAPHY_OUTPUT_DIR/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

TRACTOGRAM="$TRACT_DIR/ROI_${ROI_LABEL}/ROI_${ROI_LABEL}_streamlines.trk"

RENDERER="$SCRIPT_DIR/render_roi_3D_frames.py"




# ============================================================
# LOCAL OUTPUT PATHS
# ============================================================

MOVIE_DIR="$PROJECT_ROOT/figures_movies/$SUBJECT_ID/$VISIT_ID/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

LOG_DIR="$MOVIE_DIR/logs"

VIDEO_PATH="$MOVIE_DIR/ROI_${ROI_LABEL}_3D.mp4"
LOG_PATH="$LOG_DIR/ROI_${ROI_LABEL}_3D.log"

mkdir -p "$MOVIE_DIR" "$LOG_DIR"




# ============================================================
# BASIC INPUT CHECKS
# ============================================================

[[ -f "$DWI_DATA" ]] || { echo "ERROR: DWI image not found: $DWI_DATA"; exit 1; }

[[ -f "$TRACTOGRAM" ]] || { echo "ERROR: Tractogram not found: $TRACTOGRAM"; exit 1; }




# ============================================================
# LOGGING
# ============================================================

exec > >(tee "$LOG_PATH") 2>&1

START_EPOCH=$(date +%s)

echo "============================================================"
echo "RENDER ROI ${ROI_LABEL} 3D VIDEO"
echo "============================================================"
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "ROI: $ROI_LABEL"
echo "Start time: $(date)"
echo "Tractogram: $TRACTOGRAM"
echo "Video output: $VIDEO_PATH"
echo ""




# ============================================================
# TEMPORARY FRAME DIRECTORY
# ============================================================

FRAME_DIR=$(mktemp -d "$MOVIE_DIR/ROI_${ROI_LABEL}_frames.XXXXXX")

# Remove temporary frames when the script exits,
# including when rendering or encoding fails.
trap 'rm -rf "$FRAME_DIR"' EXIT




# ============================================================
# RENDER ROTATING PNG FRAMES
# ============================================================

echo "------------------------------------------------------------"
echo "Rendering $FRAME_COUNT PNG frames"
echo "------------------------------------------------------------"

time "$FSLDIR/bin/fslpython" "$RENDERER" \
    --dwi-image "$DWI_DATA" \
    --b0-index "$B0_INDEX" \
    --tractogram "$TRACTOGRAM" \
    --frame-dir "$FRAME_DIR" \
    --frame-count "$FRAME_COUNT" \
    --image-size "$IMAGE_SIZE" \
    --zoom "$ZOOM" \
    --pitch "$PITCH" \
    --b0-alpha "$B0_ALPHA"




# ============================================================
# ENCODE MP4 VIDEO
# ============================================================

echo ""
echo "------------------------------------------------------------"
echo "Encoding MP4 video"
echo "------------------------------------------------------------"

# Encode into the temporary directory first so an incomplete
# encoding does not leave a partial MP4 in the output directory.

time ffmpeg \
    -nostdin \
    -y \
    -framerate "$FPS" \
    -start_number 0 \
    -i "$FRAME_DIR/frame_%04d.png" \
    -frames:v "$FRAME_COUNT" \
    -c:v libx264 \
    -crf "$CRF" \
    -pix_fmt yuv420p \
    -movflags +faststart \
    "$FRAME_DIR/ROI_${ROI_LABEL}_3D.mp4"

mv -f "$FRAME_DIR/ROI_${ROI_LABEL}_3D.mp4" "$VIDEO_PATH"




# ============================================================
# COMPLETION SUMMARY
# ============================================================

END_EPOCH=$(date +%s)
RUNTIME_SEC=$((END_EPOCH - START_EPOCH))

echo ""
echo "============================================================"
echo "COMPLETED ROI ${ROI_LABEL} 3D VIDEO"
echo "============================================================"
echo "End time: $(date)"
echo "Total runtime: ${RUNTIME_SEC} seconds"
echo "Video: $VIDEO_PATH"
echo "Log: $LOG_PATH"