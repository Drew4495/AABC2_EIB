#!/usr/bin/env bash
set -euo pipefail


# ==============================
# Run ProbtrackX Using BedpostX Samples
# ==============================
# Purpose:
# Perform whole-brain probabilistic tractography using previously
# estimated BedpostX fiber-orientation distributions.
# Run each DK + aseg ROI as a seed against all atlas ROIs as targets.
# TODO: Generalize atlas paths and ROI counts after DK + aseg validation.



# ------------------------------
# Set variables, directories, and load configuration
# ------------------------------
# Set subject, visit, and configuration file
SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"
CONFIG_PATH="${3:?Configuration file path required}"

# Identify script directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Load shared configuration file
if [[ ! -r "$CONFIG_PATH" ]]; then
    echo "ERROR: Configuration file not found or unreadable: $CONFIG_PATH" >&2
    exit 1
fi
source "$CONFIG_PATH"

# Define anatomical and FA-restricted tractography inputs
ROI_DIR="$ROI_OUTPUT_DIR/DK_ASEG"
ROI_MANIFEST="$ROI_DIR/roi_manifest.csv"

FA_THRESHOLD_TAG="$(python3 -c 'import sys; import numpy as np; print(np.format_float_positional(float(sys.argv[1]), trim="-").replace(".", "p"))' "$FA_THRESHOLD")"
FA_MASK_DIR="$TRACTOGRAPHY_MASK_OUTPUT_DIR/DK_ASEG/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}_FA_ge_${FA_THRESHOLD_TAG}"
FA_ROI_DIR="$FA_MASK_DIR/roi_masks"
FA_TRACK_MASK="$FA_MASK_DIR/tracking_mask.nii.gz"

# Select the seed masks, classification targets, and tracking domain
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

# Define tractography output directory
TRACT_OUTPUT_DIR="$TRACTOGRAPHY_OUTPUT_DIR/DK_ASEG/$FA_RESTRICTION/$DISTANCE_WEIGHTING"
TARGET_LIST="$TRACT_OUTPUT_DIR/targets.txt"



# ------------------------------
# Verify required tractography inputs (file existence and software availability)
# ------------------------------
# Check ROI manifest and tracking mask
for input in "$ROI_MANIFEST" "$TRACK_MASK"; do
    if [[ ! -s "$input" ]]; then
        echo "ERROR: Required tractography input not found: $input" >&2
        exit 1
    fi
done

# Check if BedpostX samples exist for 3 different fiber populations
for fiber in 1 2 3; do
    for parameter in th ph f; do
        sample_file="${BEDPOSTX_SAMPLES}_${parameter}${fiber}samples.nii.gz"

        if [[ ! -s "$sample_file" ]]; then
            echo "ERROR: BedpostX sample not found: $sample_file" >&2
            exit 1
        fi
    done
done

# Check if ProbtrackX is available in the PATH
if ! command -v probtrackx2 >/dev/null 2>&1; then
    echo "ERROR: probtrackx2 not found in PATH." >&2
    exit 1
fi

# Validate configuration choices
case "$DISTANCE_WEIGHTING" in
    unweighted|distance_weighted) ;;
    *)
        echo "ERROR: Unknown DISTANCE_WEIGHTING: $DISTANCE_WEIGHTING" >&2
        exit 1
        ;;
esac

for setting in "$LOOP_CHECK" "$CREATE_TRACTOGRAM"; do
    if [[ "$setting" != "true" && "$setting" != "false" ]]; then
        echo "ERROR: Boolean settings must be true or false." >&2
        exit 1
    fi
done

if [[ "$CREATE_TRACTOGRAM" == "true" ]]; then
    echo "ERROR: Tractogram conversion helper has not yet been checked for the new per-condition output layout. Set CREATE_TRACTOGRAM=false for now." >&2
    exit 1
fi


# Read the anatomical ROI manifest and construct matching seed/target lists.
ROI_LABELS=()
SEED_MASKS=()
TARGET_MASKS=()

# Read each CSV row, splitting its columns at commas.
while IFS=, read -r label hemisphere region_type filename n_voxels; do

    # Skip the CSV header and empty rows.
    [[ "$label" == "label_id" || -z "$label" ]] && continue

    # Verify that the ROI label is numeric and matches its filename.
    if [[ ! "$label" =~ ^[0-9]+$ || "$filename" != "ROI_${label}.nii.gz" ]]; then
        echo "ERROR: Unexpected ROI manifest entry: $label / $filename" >&2
        exit 1
    fi

    # Construct seed and target filenames using the selected FA restriction.
    seed_mask="$SEED_DIR/${SEED_PREFIX}${label}.nii.gz"
    target_mask="$TARGET_DIR/${TARGET_PREFIX}${label}.nii.gz"

    # Stop if either required ROI mask is missing or empty.
    if [[ ! -s "$seed_mask" || ! -s "$target_mask" ]]; then
        echo "ERROR: Missing seed or target mask for ROI $label" >&2
        exit 1
    fi

    # Store each ROI label and its corresponding seed/target masks.
    ROI_LABELS+=("$label")
    SEED_MASKS+=("$seed_mask")
    TARGET_MASKS+=("$target_mask")

