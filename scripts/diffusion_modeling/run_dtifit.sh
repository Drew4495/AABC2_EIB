#!/usr/bin/env bash
set -euo pipefail


# ==============================
# Run Diffusion Tensor Fitting (DTIFIT)
# ==============================
# Purpose:
# Select b0 and the specified diffusion shell,
# fit conventional diffusion tensors, and generate
# FA, MD, eigenvalue, and eigenvector maps.




# ------------------------------
# Set variables, directories, and load configuration
# ------------------------------
# Set subject and visit
SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"

# Identify script directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Load shared configuration unless a specific
# config file is provided as the third argument
CONFIG_PATH="${3:-$SCRIPTS_ROOT/config/config_common.sh}"
source "$CONFIG_PATH"

# Use the mode passed by the master, or the configured mode when run independently.
STAGE_MODE="${PIPELINE_STAGE_MODE:-${DIFFUSION_MODELING_MODE:-AUTO}}"

case "$STAGE_MODE" in
    SKIP|AUTO|FORCE) ;;
    *) echo "ERROR: Invalid diffusion modeling mode: $STAGE_MODE" >&2; exit 1 ;;
esac

# Specify FSL output format
export FSLOUTPUTTYPE=NIFTI_GZ

# Define diffusion gradient inputs
DWI_INPUT_DIR="$(dirname "$DWI_DATA")"

DWI_BVALS="$DWI_INPUT_DIR/bvals"
DWI_BVECS="$DWI_INPUT_DIR/bvecs"

# Define modeling outputs
DTI_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/diffusion_modeling"

DTI_DATA_PREFIX="$DTI_OUTPUT_DIR/dwi_b${DTI_SHELL}"
DTI_OUTPUT_PREFIX="$DTI_OUTPUT_DIR/dti_b${DTI_SHELL}_${DTI_FIT_METHOD}"




# ------------------------------
# Initialize stage logging
# ------------------------------
# When called by the master, write a separate stage log and forward output
# to the terminal and pipeline log through the master's existing tee command.
if [[ -n "${RUN_LOG_DIR:-}" ]]; then
    mkdir -p "$RUN_LOG_DIR"
    exec > >(tee -a "$RUN_LOG_DIR/diffusion_modeling.log") 2>&1
fi

echo "===== Diffusion modeling ====="
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "Execution mode: $STAGE_MODE"
echo "Selected shell: b = $DTI_SHELL"
echo "Tensor fitting method: $DTI_FIT_METHOD"
echo "Output directory: $DTI_OUTPUT_DIR"




# ------------------------------
# Check stage execution mode
# ------------------------------
# The master decides whether to invoke this stage. If invoked in AUTO mode,
# the child checks whether its expected outputs are already available.
if [[ "$STAGE_MODE" == "SKIP" ]]; then
    echo "Action: SKIP | Reason: Diffusion modeling disabled."
    echo "Status: SKIP"
    exit 0
fi




# ------------------------------
# Verify required inputs and commands
# ------------------------------
# Check required diffusion inputs
for file in "$DWI_DATA" "$DWI_BVALS" "$DWI_BVECS" "$BEDPOSTX_MASK"; do

    if [[ ! -f "$file" || ! -r "$file" || ! -s "$file" ]]; then
        echo "ERROR: Required input missing, unreadable, or empty: $file" >&2
        exit 1
    fi

done

# Check required software commands
for cmd in select_dwi_vols dtifit fslval fslstats; do

    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Required command not found: $cmd" >&2
        exit 1
    fi

done

echo "===== DTIFIT input verification ====="
echo "Diffusion data: $DWI_DATA"
echo "Brain mask: $BEDPOSTX_MASK"
echo "PASS: Required inputs and commands found."




# ------------------------------
# Check whether diffusion modeling outputs can be reused
# ------------------------------
# AUTO reuses results only if selected diffusion data, all DTIFIT maps,
# and tensor QC outputs are present. FORCE bypasses this check.
if [[ "$STAGE_MODE" == "AUTO" ]]; then

    EXPECTED_OUTPUTS=(
        "$DTI_DATA_PREFIX.nii.gz"
        "$DTI_DATA_PREFIX.bval"
        "$DTI_DATA_PREFIX.bvec"
        "${DTI_OUTPUT_PREFIX}_valid_tensor_mask.nii.gz"
        "${DTI_OUTPUT_PREFIX}_tensor_QC.csv"
    )

    for metric in FA MD L1 L2 L3 V1 V2 V3 MO S0; do
        EXPECTED_OUTPUTS+=("${DTI_OUTPUT_PREFIX}_${metric}.nii.gz")
    done

    OUTPUTS_COMPLETE=true
    for file in "${EXPECTED_OUTPUTS[@]}"; do
        if [[ ! -s "$file" ]]; then
            OUTPUTS_COMPLETE=false
            break
        fi
    done

    if [[ "$OUTPUTS_COMPLETE" == "true" ]]; then
        echo "Action: REUSE | Reason: All expected DTIFIT and QC outputs exist."
        echo "Status: REUSE"
        exit 0
    fi

