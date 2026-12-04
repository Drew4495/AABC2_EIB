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
# Initialize logging
# ------------------------------------------------------------
# Each pipeline execution receives its own timestamped log directory.
# Logs are stored locally within the project, not on the network drive.

# Make pipeline log directory and export it for child scripts to use.
RUN_TIMESTAMP="$(date '+%Y-%m-%d_%H%M%S')"
RUN_LOG_DIR="$PROJECT_ROOT/logs/$SUBJECT_ID/$VISIT_ID/${RUN_TIMESTAMP}_pipeline"
mkdir -p "$RUN_LOG_DIR"
export RUN_LOG_DIR

# Capture pipeline output
exec > >(tee -a "$RUN_LOG_DIR/pipeline.log") 2>&1 # Display progress in the terminal while also saving it to pipeline.log.
echo "Pipeline log: $RUN_LOG_DIR/pipeline.log" # Child scripts inherit RUN_LOG_DIR for their detailed stage logs.

# Record the complete configuration in the pipeline log without printing it in the terminal.
{
    echo ""
    echo "===== Pipeline Configuration ====="
    cat "$CONFIG_PATH"
    echo "===== End Configuration ====="
} >> "$RUN_LOG_DIR/pipeline.log"

# Preserve an independent snapshot of the configuration
cp "$CONFIG_PATH" "$RUN_LOG_DIR/config_snapshot.sh"

# Track the currently executing pipeline stage for error reporting.
CURRENT_STAGE="Pipeline initialization"

# If a command fails unexpectedly, report the current stage and its exit code.
# This helps identify where the pipeline stopped without modifying each child script.
trap 'STATUS=$?; echo "ERROR: $CURRENT_STAGE failed (exit $STATUS)." >&2' ERR




# ------------------------------------------------------------
# Validate stage execution modes (SKIP, AUTO, FORCE)
# ------------------------------------------------------------
# Each stage must use SKIP, AUTO, or FORCE.
# AUTO reuse is supported only where an output check is available.
for MODE_NAME in \
    DIFFUSION_MODELING_MODE \
    ATLAS_PREP_MODE \
    FA_THRESHOLD_MODE \
    FA_SENSITIVITY_MODE \
    TRACT_MASKS_MODE \
    TRACTOGRAPHY_MODE; do

    MODE_VALUE="${!MODE_NAME:-}"

    case "$MODE_VALUE" in
        SKIP|AUTO|FORCE) ;;
        *) echo "ERROR: $MODE_NAME must be SKIP, AUTO, or FORCE (got '$MODE_VALUE')." >&2; exit 1 ;;
    esac
done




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
echo "Diffusion modeling:   $DIFFUSION_MODELING_MODE"
echo "Atlas preparation:    $ATLAS_PREP_MODE"
echo "FA thresholding:      $FA_THRESHOLD_MODE"
echo "FA sensitivity:       $FA_SENSITIVITY_MODE"
echo "Tractography masks:   $TRACT_MASKS_MODE"
echo "Tractography:         $TRACTOGRAPHY_MODE"
echo "Atlas script:         $PREPARE_ATLAS_SCRIPT"
echo "Tractography script:  $TRACTOGRAPHY_SCRIPT"

echo "============================================"




# ------------------------------------------------------------
# Check software environment and input files
# ------------------------------------------------------------
# Always validate the pipeline environment and required inputs before processing.
CURRENT_STAGE="Input validation"
echo "===== Input validation ====="
echo "Action: RUN | Reason: Required preflight checks"

bash "$SCRIPTS_ROOT/$CHECK_INPUTS_SCRIPT" \
    "$SUBJECT_ID" \
    "$VISIT_ID" \
    "$CONFIG_PATH"

echo "Status: PASS"





# ------------------------------------------------------------
# Run diffusion tensor modeling (optional)
# ------------------------------------------------------------
CURRENT_STAGE="Diffusion modeling"
echo "===== Diffusion modeling | Mode: $DIFFUSION_MODELING_MODE ====="

