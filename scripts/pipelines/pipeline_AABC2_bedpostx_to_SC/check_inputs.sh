#!/usr/bin/env bash
set -euo pipefail


# ==============================
# Check AABC2 Pipeline Inputs
# ==============================
# Purpose:
# Verify required software, input files, and BedpostX
# outputs before beginning neuroimaging processing.
# ==============================




# ------------------------------------------------------------
# Identify script directories and execution parameters
# ------------------------------------------------------------
# Accept positional arguments for standalone execution.
# Otherwise, use the environment variables provided by the master.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$SCRIPTS_ROOT/.." && pwd)}"

SUBJECT_ID="${1:-${SUBJECT_ID:-}}"
VISIT_ID="${2:-${VISIT_ID:-}}"
CONFIG_PATH="${3:-${CONFIG_PATH:-$SCRIPTS_ROOT/config/config_common.sh}}"

: "${SUBJECT_ID:?Subject ID required}"
: "${VISIT_ID:?Visit ID required}"
: "${CONFIG_PATH:?Configuration path required}"

if [[ ! -r "$CONFIG_PATH" ]]; then
    echo "ERROR: Configuration file not readable: $CONFIG_PATH" >&2
    exit 1
fi




# ------------------------------------------------------------
# Initialize logging for this script
# ------------------------------------------------------------
# When called by the master, reuse its logging directory.
# When run independently, create a new standalone execution directory.

if [[ -z "${RUN_LOG_DIR:-}" ]]; then

    RUN_TIMESTAMP="$(date '+%Y-%m-%d_%H%M%S')"
    RUN_LOG_DIR="$PROJECT_ROOT/logs/$SUBJECT_ID/$VISIT_ID/${RUN_TIMESTAMP}_check_inputs"

    mkdir -p "$RUN_LOG_DIR"
    export RUN_LOG_DIR

    # Standalone execution: save terminal output to check_inputs.log.
    exec > >(tee -a "$RUN_LOG_DIR/check_inputs.log") 2>&1

else

    # Pipeline execution: the master already captures terminal output.
    mkdir -p "$RUN_LOG_DIR"

fi

INPUT_LOG="$RUN_LOG_DIR/check_inputs.log"




# ------------------------------------------------------------
# Load shared configuration
# ------------------------------------------------------------
source "$CONFIG_PATH"

echo "============================================"
echo "Checking AABC2 inputs"
echo "Subject: $SUBJECT_ID"
echo "Visit:   $VISIT_ID"
echo "============================================"





# ------------------------------------------------------------
# Check required software
# ------------------------------------------------------------
# These commands must be accessible through PATH.

REQUIRED_COMMANDS=(
    python3
    fslmaths
    fslstats
    fslinfo
    flirt
    probtrackx2
)

# Add commands required for optional diffusion modeling
if [[ "$RUN_DIFFUSION_MODELING" == "true" ]]; then
    REQUIRED_COMMANDS+=(
        dtifit
        select_dwi_vols
        fslval
    )
fi

for cmd in "${REQUIRED_COMMANDS[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Required program not found: $cmd" >&2
        exit 1
    fi
done

echo "PASS: All required software commands were found."


# ------------------------------------------------------------
# Check required Python packages
# ------------------------------------------------------------
if ! python3 -c "import numpy; import nibabel"; then
    echo "ERROR: Required Python packages could not be imported." >&2
    exit 1
fi

echo "PASS: Required Python packages are available."




# ------------------------------------------------------------
# Check required input directories
# ------------------------------------------------------------
for dir in \
    "$SUBJECT_DIR" \
    "$STRUCT_DIR" \
    "$DWI_DIR" \
    "$BEDPOSTX_DIR"
do
    if [[ ! -d "$dir" ]]; then
        echo "ERROR: Required directory not found: $dir" >&2
        exit 1
    fi
done

echo "PASS: Required input directories exist."




# ------------------------------------------------------------
# Check required anatomical and diffusion files
# ------------------------------------------------------------
REQUIRED_FILES=(
    "$DWI_DATA"
    "$BEDPOSTX_MASK"
    "$T1_IMAGE"
    "$ATLAS_DK_ASEG"
)

# Add diffusion gradient files if diffusion modeling is enabled
if [[ "$RUN_DIFFUSION_MODELING" == "true" ]]; then
    REQUIRED_FILES+=(
        "$DWI_DIR/T1w/Diffusion/bvals"
        "$DWI_DIR/T1w/Diffusion/bvecs"
    )
fi

for file in "${REQUIRED_FILES[@]}"; do
    if [[ ! -f "$file" || ! -r "$file" || ! -s "$file" ]]; then
        echo "ERROR: Required file missing, unreadable, or empty: $file" >&2
        exit 1
    fi
done

echo "PASS: Required anatomical and diffusion files exist and are readable."




# ------------------------------------------------------------
# Check BedpostX posterior samples
# ------------------------------------------------------------
# BedpostX contains posterior samples for:
#
#   th = theta (polar orientation angle)
#   ph = phi (azimuthal orientation angle)
#   f  = anisotropic volume fraction
#
# Here we expect three modeled fiber populations.

for fiber in 1 2 3; do

    for parameter in th ph f; do

        file="${BEDPOSTX_SAMPLES}_${parameter}${fiber}samples.nii.gz"

        if [[ ! -f "$file" || ! -r "$file" || ! -s "$file" ]]; then
            echo "ERROR: BedpostX sample missing, unreadable, or empty: $file" >&2
            exit 1
        fi

    done

done

echo "PASS: All expected BedpostX posterior samples exist and are readable."




# ------------------------------------------------------------
# Record detailed imaging geometry
# ------------------------------------------------------------
# Save dimensions and voxel sizes to the stage log.
# Keep the main terminal output concise.

{
    echo ""
    echo "===== Imaging geometry ====="

    echo ""
    echo "Diffusion image dimensions:"
    fslinfo "$DWI_DATA" | grep -E 'dim[1-4]|pixdim[1-4]'

    echo ""
    echo "BedpostX brain mask dimensions:"
    fslinfo "$BEDPOSTX_MASK" | grep -E 'dim[1-4]|pixdim[1-4]'

    echo ""
    echo "Anatomical T1 dimensions:"
    fslinfo "$T1_IMAGE" | grep -E 'dim[1-4]|pixdim[1-4]'

} >> "$INPUT_LOG"

echo "PASS: Imaging geometry recorded in check_inputs.log"




# ------------------------------------------------------------
# Finished
# ------------------------------------------------------------
echo ""
echo "============================================"
echo "PASS: Initial AABC2 input validation complete."
echo "============================================"
