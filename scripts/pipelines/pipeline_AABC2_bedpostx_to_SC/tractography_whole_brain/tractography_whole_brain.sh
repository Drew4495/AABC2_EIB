
#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# WHOLE-BRAIN PROBABILISTIC TRACTOGRAPHY FOR VISUALIZATION
# ============================================================
# PURPOSE:
# Generate one whole-brain tractogram using existing BedpostX
# estimates and a separate whole-brain Probtrackx run.
#
# INPUTS:
#   - SUBJECT_ID, VISIT_ID, CONFIG_PATH
#   - BedpostX posterior samples
#   - Whole-brain seeding mask
#
# OUTPUTS:
#   - Probtrackx pathway distributions and local directions
#   - whole_brain.trk
#
# NOTES:
#   - Visualization only; not used for SC calculations.
#   - Runs independently of the MASTER.
#   - No anatomical ROI-specific tracking or merging.
# ============================================================




# ============================================================
# 1. READ ARGUMENTS AND CONFIGURATION
# ============================================================

SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"
CONFIG_PATH="${3:?Configuration path required}"

source "$CONFIG_PATH"




# ============================================================
# 2. DEFINE DIRECTORIES AND PARAMETERS
# ============================================================

# Reuse existing BedpostX fiber-orientation estimates.
SAMPLES="$BEDPOSTX_SAMPLES"
TRACK_MASK="$BEDPOSTX_MASK"

# Provisional seed mask: existing FA-thresholded mask.
# TODO: Decide whether to use a dedicated white matter mask.
SEED_MASK="$FA_MASK"

# Keep visualization outputs separate from SC calculations.
OUT_DIR="$SUBJECT_OUTPUT_DIR/tractograms/whole_brain_probtrackx"
PROBTRACKX_DIR="$OUT_DIR/probtrackx"

# Visualization-specific parameters (provisional).
VIZ_NUM_SAMPLES=500
VIZ_SUBSAMPLE=10

mkdir -p "$OUT_DIR"




# ============================================================
# 3. RUN WHOLE-BRAIN PROBTRACKX
# ============================================================
# Seed throughout the selected whole-brain mask.
# Save voxel visitation and average local pathway directions.
# No target classifications or ROI-specific connectivity matrix.

echo "Running whole-brain Probtrackx..."

PROBTRACKX_OPTIONS=(--opd --opathdir)

if [[ "$LOOP_CHECK" == "true" ]]; then
    PROBTRACKX_OPTIONS+=(--loopcheck)
fi

probtrackx2 \
    -x "$SEED_MASK" \
    -s "$SAMPLES" \
    -m "$TRACK_MASK" \
    --dir="$PROBTRACKX_DIR" \
    --forcedir \
    -P "$VIZ_NUM_SAMPLES" \
    -S "$MAX_STEPS" \
    --steplength="$STEP_LENGTH" \
    -c "$CURVATURE_THRESHOLD" \
    --fibthresh="$FIBER_THRESHOLD" \
    --distthresh="$DISTANCE_THRESHOLD" \
    --rseed="$TRACTOGRAPHY_RANDOM_SEED" \
    "${PROBTRACKX_OPTIONS[@]}" \
    -o fdt_paths




# ============================================================
# 4. GENERATE WHOLE-BRAIN TRACTOGRAM
# ============================================================
# Reconstruct representative trajectories from the saved
# Probtrackx orientation field.
# Subsample seed voxels to reduce visualization density.

echo "Generating whole-brain tractogram..."

fsl_streamlines \
    -o "$OUT_DIR/whole_brain" \
    -f trk \
    -ss "$VIZ_SUBSAMPLE" \
    "$PROBTRACKX_DIR"




# ============================================================
# 5. REPORT COMPLETION
# ============================================================

echo ""
echo "Whole-brain tractography complete."
echo "Probtrackx outputs: $PROBTRACKX_DIR"
echo "Tractogram: $OUT_DIR/whole_brain.trk"
