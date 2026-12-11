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
exec > >(tee -a "$RUN_LOG_DIR/pipeline.log") 2>&1
echo "Pipeline log: $RUN_LOG_DIR/pipeline.log"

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
    TRACTOGRAPHY_MODE \
    SC_BUILD_RAW_MODE \
    SC_BUILD_NORMALIZED_MODE; do

    MODE_VALUE="${!MODE_NAME:-}"

    case "$MODE_VALUE" in
        SKIP|AUTO|FORCE) ;;
        *)
            echo "ERROR: $MODE_NAME must be SKIP, AUTO, or FORCE (got '$MODE_VALUE')." >&2
            exit 1
            ;;
    esac
done




# ------------------------------------------------------------
# Decide whether a pipeline stage requires processing
# ------------------------------------------------------------
# The master exclusively controls stage execution decisions.
# Arguments: stage name, configured mode, validator command (with arguments).
# The validator runs only in AUTO mode; SKIP and FORCE bypass it.
# Validator exit codes: 0 = reuse; 10 = run; other = error.
# RUN_STATUS is set to SKIP, REUSE, or RUN; processing remains explicit below.
decide_run_status() {
    local stage_name="$1"
    local mode="$2"
    local check_status
    shift 2

    CURRENT_STAGE="$stage_name"
    RUN_STATUS="SKIP"

    echo "===== $stage_name | Mode: $mode ====="

    case "$mode" in
        SKIP)
            echo "Decision: SKIP | Disabled in configuration"
            ;;

        FORCE)
            RUN_STATUS="RUN"
            echo "Decision: RUN | Forced regeneration"
            ;;

        AUTO)
            if [[ $# -eq 0 ]]; then
                echo "ERROR: No output validator supplied for $stage_name." >&2
                exit 1
            fi

            if "$@"; then
                RUN_STATUS="REUSE"
                echo "Decision: REUSE | Existing outputs passed validation"
            else
                check_status=$?

                case "$check_status" in
                    10)
                        RUN_STATUS="RUN"
                        echo "Decision: RUN | No reusable outputs"
                        ;;
                    *)
                        echo "ERROR: $stage_name output validation failed (exit $check_status)." >&2
                        exit 1
                        ;;
                esac
            fi
            ;;

        *)
            echo "ERROR: Invalid mode for $stage_name: $mode" >&2
            exit 1
            ;;
    esac
}


# Check whether all specified output files exist and are nonempty.
# Return 0 if reusable, or 10 if any file is missing/empty.
# ------------------------------------------------------------
check_nonempty_files() {
    local file
    for file in "$@"; do
        [[ -s "$file" ]] || return 10
    done
}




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
echo "Raw SC construction:  $SC_BUILD_RAW_MODE"
echo "SC normalization:     $SC_BUILD_NORMALIZED_MODE"

echo "============================================"




# ------------------------------------------------------------
# Check software environment and input files
# ------------------------------------------------------------
CURRENT_STAGE="Input validation"
echo "===== Input validation ====="
echo "Decision: RUN | Required preflight checks"

bash "$SCRIPTS_ROOT/$CHECK_INPUTS_SCRIPT" \
    "$SUBJECT_ID" \
    "$VISIT_ID" \
    "$CONFIG_PATH"

echo "Result: PASS | Input validation"




# ------------------------------------------------------------
# Run diffusion tensor modeling (optional)
# ------------------------------------------------------------
# Select b0 and the requested diffusion shell, fit OLS/WLS tensors, and run QC.
decide_run_status "Diffusion modeling" "$DIFFUSION_MODELING_MODE" \
    bash "$SCRIPTS_ROOT/$CHECK_DTI_OUTPUTS_SCRIPT" \
        "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"

if [[ "$RUN_STATUS" == "RUN" ]]; then
    bash "$SCRIPTS_ROOT/$DIFFUSION_MODELING_SCRIPT" \
        "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"
    echo "Result: PASS | Diffusion modeling"
fi




# ------------------------------------------------------------
# Atlas preparation
# ------------------------------------------------------------
# Resample DK + aseg into diffusion space and generate anatomical ROI masks.
decide_run_status "Atlas preparation" "$ATLAS_PREP_MODE" \
    bash "$SCRIPTS_ROOT/$CHECK_ATLAS_OUTPUTS_SCRIPT" \
        "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"

if [[ "$RUN_STATUS" == "RUN" ]]; then
    bash "$SCRIPTS_ROOT/$PREPARE_ATLAS_SCRIPT" \
        "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"
    echo "Result: PASS | Atlas preparation"
fi




# ------------------------------------------------------------
# FA thresholding
# ------------------------------------------------------------
# Intersect valid tensor voxels with the requested inclusive FA threshold.
# Its single-file output check is handled by check_nonempty_files.
decide_run_status "FA thresholding" "$FA_THRESHOLD_MODE" \
    check_nonempty_files "$FA_MASK"

if [[ "$RUN_STATUS" == "RUN" ]]; then
    python3 -u "$SCRIPTS_ROOT/$FA_THRESHOLD_SCRIPT" \
        "$DTI_PREFIX" \
        --threshold "$FA_THRESHOLD" \
        --output-dir "$FA_THRESHOLD_OUTPUT_DIR" \
        2>&1 | tee -a "$RUN_LOG_DIR/fa_thresholding.log"
    echo "Result: PASS | FA thresholding"
fi




# ------------------------------------------------------------
# FA sensitivity analysis
# ------------------------------------------------------------
# Quantify anatomical ROI retention across FA thresholds and optionally plot.
# Use the exact same parameters for output validation and report generation.
#TODO: Figure out how to move the args into the config file or bash script with the python script within
FA_SENSITIVITY_ARGS=(
    "$DTI_PREFIX"
    "$ATLAS_DWI"
    --thresholds "${FA_THRESHOLDS[@]}"
    --focus "$FA_FOCUS_THRESHOLD"
    --output-dir "$FA_SENSITIVITY_OUTPUT_DIR"
)