if [[ "$DIFFUSION_MODELING_MODE" == "SKIP" ]]; then

    echo "Action: SKIP | Reason: Disabled in configuration"
    echo "Status: SKIP"

else

    # The master decides whether processing is needed.
    RUN_DIFFUSION_MODELING=true

    # In AUTO mode, ask the output validator whether DTIFIT can be reused.
    if [[ "$DIFFUSION_MODELING_MODE" == "AUTO" ]]; then

        if bash "$SCRIPTS_ROOT/$CHECK_DTI_OUTPUTS_SCRIPT" \
            "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"; then

            RUN_DIFFUSION_MODELING=false
            echo "Action: REUSE | Reason: All DTIFIT and QC outputs are present"
            echo "Status: REUSE"

        else

            CHECK_STATUS=$?

            case "$CHECK_STATUS" in
                10) echo "INFO: Diffusion modeling outputs not found; generating." ;;
                *)  echo "ERROR: Diffusion modeling outputs could not be safely reused (checker exit $CHECK_STATUS)." >&2
                    exit 1 ;;
            esac

        fi

    fi

    # Generate output when forced or when AUTO finds no previous output set.
    if [[ "$RUN_DIFFUSION_MODELING" == "true" ]]; then

        echo "Action: RUN | Reason: $DIFFUSION_MODELING_MODE requires diffusion tensor fitting"

        bash "$SCRIPTS_ROOT/$DIFFUSION_MODELING_SCRIPT" \
            "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"

        echo "Status: PASS (script completed)"

    fi

fi




# ------------------------------------------------------------
# Atlas preparation
# ------------------------------------------------------------
CURRENT_STAGE="Atlas preparation"
echo "===== Atlas preparation | Mode: $ATLAS_PREP_MODE ====="

if [[ "$ATLAS_PREP_MODE" == "SKIP" ]]; then

    echo "Action: SKIP | Reason: Disabled in configuration"
    echo "Status: SKIP"

else

    # Set flag to determine whether to run atlas preparation.
    RUN_ATLAS_PREP=true

    # In AUTO mode, check whether completed atlas outputs can be reused.
    if [[ "$ATLAS_PREP_MODE" == "AUTO" ]]; then

        if bash "$SCRIPTS_ROOT/$CHECK_ATLAS_OUTPUTS_SCRIPT" \
            "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"; then

            RUN_ATLAS_PREP=false
            echo "Action: REUSE | Reason: Atlas outputs passed validation"
            echo "Status: REUSE"

        else

            CHECK_STATUS=$?

            case "$CHECK_STATUS" in
                10) echo "INFO: Atlas outputs not found; generating." ;;
                *)  echo "ERROR: Atlas outputs could not be safely reused (checker exit $CHECK_STATUS)." >&2
                    exit 1 ;;
            esac

        fi

    fi

    # Generate the atlas when forced or when AUTO finds missing outputs.
    if [[ "$RUN_ATLAS_PREP" == "true" ]]; then

        echo "Action: RUN | Reason: $ATLAS_PREP_MODE requires atlas generation"

            bash "$SCRIPTS_ROOT/$PREPARE_ATLAS_SCRIPT" \
            "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"

        echo "Status: PASS (script completed)"

    fi

fi




# ------------------------------------------------------------
# Optional FA Thresholding and Sensitivity Analysis
# ------------------------------------------------------------

# Create FA threshold mask
CURRENT_STAGE="FA thresholding"
echo "===== FA thresholding | Mode: $FA_THRESHOLD_MODE ====="

if [[ "$FA_THRESHOLD_MODE" == "SKIP" ]]; then

    echo "Action: SKIP | Reason: Disabled in configuration"
    echo "Status: SKIP"

