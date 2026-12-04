
#!/usr/bin/env bash
set -euo pipefail

# ==============================
# Check Existing Probtrackx Outputs
# ==============================
# Read-only validation of all ROI results and tracking parameters.
#
# Normal exit codes:
#   0 = All outputs reusable
#  10 = Outputs absent, partially complete, or settings changed
#  11 = Invalid/corrupt output structure
#
# Optional --plan:
# Print NEW, RESUME, or RESET followed by ROI labels to process.


# ------------------------------
# Load configuration and shared tracking paths
# ------------------------------
SUBJECT_ID="${1:?Subject required}"
VISIT_ID="${2:?Visit required}"
CONFIG_PATH="${3:?Configuration required}"
MODE="${4:---check}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

source "$CONFIG_PATH"
source "$SCRIPT_DIR/probtrackx_common.sh"

load_probtrackx_rois || exit 11

case "$MODE" in
    --check|--plan) ;;
    *)
        echo "ERROR: Invalid checker mode: $MODE" >&2
        exit 11
        ;;
esac


# ------------------------------
# Prepare all ROI labels for a new or reset run
# ------------------------------
plan_all() {
    printf '%s\n' "$1"
    printf '%s\n' "${ROI_LABELS[@]}"
}


# ------------------------------
# Check output directory and recorded settings
# ------------------------------
if [[ ! -e "$TRACT_OUTPUT_DIR" ]]; then

    if [[ "$MODE" == "--plan" ]]; then
        plan_all NEW
        exit 0
    fi

    echo "INFO: No Probtrackx outputs found." >&2
    exit 10
fi

if [[ ! -d "$TRACT_OUTPUT_DIR" || -L "$TRACT_OUTPUT_DIR" ]]; then
    echo "ERROR: Invalid tractography output path: $TRACT_OUTPUT_DIR" >&2
    exit 11
fi

# Different settings or targets invalidate the entire previous run.
if [[ ! -s "$TRACT_OUTPUT_DIR/run_settings.txt" ||
      ! -s "$TARGET_LIST" ]] ||
   [[ "$(cat "$TRACT_OUTPUT_DIR/run_settings.txt")" != "$RUN_SETTINGS" ]] ||
   [[ "$(cat "$TARGET_LIST")" != "$(printf '%s\n' "${TARGET_MASKS[@]}")" ]]; then

    if [[ "$MODE" == "--plan" ]]; then
        plan_all RESET
        exit 0
    fi

    echo "INFO: Settings or target list changed; regenerating all ROIs." >&2
    exit 10
fi


# ------------------------------
# Check individual seed ROI outputs
# ------------------------------
pending=()
completed=0

for label in "${ROI_LABELS[@]}"; do
    seed_dir="$TRACT_OUTPUT_DIR/ROI_${label}"

    if [[ ! -e "$seed_dir" ]]; then
        pending+=("$label")
        continue
    fi

    if [[ ! -d "$seed_dir" || -L "$seed_dir" ]]; then
        echo "ERROR: Invalid seed directory: $seed_dir" >&2
        exit 11
    fi

    if [[ -e "$seed_dir/COMPLETE" ]]; then

        if ! complete_seed_outputs "$seed_dir"; then
            echo "ERROR: ROI $label marked COMPLETE but outputs are incomplete." >&2
            exit 11
        fi

        completed=$((completed + 1))

    else
        pending+=("$label")
    fi
done


# ------------------------------
# Return work plan or validation status
# ------------------------------
if [[ "$MODE" == "--plan" ]]; then
    printf '%s\n' RESUME

    if (( ${#pending[@]} > 0 )); then
        printf '%s\n' "${pending[@]}"
    fi

    exit 0
fi

if (( ${#pending[@]} == 0 )); then
    echo "PASS: All ${#ROI_LABELS[@]} seed ROIs reusable."
    exit 0
fi

echo "INFO: $completed/${#ROI_LABELS[@]} complete; ${#pending[@]} need processing." >&2
exit 10
