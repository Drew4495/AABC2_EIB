#!/usr/bin/env bash


# ==============================
# AABC2 Probabilistic Structural Connectivity
# ==============================
# Script Description:
# Adapted from Liang Zhang's probabilistic structural connectivity workflow
# Intended for AABC2 neuroimaging data
# TODO: After DK + aseg validation, generalize atlas paths, ROI counts, and dependent scripts.
# Author: Andrew Parker Burns, 10/29/2026

# Usage Description:
# e.g., bash MASTER_pipeline_AABC2_bedpostx_to_SC.sh <Subject_ID> <Visit_ID> <Config_File_Path>



# ------------------------------
# Set error-handling options (e.g., exit on error, unset variables, and pipefail)
# ------------------------------
set -euo pipefail



# ------------------------------
# Set up run variables
# ------------------------------
# Subject_ID and Visit_ID are required positional arguments
SUBJECT_ID="${1:?Subject_ID required}"
VISIT_ID="${2:?Visit_ID required}"
CONFIG_PATH="${3:?Config_File_Path required}"

# Confirm configuration file exists and is readable
if [[ ! -f "$CONFIG_PATH" || ! -r "$CONFIG_PATH" ]]; then
    echo "ERROR: Configuration file not found or unreadable: $CONFIG_PATH" >&2
    exit 1
fi
# Convert configuration path to an absolute path
CONFIG_PATH="$(cd "$(dirname "$CONFIG_PATH")" && pwd)/$(basename "$CONFIG_PATH")"

# Export variables for use in sourced scripts
export SUBJECT_ID VISIT_ID CONFIG_PATH

# Identify project and scripts directories based on the master's location.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROJECT_ROOT="$(cd "$SCRIPTS_ROOT/.." && pwd)"
export PROJECT_ROOT SCRIPTS_ROOT



# ------------------------------------------------------------
# Load shared configuration for running this pipeline
# ------------------------------------------------------------
source "$CONFIG_PATH"



# ------------------------------------------------------------
# Display run information
# ------------------------------------------------------------
echo "============================================"
echo "AABC2 DWI -> Structural Connectivity Pipeline"
echo "============================================"

echo "Subject:              $SUBJECT_ID"
echo "Visit:                $VISIT_ID"
echo "Project root:         $PROJECT_ROOT"
echo "Configuration:        $CONFIG_PATH"
echo "Diffusion modeling:   $RUN_DIFFUSION_MODELING"
echo "Atlas script:         $PREPARE_ATLAS_SCRIPT"
echo "Tractography script:  $TRACTOGRAPHY_SCRIPT"

echo "============================================"




# ------------------------------------------------------------
# Check software environment and input files
# ------------------------------------------------------------
bash "$SCRIPTS_ROOT/$CHECK_INPUTS_SCRIPT"




# ------------------------------------------------------------
# Run diffusion tensor modeling (optional)
# ------------------------------------------------------------
if [[ "$RUN_DIFFUSION_MODELING" == "true" ]]; then
    echo "===== Running diffusion modeling ====="

    bash "$SCRIPTS_ROOT/$DIFFUSION_MODELING_SCRIPT" \
        "$SUBJECT_ID" \
        "$VISIT_ID" \
        "$CONFIG_PATH"

    echo "PASS: Diffusion modeling completed."
else
    echo "SKIP: Diffusion modeling disabled."
fi




# ------------------------------------------------------------
# Atlas preparation
# ------------------------------------------------------------
# Set flag to determine whether to run atlas preparation
RUN_ATLAS_PREP=true

# Check whether completed atlas outputs can be reused.
if [[ "$REUSE_EXISTING_ATLAS_PREP_WHEN_POSSIBLE" == "true" ]]; then

    if bash "$SCRIPTS_ROOT/$CHECK_ATLAS_OUTPUTS_SCRIPT" \
        "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"; then

        echo "SKIP: Reusing existing anatomical atlas and ROI masks."
        RUN_ATLAS_PREP=false

    else
        CHECK_STATUS=$?

        case "$CHECK_STATUS" in
            10) echo "INFO: Atlas outputs not found; generating." ;;
            *)  echo "ERROR: Atlas outputs could not be safely reused." >&2
                exit 1 ;;
        esac
    fi
fi


# Generate the atlas if reuse is disabled or outputs do not yet exist.
if [[ "$RUN_ATLAS_PREP" == "true" ]]; then

    echo "===== Running anatomical atlas preparation ====="

    bash "$SCRIPTS_ROOT/$PREPARE_ATLAS_SCRIPT" \
        "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"

    echo "PASS: Anatomical atlas preparation completed."
fi




# --------------------------------------------
# Optional FA Thresholding and Sensitivity Analysis
# --------------------------------------------
# Create FA threshold mask
if [[ "$CREATE_FA_THRESHOLD_MASK" == "true" ]]; then

    echo ""
    echo "===== FA Thresholding ====="

    DTI_PREFIX="$SUBJECT_OUTPUT_DIR/diffusion_modeling/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}"

    python3 -u "$SCRIPTS_ROOT/$FA_THRESHOLD_SCRIPT" \
        "$DTI_PREFIX" \
        --threshold "$FA_THRESHOLD" \
        --output-dir "$FA_THRESHOLD_OUTPUT_DIR"

else

    echo "Skipping optional FA thresholding."

