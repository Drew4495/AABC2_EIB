#!/usr/bin/env bash

# ==============================
# Shared Probtrackx Configuration
# ==============================
# Derive tracking inputs, output locations, and recorded parameters.
# Source only after config_common.sh has been loaded.
# This script never decides execution or modifies outputs.


# ------------------------------
# Define anatomical and FA-restricted inputs
# ------------------------------
ROI_DIR="$ROI_OUTPUT_DIR/DK_ASEG"
ROI_MANIFEST="$ROI_DIR/roi_manifest.csv"

FA_THRESHOLD_TAG="$(python3 -c 'import sys; import numpy as np; print(np.format_float_positional(float(sys.argv[1]), trim="-").replace(".", "p"))' "$FA_THRESHOLD")"

FA_MASK_DIR="$TRACTOGRAPHY_MASK_OUTPUT_DIR/DK_ASEG/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}_FA_ge_${FA_THRESHOLD_TAG}"
FA_ROI_DIR="$FA_MASK_DIR/roi_masks"
FA_TRACK_MASK="$FA_MASK_DIR/tracking_mask.nii.gz"


# ------------------------------
# Select seed, target, and tracking masks
# ------------------------------
case "$FA_RESTRICTION" in
    baseline)
        SEED_DIR="$ROI_DIR"
        TARGET_DIR="$ROI_DIR"
        SEED_PREFIX="ROI_"
        TARGET_PREFIX="ROI_"
        TRACK_MASK="$BEDPOSTX_MASK"
        ;;
    FA_seed)
        SEED_DIR="$FA_ROI_DIR"
        TARGET_DIR="$ROI_DIR"
        SEED_PREFIX="FA_ROI_"
        TARGET_PREFIX="ROI_"
        TRACK_MASK="$BEDPOSTX_MASK"
        ;;
    FA_target)
        SEED_DIR="$ROI_DIR"
        TARGET_DIR="$FA_ROI_DIR"
        SEED_PREFIX="ROI_"
        TARGET_PREFIX="FA_ROI_"
        TRACK_MASK="$BEDPOSTX_MASK"
        ;;
    FA_seed_target)
        SEED_DIR="$FA_ROI_DIR"
        TARGET_DIR="$FA_ROI_DIR"
        SEED_PREFIX="FA_ROI_"
        TARGET_PREFIX="FA_ROI_"
        TRACK_MASK="$BEDPOSTX_MASK"
        ;;
    FA_full)
        SEED_DIR="$FA_ROI_DIR"
        TARGET_DIR="$FA_ROI_DIR"
        SEED_PREFIX="FA_ROI_"
        TARGET_PREFIX="FA_ROI_"
        TRACK_MASK="$FA_TRACK_MASK"
        ;;
    *)
        echo "ERROR: Unknown FA_RESTRICTION: $FA_RESTRICTION" >&2
        exit 1
        ;;
esac

case "$DISTANCE_WEIGHTING" in
    unweighted|distance_weighted) ;;
    *)
        echo "ERROR: Unknown DISTANCE_WEIGHTING: $DISTANCE_WEIGHTING" >&2
        exit 1
        ;;
esac

TRACT_OUTPUT_DIR="$TRACTOGRAPHY_OUTPUT_DIR/DK_ASEG/$FA_RESTRICTION/$DISTANCE_WEIGHTING"
TARGET_LIST="$TRACT_OUTPUT_DIR/targets.txt"


# ------------------------------
# Record parameters that define the tracking run
# ------------------------------
# Preserve the existing run_settings.txt format for compatibility.
# Changes to input-file contents at unchanged paths will be handled
# by the pipeline's later dependency-tracking implementation.
RUN_SETTINGS="$(printf '%s\n' \
    "subject=$SUBJECT_ID" "visit=$VISIT_ID" \
    "fa_restriction=$FA_RESTRICTION" "fa_threshold=$FA_THRESHOLD" \
    "distance_weighting=$DISTANCE_WEIGHTING" \
    "seed_dir=$SEED_DIR" "target_dir=$TARGET_DIR" \
    "track_mask=$TRACK_MASK" "bedpostx_samples=$BEDPOSTX_SAMPLES" \
    "num_samples=$NUM_SAMPLES" "max_steps=$MAX_STEPS" \
    "step_length=$STEP_LENGTH" "curvature_threshold=$CURVATURE_THRESHOLD" \
    "fiber_threshold=$FIBER_THRESHOLD" "loop_check=$LOOP_CHECK" \
    "distance_threshold=$DISTANCE_THRESHOLD" \
    "random_seed=$TRACTOGRAPHY_RANDOM_SEED" \
    "save_local_directions=true")"


# ------------------------------
# Read ordered ROI labels and construct mask paths
# ------------------------------
load_probtrackx_rois() {
    ROI_LABELS=()
    SEED_MASKS=()
    TARGET_MASKS=()

    local label hemi region filename n_voxels
    local seen_labels=" "

    if [[ ! -s "$ROI_MANIFEST" ]]; then
        echo "ERROR: Missing ROI manifest: $ROI_MANIFEST" >&2
        return 1
    fi

    while IFS=, read -r label hemi region filename n_voxels; do
        [[ "$label" == "label_id" || -z "$label" ]] && continue

        if [[ ! "$label" =~ ^[0-9]+$ ||
              "$filename" != "ROI_${label}.nii.gz" ||
              "$seen_labels" == *" $label "* ]]; then

            echo "ERROR: Invalid or duplicate ROI entry: $label / $filename" >&2
            return 1
        fi

        seen_labels+="$label "
        ROI_LABELS+=("$label")
        SEED_MASKS+=("$SEED_DIR/${SEED_PREFIX}${label}.nii.gz")
        TARGET_MASKS+=("$TARGET_DIR/${TARGET_PREFIX}${label}.nii.gz")

    done < "$ROI_MANIFEST"

    if (( ${#ROI_LABELS[@]} != 82 )); then
        echo "ERROR: Expected 82 ROIs; found ${#ROI_LABELS[@]}." >&2
        return 1
    fi
}


# ------------------------------
# Verify completed seed output files
# ------------------------------
complete_seed_outputs() {
    local seed_dir="$1"
    local target_label target_file count

    [[ -s "$seed_dir/COMPLETE" &&
       -s "$seed_dir/fdt_paths.nii.gz" &&
       -s "$seed_dir/fdt_paths_localdir.nii.gz" &&
       -s "$seed_dir/waytotal" ]] || return 1

    for target_label in "${ROI_LABELS[@]}"; do
        target_file="$seed_dir/seeds_to_${TARGET_PREFIX}${target_label}.nii.gz"
        [[ -s "$target_file" ]] || return 1
    done

    count="$(find "$seed_dir" -maxdepth 1 -type f \
        -name 'seeds_to_*.nii.gz' | wc -l | tr -d '[:space:]')"

    (( count == ${#ROI_LABELS[@]} ))
}
