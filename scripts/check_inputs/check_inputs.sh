#!/usr/bin/env bash
set -euo pipefail


# ==============================
# Check AABC2 Pipeline Inputs
# ==============================
# Purpose:
# Verify required software, input files, and BedpostX
# outputs before beginning neuroimaging processing.
#
# Requirements:
# PROJECT_ROOT, SUBJECT_ID, VISIT_ID, and CONFIG_PATH
# must be provided by the master pipeline script.
# ==============================


# ------------------------------
# Check required environment variables
# ------------------------------
: "${PROJECT_ROOT:?PROJECT_ROOT is required}"
: "${SUBJECT_ID:?SUBJECT_ID is required}"
: "${VISIT_ID:?VISIT_ID is required}"
: "${CONFIG_PATH:?CONFIG_PATH is required}"


# ------------------------------------------------------------
# Load shared configuration for pipeline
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
# Display important imaging file geometry
# ------------------------------------------------------------
echo ""
echo "Diffusion image dimensions:"
fslinfo "$DWI_DATA" | grep -E 'dim[1-4]|pixdim[1-4]'

echo ""
echo "BedpostX brain mask dimensions:"
fslinfo "$BEDPOSTX_MASK" | grep -E 'dim[1-4]|pixdim[1-4]'

echo ""
echo "Anatomical T1 dimensions:"
fslinfo "$T1_IMAGE" | grep -E 'dim[1-4]|pixdim[1-4]'


# ------------------------------------------------------------
# Finished
# ------------------------------------------------------------
echo ""
echo "============================================"
echo "PASS: Initial AABC2 input validation complete."
echo "============================================"
