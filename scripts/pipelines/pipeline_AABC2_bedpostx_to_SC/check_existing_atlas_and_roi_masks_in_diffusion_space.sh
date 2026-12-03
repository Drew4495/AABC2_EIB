#!/usr/bin/env bash
set -euo pipefail

# ==============================
# Check Existing Atlas and Anatomical ROI Masks
# ==============================
# Purpose:
# Determine whether the previously generated anatomical atlas and
# anatomical ROI masks in diffusion space can be reused.
#
# This script does not generate or modify files.
# It is called by the master pipeline or can be run independently.
#
# Exit codes:
#   0 = Outputs are reusable
#  10 = Outputs do not exist; generate them
#  11 = Existing outputs are incomplete
#  12 = Required diffusion data are inaccessible
#
# Usage:
# bash check_existing_atlas_and_roi_masks_in_diffusion_space.sh \
#     SUBJECT_ID VISIT_ID CONFIG_PATH





# ------------------------------
# 1. Load configuration
# ------------------------------
SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

CONFIG_PATH="${3:-$SCRIPTS_ROOT/config/config_common.sh}"

if [[ ! -r "$CONFIG_PATH" ]]; then
    echo "ERROR: Configuration file not readable: $CONFIG_PATH" >&2
    exit 2
fi

source "$CONFIG_PATH"





# ------------------------------
# 2. Identify the selected atlas outputs
# ------------------------------
# Derive the paths from the selected atlas and existing parent directories.

if [[ -z "${ATLAS_NAME:-}" ]]; then
    echo "ERROR: ATLAS_NAME is not defined in the configuration." >&2
    exit 2
fi

ATLAS_DWI="$ATLAS_OUTPUT_DIR/$ATLAS_NAME/${ATLAS_NAME}_in_DWI.nii.gz"
ROI_DIR="$ROI_OUTPUT_DIR/$ATLAS_NAME"





# ------------------------------
# 3. Check that the diffusion data are accessible
# ------------------------------
# Prevent a disconnected network drive from being interpreted as
# a new participant with no previously generated outputs.

if [[ ! -s "$BEDPOSTX_MASK" ]]; then
    echo "ERROR: Diffusion reference unavailable: $BEDPOSTX_MASK" >&2
    exit 12
fi





# ------------------------------
# 4. Check previously generated atlas and ROI files
# ------------------------------
# Delegate the file and ROI manifest checks to Python.
# Return the Python exit status to the master pipeline.

python3 -u "$SCRIPT_DIR/validate_atlas_and_roi_masks_in_diffusion_space.py" \
    "$ATLAS_DWI" \
    "$ROI_DIR"
