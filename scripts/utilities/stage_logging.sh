
#!/usr/bin/env bash

# ==============================
# Shared Stage Logging
# ==============================
# Used by independently executable processing scripts.
# The master supplies RUN_LOG_DIR when launching a stage.
# Standalone stages create their own timestamped directory.





# ------------------------------
# Initialize stage logging
# ------------------------------
start_stage_logging() {
    local stage_name="$1"

    : "${PROJECT_ROOT:?Project root is required}"
    : "${SUBJECT_ID:?Subject ID is required}"
    : "${VISIT_ID:?Visit ID is required}"

    # Create an execution directory when running independently.
    if [[ -z "${RUN_LOG_DIR:-}" ]]; then
        RUN_LOG_DIR="$PROJECT_ROOT/logs/$SUBJECT_ID/$VISIT_ID/$(date '+%Y-%m-%d_%H%M%S')_${stage_name}"
    fi

    mkdir -p "$RUN_LOG_DIR"
    export RUN_LOG_DIR

    STAGE_NAME="$stage_name"
    STAGE_LOG_FILE="$RUN_LOG_DIR/${stage_name}.log"

    # Preserve original output streams for concise status messages.
    exec 3>&1 4>&2

    printf 'START: %s | log: %s\n' "$STAGE_NAME" "$STAGE_LOG_FILE" >&3

    # Send detailed processing output into the stage log.
    exec > "$STAGE_LOG_FILE" 2>&1

    # Report final success/failure when the script exits.
    trap 'finish_stage_logging "$?"' EXIT
}





# ------------------------------
# Report completion status
# ------------------------------
finish_stage_logging() {
    local status="$1"

    if (( status == 0 )); then
        printf 'PASS: %s | log: %s\n' \
            "$STAGE_NAME" "$STAGE_LOG_FILE" >&3
    else
        printf 'ERROR: %s failed (exit %s) | log: %s\n' \
            "$STAGE_NAME" "$status" "$STAGE_LOG_FILE" >&4
    fi
}