fi


# FA Sensitivity Analysis
if [[ "$RUN_FA_SENSITIVITY_ANALYSIS" == "true" ]]; then

    echo ""
    echo "===== FA Threshold Sensitivity Analysis ====="

    # Identify the DTI outputs and resampled anatomical atlas.
    DTI_PREFIX="$SUBJECT_OUTPUT_DIR/diffusion_modeling/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}"
    ATLAS_DWI="$ATLAS_OUTPUT_DIR/DK_ASEG/DK_ASEG_in_DWI.nii.gz"

    # Assemble the sensitivity analysis arguments.
    FA_SENSITIVITY_ARGS=(
        "$DTI_PREFIX"
        "$ATLAS_DWI"
        --thresholds "${FA_THRESHOLDS[@]}"
        --focus "$FA_FOCUS_THRESHOLD"
    )

    # Append the optional plotting flag.
    if [[ "$PLOT_FA_SENSITIVITY" == "true" ]]; then
        FA_SENSITIVITY_ARGS+=(--plot)
    fi

    python3 -u "$SCRIPTS_ROOT/$FA_SENSITIVITY_SCRIPT" \
        "${FA_SENSITIVITY_ARGS[@]}"

else

    echo "SKIP: FA sensitivity analysis disabled."

fi


# Optional FA-restricted tractography mask preparation
if [[ "$CREATE_TRACTOGRAPHY_MASKS" == "true" ]]; then

    echo ""
    echo "===== Preparing FA-restricted tractography masks ====="

    # Locate the anatomical ROIs and previously generated FA threshold mask.
    ROI_DIR="$ROI_OUTPUT_DIR/DK_ASEG"

    FA_THRESHOLD_TAG="$(python3 -c 'import sys; import numpy as np; print(np.format_float_positional(float(sys.argv[1]), trim="-").replace(".", "p"))' "$FA_THRESHOLD")"

    FA_MASK="$FA_THRESHOLD_OUTPUT_DIR/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}_FA_ge_${FA_THRESHOLD_TAG}_mask.nii.gz"

    TRACT_MASK_DIR="$TRACTOGRAPHY_MASK_OUTPUT_DIR/DK_ASEG/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}_FA_ge_${FA_THRESHOLD_TAG}"

    # Reuse previously generated masks when the expected outputs exist.
    if [[ -d "$TRACT_MASK_DIR" ]]; then

        if [[ ! -s "$TRACT_MASK_DIR/tracking_mask.nii.gz" ||
              ! -s "$TRACT_MASK_DIR/roi_manifest.csv" ||
              ! -d "$TRACT_MASK_DIR/roi_masks" ]]; then

            echo "ERROR: Incomplete tractography mask directory: $TRACT_MASK_DIR" >&2
            exit 1
        fi

        NUM_MASKS="$(find "$TRACT_MASK_DIR/roi_masks" -type f -name 'FA_ROI_*.nii.gz' | wc -l | tr -d '[:space:]')"

        NUM_MANIFEST_ROWS="$(($(wc -l < "$TRACT_MASK_DIR/roi_manifest.csv") - 1))"

        if [[ "$NUM_MASKS" -ne 82 || "$NUM_MANIFEST_ROWS" -ne 82 ]]; then
            echo "ERROR: Restricted ROI outputs failed the count check (masks=$NUM_MASKS, manifest_entries=$NUM_MANIFEST_ROWS)." >&2
            exit 1
        fi

        echo "PASS: Reusing previously generated FA-restricted ROI masks ($NUM_MASKS masks)."
        echo "Mask directory: $TRACT_MASK_DIR"

    elif [[ -e "$TRACT_MASK_DIR" ]]; then

        echo "ERROR: Expected a directory at $TRACT_MASK_DIR" >&2
        exit 1

    else

        # Generate new masks if this participant has not been processed.
        python3 -u "$SCRIPTS_ROOT/$PREPARE_TRACTOGRAPHY_MASKS_SCRIPT" \
            "$ROI_DIR" \
            "$FA_MASK" \
            "$BEDPOSTX_MASK" \
            --output-dir "$TRACT_MASK_DIR" \
            --expected-rois 82

    fi

else

    echo "SKIP: FA-restricted tractography mask preparation disabled."

fi




# ------------------------------------------------------------
# Run tractography (optional)
# ------------------------------------------------------------
# Probabilistic tractography using FSL's probtrackx2
if [[ "$RUN_TRACTOGRAPHY" == "true" ]]; then

    echo ""
    echo "===== Running probabilistic tractography ====="

    bash "$SCRIPTS_ROOT/$TRACTOGRAPHY_SCRIPT" \
        "$SUBJECT_ID" \
        "$VISIT_ID" \
        "$CONFIG_PATH"

    echo "PASS: Probabilistic tractography completed."

else

    echo "SKIP: Probabilistic tractography disabled."

fi




# ------------------------------------------------------------
# Construct structural connectome
# ------------------------------------------------------------
# bash "$SCRIPTS_ROOT/$EXTRACT_EDGES_SCRIPT"
# bash "$SCRIPTS_ROOT/$BUILD_MATRIX_SCRIPT"




# ------------------------------------------------------------
# Completion
# ------------------------------------------------------------
echo "Pipeline finished for subject $SUBJECT_ID , visit $VISIT_ID"


