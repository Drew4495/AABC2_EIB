
#!/usr/bin/env bash
set -euo pipefail

# ==============================
# Check Existing Atlas + Anatomical ROI Masks in Diffusion Space
# ==============================
# Purpose:
# Load the subject's configuration and call a read-only Python validator.
# The master pipeline decides whether to reuse or regenerate outputs.
# This script does not generate or modify any files.
#
# Exit codes (returned by the Python validator):
#   0 = Existing outputs are reusable
#  10 = No prepared outputs exist; generation is needed
#  11 = Partial or inconsistent outputs; stop
#  12 = Data storage is inaccessible; stop
#   2 = Invalid invocation or configuration; stop
#
# Usage:
# bash check_existing_atlas_and_roi_masks_in_diffusion_space.sh SUBJECT_ID VISIT_ID [CONFIG_PATH]




# ------------------------------
# 1. Read subject, visit, and configuration arguments
# ------------------------------
if [[ $# -lt 2 || $# -gt 3 ]]; then
    echo "ERROR: Usage: $0 SUBJECT_ID VISIT_ID [CONFIG_PATH]" >&2
    exit 2
fi

SUBJECT_ID="$1"
VISIT_ID="$2"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIG_PATH="${3:-$SCRIPTS_ROOT/config/config_common.sh}"

if [[ ! -r "$CONFIG_PATH" ]]; then
    echo "ERROR: Configuration not readable: $CONFIG_PATH" >&2
    exit 2
fi

source "$CONFIG_PATH"




# ------------------------------
# 2. Validate configuration entries needed by the checker
# ------------------------------
for name in DATA_ROOT SUBJECT_DIR OUTPUT_ROOT \
    ATLAS_PREPARED_IMAGE ATLAS_PREPARED_ROI_DIR ATLAS_EXPECTED_ROI_COUNT; do

    if [[ -z "${!name:-}" ]]; then
        echo "ERROR: Missing configuration variable: $name" >&2
        exit 2
    fi
done

if [[ ! "$ATLAS_EXPECTED_ROI_COUNT" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: ATLAS_EXPECTED_ROI_COUNT must be a positive integer." >&2
    exit 2
fi




# ------------------------------
# 3. Check the resampled atlas, ROI manifest, and anatomical masks
# ------------------------------
# All CSV parsing and output checks are delegated to a separate Python file.
# Its exit status is returned unchanged to the master pipeline.
python3 -u "$SCRIPT_DIR/validate_atlas_and_roi_masks_in_diffusion_space.py" \
    "$DATA_ROOT" \
    "$SUBJECT_DIR" \
    "$OUTPUT_ROOT" \
    "$ATLAS_PREPARED_IMAGE" \
    "$ATLAS_PREPARED_ROI_DIR" \
    "$ATLAS_EXPECTED_ROI_COUNT"