done < "$ROI_MANIFEST"
# The '<' redirects roi_manifest.csv into the loop; read processes one row at a time.


if (( ${#ROI_LABELS[@]} != 82 )); then
    echo "ERROR: Expected 82 DK + aseg ROIs; found ${#ROI_LABELS[@]}." >&2
    exit 1
fi

# Print summary of verified inputs
echo "===== ProbtrackX input verification ====="
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "FA restriction: $FA_RESTRICTION"
echo "Seed directory: $SEED_DIR"
echo "Target directory: $TARGET_DIR"
echo "Number of seed ROIs: ${#ROI_LABELS[@]}"
echo "Number of target ROIs: ${#TARGET_MASKS[@]}"
echo "BedpostX samples: $BEDPOSTX_SAMPLES"
echo "Tracking mask: $TRACK_MASK"
echo "Output directory: $TRACT_OUTPUT_DIR"
echo "PASS: Required tractography inputs exist."



# ------------------------------
# Display ProbtrackX parameters sourced from configuration file
# ------------------------------
echo ""
echo "===== ProbtrackX tracking parameters ====="
echo "Samples per seed voxel: $NUM_SAMPLES"
echo "Maximum steps per pathway: $MAX_STEPS"
echo "Step length (mm): $STEP_LENGTH"
echo "Curvature threshold: $CURVATURE_THRESHOLD"
echo "Fiber fraction threshold: $FIBER_THRESHOLD"
echo "Loop checking: $LOOP_CHECK"
echo "Distance weighting: $DISTANCE_WEIGHTING"
echo "Distance threshold (mm): $DISTANCE_THRESHOLD"
echo "Base random seed: $TRACTOGRAPHY_RANDOM_SEED"




# ------------------------------
# Run ProbtrackX for every seed ROI
# ------------------------------

# Record all relevant settings so repeated runs can be checked for consistency.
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

# Reuse an existing output directory only if its recorded settings match.
# Otherwise, create the directory and save the current settings.
if [[ -e "$TRACT_OUTPUT_DIR" ]]; then

    if [[ ! -f "$TRACT_OUTPUT_DIR/run_settings.txt" ||
          "$(cat "$TRACT_OUTPUT_DIR/run_settings.txt")" != "$RUN_SETTINGS" ]]; then

        echo "ERROR: Existing tractography output directory uses different or unknown settings: $TRACT_OUTPUT_DIR" >&2
        exit 1
    fi

else

    mkdir -p "$TRACT_OUTPUT_DIR"
    printf '%s\n' "$RUN_SETTINGS" > "$TRACT_OUTPUT_DIR/run_settings.txt"

fi


# --------------------------------------------
# Prepare the classification target list
# --------------------------------------------
# ProbtrackX reads all target masks from one text file, one path per line.
# Verify an existing list or create it from the ordered TARGET_MASKS array.
if [[ -e "$TARGET_LIST" ]]; then

    if [[ "$(cat "$TARGET_LIST")" != "$(printf '%s\n' "${TARGET_MASKS[@]}")" ]]; then
        echo "ERROR: Existing target list differs from the current ROI manifest." >&2
        exit 1
    fi

else

    printf '%s\n' "${TARGET_MASKS[@]}" > "$TARGET_LIST"

fi


# --------------------------------------------
# Configure optional ProbtrackX flags
# --------------------------------------------
# Always save the path distribution, local directions, and target classifications.
PROBTRACKX_OPTIONS=(--opd --opathdir --os2t)

# Optionally reject streamlines that loop back on themselves.
if [[ "$LOOP_CHECK" == "true" ]]; then
    PROBTRACKX_OPTIONS+=(--loopcheck)
fi

# Optionally apply distance weighting to the path distribution.
if [[ "$DISTANCE_WEIGHTING" == "distance_weighted" ]]; then
    PROBTRACKX_OPTIONS+=(--pd)
fi


# --------------------------------------------
# Execute ProbtrackX for each seed ROI
# --------------------------------------------
# Each iteration uses one seed ROI and the same complete target list.
for ((i=0; i<${#ROI_LABELS[@]}; i++)); do

    # Select the current seed mask, output directory, and reproducible random seed.
    SEED_LABEL="${ROI_LABELS[i]}"
    SEED_MASK="${SEED_MASKS[i]}"
    SEED_OUTPUT_DIR="$TRACT_OUTPUT_DIR/ROI_${SEED_LABEL}"
    RANDOM_SEED=$((TRACTOGRAPHY_RANDOM_SEED + SEED_LABEL))

    # Skip previously completed seeds; stop if existing outputs are incomplete.
    if [[ -e "$SEED_OUTPUT_DIR" ]]; then

        EXISTING_TARGET_COUNT="$(find "$SEED_OUTPUT_DIR" -maxdepth 1 -type f -name 'seeds_to_*.nii.gz' | wc -l | tr -d '[:space:]')"

        if [[ -f "$SEED_OUTPUT_DIR/COMPLETE" &&
              -s "$SEED_OUTPUT_DIR/fdt_paths.nii.gz" &&
              "$EXISTING_TARGET_COUNT" -eq "${#TARGET_MASKS[@]}" ]]; then

            echo "SKIP: ROI $SEED_LABEL already completed."
            continue
        fi

        echo "ERROR: Incomplete output directory for ROI $SEED_LABEL: $SEED_OUTPUT_DIR" >&2
        exit 1
    fi

    # Create an independent output directory for this seed ROI.
    mkdir -p "$SEED_OUTPUT_DIR"

    # Run ProbtrackX once for this seed, evaluating all classification targets.
    # Save console output and errors to a seed-specific log.
    echo ""
    echo "===== Running ProbtrackX for ROI $SEED_LABEL ($((i + 1))/${#ROI_LABELS[@]}) ====="

    if ! probtrackx2 \
        -x "$SEED_MASK" \
        -s "$BEDPOSTX_SAMPLES" \
        -m "$TRACK_MASK" \
        --targetmasks="$TARGET_LIST" \
        --dir="$SEED_OUTPUT_DIR" \
        --forcedir \
        -P "$NUM_SAMPLES" \
        -S "$MAX_STEPS" \
        --steplength="$STEP_LENGTH" \
        -c "$CURVATURE_THRESHOLD" \
        --fibthresh="$FIBER_THRESHOLD" \
        --distthresh="$DISTANCE_THRESHOLD" \
        --rseed="$RANDOM_SEED" \
        "${PROBTRACKX_OPTIONS[@]}" \
        -o fdt_paths \
        > "$SEED_OUTPUT_DIR/probtrackx_console.log" 2>&1; then

        echo "ERROR: ProbtrackX failed for ROI $SEED_LABEL; inspect $SEED_OUTPUT_DIR/probtrackx_console.log" >&2
        exit 1
    fi

    # Check that the path distribution and all target images were created.
    TARGET_OUTPUT_COUNT="$(find "$SEED_OUTPUT_DIR" -maxdepth 1 -type f -name 'seeds_to_*.nii.gz' | wc -l | tr -d '[:space:]')"

    if [[ ! -s "$SEED_OUTPUT_DIR/fdt_paths.nii.gz" ||
          "$TARGET_OUTPUT_COUNT" -ne "${#TARGET_MASKS[@]}" ]]; then

        echo "ERROR: ROI $SEED_LABEL has incomplete outputs (seed-to-target images: $TARGET_OUTPUT_COUNT/${#TARGET_MASKS[@]})." >&2
        exit 1
    fi

    # Mark this seed complete so a future run can skip it.
    printf 'completed\n' > "$SEED_OUTPUT_DIR/COMPLETE"
    echo "PASS: ProbtrackX finished for ROI $SEED_LABEL."

    # ProbtrackX command reference:
    # -x , Starting locations for streamlines (seed ROI mask)
    # -s , Posterior fiber-orientation sample prefix (e.g., merged)
    # -m , Brain mask defining the allowed tracking domain
    # --targetmasks , Text file listing all target ROI masks
    # --os2t , Save one seed-to-target classification image per target
    # --dir , Output directory for the selected seed
    # --forcedir , Use the exact output directory name provided
    # -P , Number of samples per seed voxel
    # -S , Maximum number of steps per sample
    # --steplength , Distance advanced at each step, in mm
    # -c , Curvature threshold (cosine of the allowed turning angle)
    # --fibthresh , Minimum subsidiary fiber-fraction threshold
    # --distthresh , Minimum accepted pathway length
    # --rseed , Random seed for reproducibility
    # --opd , Save voxel-wise path distribution image
    # --opathdir , Save local pathway direction information
    # --loopcheck , Reject pathways that loop back on themselves
    # --pd , Apply path-length weighting to the path distribution
    # -o fdt_paths , Output prefix for the path distribution image

done


echo "PASS: ProbtrackX finished for all ${#ROI_LABELS[@]} seed ROIs."



# ------------------------------
# Optionally generate streamline tractogram
# ------------------------------
# The existing tractogram-conversion helper must be reviewed for the
# new per-condition output directories before this step is enabled.