else

    # Identify the DTI outputs and expected thresholded FA mask.
    DTI_PREFIX="$SUBJECT_OUTPUT_DIR/diffusion_modeling/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}"

    FA_THRESHOLD_TAG="$(python3 -c 'import sys; import numpy as np; print(np.format_float_positional(float(sys.argv[1]), trim="-").replace(".", "p"))' "$FA_THRESHOLD")"

    FA_MASK="$FA_THRESHOLD_OUTPUT_DIR/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}_FA_ge_${FA_THRESHOLD_TAG}_mask.nii.gz"

    # In AUTO mode, reuse the existing nonempty mask.
    if [[ "$FA_THRESHOLD_MODE" == "AUTO" && -s "$FA_MASK" ]]; then

        echo "Action: REUSE | Reason: Nonempty FA threshold mask exists"
        echo "Status: REUSE"

    else

        echo "Action: RUN | Reason: $FA_THRESHOLD_MODE requires mask generation"

        # Execute FA thresholding and save detailed output to its stage log.
        # The master controls execution; the child only generates and verifies the mask.
        python3 -u "$SCRIPTS_ROOT/$FA_THRESHOLD_SCRIPT" \
            "$DTI_PREFIX" \
            --threshold "$FA_THRESHOLD" \
            --output-dir "$FA_THRESHOLD_OUTPUT_DIR" \
            2>&1 | tee -a "$RUN_LOG_DIR/fa_thresholding.log"

        echo "Status: PASS (script completed)"

    fi

fi



# FA Sensitivity Analysis
CURRENT_STAGE="FA sensitivity analysis"
echo "===== FA sensitivity analysis | Mode: $FA_SENSITIVITY_MODE ====="

if [[ "$FA_SENSITIVITY_MODE" == "SKIP" ]]; then

    echo "Action: SKIP | Reason: Disabled in configuration"
    echo "Status: SKIP"

else

    # Identify the DTI outputs and resampled anatomical atlas.
    DTI_PREFIX="$SUBJECT_OUTPUT_DIR/diffusion_modeling/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}"
    ATLAS_DWI="$ATLAS_OUTPUT_DIR/DK_ASEG/DK_ASEG_in_DWI.nii.gz"

    # Assemble the sensitivity analysis arguments.
    # These same arguments are passed to the validator and processing script.
    FA_SENSITIVITY_ARGS=(
        "$DTI_PREFIX"
        "$ATLAS_DWI"
        --thresholds "${FA_THRESHOLDS[@]}"
        --focus "$FA_FOCUS_THRESHOLD"
        --output-dir "$FA_SENSITIVITY_OUTPUT_DIR"
    )

    # Append the optional plotting flag.
    if [[ "$PLOT_FA_SENSITIVITY" == "true" ]]; then
        FA_SENSITIVITY_ARGS+=(--plot)
    fi

    # The master decides whether sensitivity analysis needs to run.
    RUN_FA_SENSITIVITY=true

    # In AUTO mode, check whether existing reports can be reused.
    if [[ "$FA_SENSITIVITY_MODE" == "AUTO" ]]; then

        if python3 -u "$SCRIPTS_ROOT/$CHECK_FA_SENSITIVITY_OUTPUTS_SCRIPT" \
            "${FA_SENSITIVITY_ARGS[@]}"; then

            RUN_FA_SENSITIVITY=false
            echo "Action: REUSE | Reason: Existing sensitivity reports match the requested parameters"
            echo "Status: REUSE"

        else

            CHECK_STATUS=$?

            case "$CHECK_STATUS" in
                10) echo "INFO: Sensitivity reports absent or parameters changed; generating." ;;
                *)  echo "ERROR: Sensitivity reports could not be safely reused (checker exit $CHECK_STATUS)." >&2
                    exit 1 ;;
            esac

        fi

    fi

    # Generate reports when forced or when AUTO requires regeneration.
    if [[ "$RUN_FA_SENSITIVITY" == "true" ]]; then

        echo "Action: RUN | Reason: $FA_SENSITIVITY_MODE requires sensitivity analysis"

        # Save detailed output in its own log while forwarding it
        # to the terminal and the master pipeline log.
        python3 -u "$SCRIPTS_ROOT/$FA_SENSITIVITY_SCRIPT" \
            "${FA_SENSITIVITY_ARGS[@]}" \
            2>&1 | tee -a "$RUN_LOG_DIR/fa_sensitivity_analysis.log"

        echo "Status: PASS (script completed)"

    fi