fi

echo "Action: RUN | Reason: $STAGE_MODE requires diffusion tensor fitting."
mkdir -p "$DTI_OUTPUT_DIR"




# ------------------------------
# Select b0 and chosen diffusion shell
# ------------------------------
echo ""
echo "===== Selecting diffusion volumes ====="

select_dwi_vols \
    "$DWI_DATA" \
    "$DWI_BVALS" \
    "$DTI_DATA_PREFIX" \
    0 \
    -b "$DTI_SHELL" \
    -obv "$DWI_BVECS"




# ------------------------------
# Verify selected diffusion outputs
# ------------------------------
for file in \
    "$DTI_DATA_PREFIX.nii.gz" \
    "$DTI_DATA_PREFIX.bval" \
    "$DTI_DATA_PREFIX.bvec"
do

    if [[ ! -s "$file" || ! -r "$file" ]]; then
        echo "ERROR: Selected diffusion output missing or unreadable: $file" >&2
        exit 1
    fi

done

N_VOLUMES="$(fslval "$DTI_DATA_PREFIX.nii.gz" dim4)"
N_BVALS="$(wc -w < "$DTI_DATA_PREFIX.bval")"
N_BVECS="$(wc -w < "$DTI_DATA_PREFIX.bvec")"

echo "Original volumes: $(fslval "$DWI_DATA" dim4)"
echo "Selected volumes: $N_VOLUMES"
echo "Selected b-values: $N_BVALS"
echo "Selected b-vector components: $N_BVECS"

# Verify one b-value for each diffusion volume
if (( N_VOLUMES != N_BVALS )); then
    echo "ERROR: Number of b-values does not match selected volumes." >&2
    exit 1
fi

# Verify three b-vector components for each diffusion volume
if (( N_BVECS != 3 * N_VOLUMES )); then
    echo "ERROR: Number of b-vector components does not match selected volumes." >&2
    exit 1
fi

echo "PASS: Diffusion volume and gradient counts match."




# ------------------------------
# Run diffusion tensor fitting
# ------------------------------
echo ""
echo "===== Running DTIFIT ====="

# Define required DTIFIT arguments
DTIFIT_ARGS=(
    -k "$DTI_DATA_PREFIX.nii.gz"
    -m "$BEDPOSTX_MASK"
    -r "$DTI_DATA_PREFIX.bvec"
    -b "$DTI_DATA_PREFIX.bval"
    -o "$DTI_OUTPUT_PREFIX"
)

# Select tensor-fitting method
case "$DTI_FIT_METHOD" in

    OLS)
        echo "Using ordinary least squares."
        ;;

    WLS)
        echo "Using weighted least squares."
        DTIFIT_ARGS+=(--wls)
        ;;

    *)
        echo "ERROR: Unknown fitting method: $DTI_FIT_METHOD" >&2
        exit 1
        ;;

esac

# Execute diffusion tensor fitting
dtifit "${DTIFIT_ARGS[@]}"

echo "PASS: DTIFIT completed."




# ------------------------------
# Verify diffusion tensor outputs
# ------------------------------
for metric in FA MD L1 L2 L3 V1 V2 V3 MO S0; do

    file="${DTI_OUTPUT_PREFIX}_${metric}.nii.gz"

    if [[ ! -s "$file" || ! -r "$file" ]]; then
        echo "ERROR: Missing or unreadable DTIFIT output: $metric" >&2
        exit 1
    fi

done




# ------------------------------
# Display FA map statistics
# ------------------------------
echo ""
echo "===== FA map statistics ====="

echo "FA range (inside brain mask):"
fslstats "${DTI_OUTPUT_PREFIX}_FA.nii.gz" \
    -k "$BEDPOSTX_MASK" -R

echo "Mean FA (inside brain mask):"
fslstats "${DTI_OUTPUT_PREFIX}_FA.nii.gz" \
    -k "$BEDPOSTX_MASK" -m




# ------------------------------
# Perform diffusion tensor QC
# ------------------------------
echo ""
echo "===== Running diffusion tensor QC ====="

python3 -u "$SCRIPT_DIR/check_diffusion_tensor_fit.py" \
    "$DTI_OUTPUT_PREFIX" \
    "$BEDPOSTX_MASK"

echo "PASS: Diffusion tensor QC completed."




# ------------------------------
# Completion
# ------------------------------
echo ""
echo "PASS: All expected DTIFIT and QC outputs generated."
echo "FA map: ${DTI_OUTPUT_PREFIX}_FA.nii.gz"
echo "MD map: ${DTI_OUTPUT_PREFIX}_MD.nii.gz"
echo "Tensor-validity mask: ${DTI_OUTPUT_PREFIX}_valid_tensor_mask.nii.gz"
echo "QC report: ${DTI_OUTPUT_PREFIX}_tensor_QC.csv"
echo "Output directory: $DTI_OUTPUT_DIR"
echo "Status: PASS"