if [[ "$PLOT_FA_SENSITIVITY" == "true" ]]; then
    FA_SENSITIVITY_ARGS+=(--plot)
fi

decide_run_status "FA sensitivity analysis" "$FA_SENSITIVITY_MODE" \
    python3 -u "$SCRIPTS_ROOT/$CHECK_FA_SENSITIVITY_OUTPUTS_SCRIPT" \
        "${FA_SENSITIVITY_ARGS[@]}"

if [[ "$RUN_STATUS" == "RUN" ]]; then
    python3 -u "$SCRIPTS_ROOT/$FA_SENSITIVITY_SCRIPT" \
        "${FA_SENSITIVITY_ARGS[@]}" \
        2>&1 | tee -a "$RUN_LOG_DIR/fa_sensitivity_analysis.log"
    echo "Result: PASS | FA sensitivity analysis"
fi




# ------------------------------------------------------------
# FA-restricted tractography mask preparation
# ------------------------------------------------------------
# Generate FA-restricted anatomical ROIs and a restricted tracking domain.
# The master decides whether complete existing outputs can be reused.
decide_run_status "FA-restricted tractography masks" "$TRACT_MASKS_MODE" \
    python3 -u "$SCRIPTS_ROOT/$CHECK_TRACT_MASKS_SCRIPT" \
        "$TRACT_MASK_DIR" \
        --expected-rois 82

if [[ "$RUN_STATUS" == "RUN" ]]; then
    python3 -u "$SCRIPTS_ROOT/$PREPARE_TRACTOGRAPHY_MASKS_SCRIPT" \
        "$ROI_DIR" \
        "$FA_MASK" \
        "$BEDPOSTX_MASK" \
        --output-dir "$TRACT_MASK_DIR" \
        --expected-rois 82 \
        2>&1 | tee -a "$RUN_LOG_DIR/tractography_masks.log"
    echo "Result: PASS | FA-restricted tractography masks"
fi




# ------------------------------------------------------------
# Run probabilistic tractography (optional)
# ------------------------------------------------------------
# Run each anatomical seed ROI against all classification targets.
# AUTO reuses complete results or resumes only unfinished ROIs.
# FORCE regenerates all ROIs using a fresh output session.

decide_run_status "Probabilistic tractography" "$TRACTOGRAPHY_MODE" \
    bash "$SCRIPTS_ROOT/$CHECK_TRACTOGRAPHY_OUTPUTS_SCRIPT" \
        "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"

if [[ "$RUN_STATUS" == "RUN" ]]; then

    # The master defines exactly which seed ROIs must be processed.
    PROBTRACKX_PLAN="$RUN_LOG_DIR/probtrackx_work_plan.txt"

    if [[ "$TRACTOGRAPHY_MODE" == "FORCE" ]]; then
        # Force regeneration of every ROI without invoking reuse validation.
        {
            echo "RESET"
            awk -F, 'NR > 1 && $1 != "" {print $1}' \
                "$ROI_DIR/roi_manifest.csv"
        } > "$PROBTRACKX_PLAN"
    else
        # AUTO: The read-only validator selects unfinished or stale ROIs.
        bash "$SCRIPTS_ROOT/$CHECK_TRACTOGRAPHY_OUTPUTS_SCRIPT" \
            "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH" \
            --plan > "$PROBTRACKX_PLAN"
    fi

    echo "Work plan: $PROBTRACKX_PLAN"
    echo "Plan type: $(head -n 1 "$PROBTRACKX_PLAN")"
    echo "Seed ROIs scheduled: $(($(wc -l < "$PROBTRACKX_PLAN") - 1))"

    # Processing child runs only the ROIs explicitly listed in the plan.
    bash "$SCRIPTS_ROOT/$TRACTOGRAPHY_SCRIPT" \
        "$SUBJECT_ID" \
        "$VISIT_ID" \
        "$CONFIG_PATH" \
        --plan "$PROBTRACKX_PLAN"
    echo "Result: PASS | Probabilistic tractography"
fi




# ------------------------------------------------------------
# Construct structural connectome
# ------------------------------------------------------------
# Calculate the raw directed SC matrix from completed Probtrackx
decide_run_status "Raw SC construction" "$SC_BUILD_RAW_MODE" \
    check_nonempty_files \
        "$SC_DIR/SC_raw_directed.csv" \
        "$SC_DIR/roi_metadata.csv" \
        "$SC_DIR/raw_SC_provenance.json"

if [[ "$RUN_STATUS" == "RUN" ]]; then
    bash "$SCRIPTS_ROOT/$SC_BUILD_RAW_SCRIPT" \
        "$SUBJECT_ID" \
        "$VISIT_ID" \
        "$CONFIG_PATH"
    echo "Result: PASS | Raw SC construction"
fi


# Calculate normalized SC from raw SC (No checks for now)
CURRENT_STAGE="SC normalization"

if [[ "$SC_BUILD_NORMALIZED_MODE" != "SKIP" ]]; then
    bash "$SCRIPTS_ROOT/pipelines/pipeline_AABC2_bedpostx_to_SC/SC_normalization/run_SC_normalization.sh" \
        "$SUBJECT_ID" \
        "$VISIT_ID" \
        "$CONFIG_PATH"
    echo "Result: PASS | SC normalization"
else
    echo "Result: SKIP | SC normalization"
fi




# ------------------------------------------------------------
# Completion
# ------------------------------------------------------------
echo "Pipeline finished for subject $SUBJECT_ID, visit $VISIT_ID."