fi



# Optional FA-restricted tractography mask preparation
CURRENT_STAGE="FA-restricted tractography masks"
echo "===== FA-restricted tractography masks | Mode: $TRACT_MASKS_MODE ====="

if [[ "$TRACT_MASKS_MODE" == "SKIP" ]]; then

    echo "Action: SKIP | Reason: Disabled in configuration"
    echo "Status: SKIP"

else

    # Locate the anatomical ROIs and previously generated FA threshold mask.
    ROI_DIR="$ROI_OUTPUT_DIR/DK_ASEG"

    FA_THRESHOLD_TAG="$(python3 -c 'import sys; import numpy as np; print(np.format_float_positional(float(sys.argv[1]), trim="-").replace(".", "p"))' "$FA_THRESHOLD")"

    FA_MASK="$FA_THRESHOLD_OUTPUT_DIR/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}_FA_ge_${FA_THRESHOLD_TAG}_mask.nii.gz"

    TRACT_MASK_DIR="$TRACTOGRAPHY_MASK_OUTPUT_DIR/DK_ASEG/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}_FA_ge_${FA_THRESHOLD_TAG}"

    # Determine whether existing mask outputs can be reused.
    RUN_TRACT_MASK_PREP=true

    if [[ "$TRACT_MASKS_MODE" == "AUTO" && -d "$TRACT_MASK_DIR" ]]; then

        # Check for the expected tracking mask, ROI manifest, and ROI mask directory.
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

        echo "Action: REUSE | Reason: Existing FA-restricted masks passed validation ($NUM_MASKS ROIs)"
        echo "Status: REUSE"
        RUN_TRACT_MASK_PREP=false

    elif [[ "$TRACT_MASKS_MODE" == "AUTO" && -e "$TRACT_MASK_DIR" ]]; then

        echo "ERROR: Expected a directory at $TRACT_MASK_DIR" >&2
        exit 1

    elif [[ "$TRACT_MASKS_MODE" == "FORCE" && -e "$TRACT_MASK_DIR" ]]; then

        # Forced replacement must be implemented safely in the mask preparation script.
        echo "ERROR: FORCE cannot safely replace an existing mask directory yet: $TRACT_MASK_DIR" >&2
        exit 1

    fi

    # Generate new masks when AUTO finds none or FORCE has no existing directory.
    if [[ "$RUN_TRACT_MASK_PREP" == "true" ]]; then

        echo "Action: RUN | Reason: $TRACT_MASKS_MODE requires mask generation"

        PIPELINE_STAGE_MODE="$TRACT_MASKS_MODE" \
            python3 -u "$SCRIPTS_ROOT/$PREPARE_TRACTOGRAPHY_MASKS_SCRIPT" \
                "$ROI_DIR" \
                "$FA_MASK" \
                "$BEDPOSTX_MASK" \
                --output-dir "$TRACT_MASK_DIR" \
                --expected-rois 82

        echo "Status: PASS (script completed)"

    fi

fi





# ------------------------------------------------------------
# Run tractography (optional)
# ------------------------------------------------------------
# Probabilistic tractography using FSL's probtrackx2
CURRENT_STAGE="Probabilistic tractography"
echo "===== Probabilistic tractography | Mode: $TRACTOGRAPHY_MODE ====="

if [[ "$TRACTOGRAPHY_MODE" == "SKIP" ]]; then

    echo "Action: SKIP | Reason: Disabled in configuration"
    echo "Status: SKIP"

else

    # No complete-output validator is connected yet; AUTO runs the child script.
    echo "Action: RUN | Reason: $TRACTOGRAPHY_MODE requested (no AUTO output checker yet)"

    PIPELINE_STAGE_MODE="$TRACTOGRAPHY_MODE" \
        bash "$SCRIPTS_ROOT/$TRACTOGRAPHY_SCRIPT" \
            "$SUBJECT_ID" \
            "$VISIT_ID" \
            "$CONFIG_PATH"

    echo "Status: PASS (script completed; individual ROI reuse is controlled by the child)"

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

