#!/usr/bin/env bash
set -euo pipefail


# ==============================
# Check Existing Diffusion Tensor Modeling Outputs
# ==============================
# Purpose:
# Determine whether the selected diffusion volumes, DTIFIT maps,
# and tensor QC outputs are complete enough for reuse.
# This script does not generate or modify files.
#
# Exit codes:
#   0 = All expected outputs are reusable
#  10 = No outputs for the requested model exist; run DTIFIT
#  11 = Some outputs exist but the set is incomplete




# ------------------------------
# Load configuration and identify expected output paths
# ------------------------------
SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIG_PATH="${3:-$SCRIPTS_ROOT/config/config_common.sh}"
source "$CONFIG_PATH"

DTI_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/diffusion_modeling"
DTI_DATA_PREFIX="$DTI_OUTPUT_DIR/dwi_b${DTI_SHELL}"
DTI_OUTPUT_PREFIX="$DTI_OUTPUT_DIR/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}"




# ------------------------------
# Check all expected output files
# ------------------------------
# The selected diffusion files are shared across OLS and WLS fits.
# Distinguish these files from fit-specific outputs so changing the
# fitting method does not incorrectly look like an interrupted run.
SELECTED_DWI_OUTPUTS=(
    "$DTI_DATA_PREFIX.nii.gz"
    "$DTI_DATA_PREFIX.bval"
    "$DTI_DATA_PREFIX.bvec"
)

MODEL_OUTPUTS=(
    "${DTI_OUTPUT_PREFIX}_valid_tensor_mask.nii.gz"
    "${DTI_OUTPUT_PREFIX}_tensor_QC.csv"
)

for metric in FA MD L1 L2 L3 V1 V2 V3 MO S0; do
    MODEL_OUTPUTS+=("${DTI_OUTPUT_PREFIX}_${metric}.nii.gz")
done

# No fit-specific files means this model has not yet been generated.
N_MODEL_PRESENT=0
for file in "${MODEL_OUTPUTS[@]}"; do
    if [[ -f "$file" && -r "$file" && -s "$file" ]]; then
        ((N_MODEL_PRESENT += 1))
    fi
done

if (( N_MODEL_PRESENT == 0 )); then
    echo "INFO: No existing DTIFIT results found for the requested shell and method."
    exit 10
fi

# A previously started fit must have all maps, QC files, and selected inputs.
if (( N_MODEL_PRESENT != ${#MODEL_OUTPUTS[@]} )); then
    echo "ERROR: Incomplete DTIFIT results ($N_MODEL_PRESENT/${#MODEL_OUTPUTS[@]} model outputs)." >&2
    exit 11
fi

for file in "${SELECTED_DWI_OUTPUTS[@]}"; do
    if [[ ! -f "$file" || ! -r "$file" || ! -s "$file" ]]; then
        echo "ERROR: Existing DTIFIT results are missing selected diffusion inputs: $file" >&2
        exit 11
    fi
done

# All expected outputs for the requested model exist and are nonempty.
echo "PASS: Existing selected DWI files, DTIFIT maps, and tensor QC outputs are reusable."
exit 0
