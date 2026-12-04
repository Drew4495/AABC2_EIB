#!/usr/bin/env bash
set -euo pipefail


# ==============================
# Run ProbtrackX Using BedpostX Samples (Parallel)
# ==============================
# Purpose:
# Perform probabilistic tractography from each DK + aseg seed ROI to all
# 82 anatomical classification targets using BedpostX fiber samples.
#
# This script only performs the ROI calculations requested by the master.
# It does NOT decide SKIP / AUTO / FORCE or choose which ROIs to reuse.
# The master supplies a work plan generated from the output validator.
#
# Usage:
# bash run_probtracx_on_bedpostx_parallelmac.sh \
#     SUBJECT_ID VISIT_ID CONFIG_PATH --plan WORK_PLAN_FILE
#
# Work-plan first line:
#   NEW    = no existing run; create a new output directory
#   RESUME = settings match; process only the listed unfinished ROIs
#   RESET  = archive previous results and recalculate all listed ROIs
# Subsequent lines contain one numeric ROI label per line.
#
# TODO: Generalize atlas paths and ROI count after DK + aseg validation.




# ------------------------------
# Set variables, directories, and load configuration
# ------------------------------
SUBJECT_ID="${1:?Subject ID required}"
VISIT_ID="${2:?Visit ID required}"
CONFIG_PATH="${3:?Configuration file required}"

# The work plan is supplied by the master. Do not generate one here:
# choosing which outputs to reuse is the master's responsibility.
if [[ "${4:-}" != "--plan" || -z "${5:-}" || $# -ne 5 ]]; then
    echo "Usage: $0 SUBJECT VISIT CONFIG --plan PLAN_FILE" >&2
    exit 1
fi
PLAN_FILE="$5"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -r "$CONFIG_PATH" || ! -s "$PLAN_FILE" ]]; then
    echo "ERROR: Missing/unreadable configuration or work plan." >&2
    exit 1
fi

source "$CONFIG_PATH"

# Shared helper defines the exact seed/target paths and output directories
# used by BOTH the read-only validator and this processing script.
# It also defines load_probtrackx_rois() and complete_seed_outputs().
source "$SCRIPT_DIR/probtrackx_common.sh"

load_probtrackx_rois




# ------------------------------
# Initialize stage logging
# ------------------------------
# When invoked by the master, write detailed execution messages to
# tractography.log. The master's pipeline.log captures the same messages.
# Individual ProbtrackX commands also write their own console logs.
if [[ -n "${RUN_LOG_DIR:-}" ]]; then
    mkdir -p "$RUN_LOG_DIR"
    exec > >(tee -a "$RUN_LOG_DIR/tractography.log") 2>&1
fi




# ------------------------------
# Verify required input files, software, and configuration
# ------------------------------
# Validate the maximum number of simultaneous ROI jobs before launching any.
if [[ ! "$MAX_PARALLEL_ROIS" =~ ^[1-9][0-9]*$ ]]; then
    echo "ERROR: MAX_PARALLEL_ROIS must be a positive integer." >&2
    exit 1
fi

# Check settings that control optional processing flags.
for setting in "$LOOP_CHECK" "$CREATE_TRACTOGRAM"; do
    if [[ "$setting" != "true" && "$setting" != "false" ]]; then
        echo "ERROR: Boolean settings must be true or false." >&2
        exit 1
    fi
done

# Converting pathway outputs into .trk tractograms remains a separate,
# deferred feature; its helper has not been adapted to this output layout.
if [[ "$CREATE_TRACTOGRAM" == "true" ]]; then
    echo "ERROR: Tractogram conversion is not yet supported here." >&2
    exit 1
fi

if ! command -v probtrackx2 >/dev/null 2>&1; then
    echo "ERROR: probtrackx2 not found in PATH." >&2
    exit 1
fi

# Check the selected tracking mask and every ROI seed/target mask.
# 'load_probtrackx_rois' has already established the expected 82 ROIs.
for input in "$ROI_MANIFEST" "$TRACK_MASK" \
    "${SEED_MASKS[@]}" "${TARGET_MASKS[@]}"; do
    if [[ ! -s "$input" ]]; then
        echo "ERROR: Missing or empty tractography input: $input" >&2
        exit 1
    fi
done

# BedpostX's posterior orientation distributions are represented by
# theta, phi, and fiber-fraction samples for each modeled fiber population.
for fiber in 1 2 3; do
    for parameter in th ph f; do
        sample_file="${BEDPOSTX_SAMPLES}_${parameter}${fiber}samples.nii.gz"
        if [[ ! -s "$sample_file" ]]; then
            echo "ERROR: Missing BedpostX sample: $sample_file" >&2
            exit 1
        fi
    done
done




# ------------------------------
# Read and validate the master's ROI work plan
# ------------------------------
# The first line specifies whether this is a NEW, RESUME, or RESET session.
# Remaining lines specify exactly which seed ROI labels to process.
PLAN_MODE="$(head -n 1 "$PLAN_FILE")"

case "$PLAN_MODE" in
    NEW|RESUME|RESET) ;;
    *) echo "ERROR: Invalid work-plan action: $PLAN_MODE" >&2; exit 1 ;;
esac

SEEDS_TO_RUN=()
seen_labels=" "

# Read from line 2 onward; the first line is the session action.
while IFS= read -r label; do
    [[ -n "$label" ]] || continue

    # Reject malformed or repeated labels. Duplicates would otherwise risk
    # launching two ProbtrackX processes into the same ROI output directory.
    if [[ ! "$label" =~ ^[0-9]+$ || "$seen_labels" == *" $label "* ]]; then
        echo "ERROR: Invalid or duplicate ROI label in plan: $label" >&2
        exit 1
    fi

    # Every planned label must correspond to a known anatomical seed ROI.
    known=false
    for expected_label in "${ROI_LABELS[@]}"; do
        if [[ "$label" == "$expected_label" ]]; then
            known=true
            break
        fi
    done
    if [[ "$known" != "true" ]]; then
        echo "ERROR: Unknown ROI label in plan: $label" >&2
        exit 1
    fi

    SEEDS_TO_RUN+=("$label")
    seen_labels+="$label "
done < <(tail -n +2 "$PLAN_FILE")

if (( ${#SEEDS_TO_RUN[@]} == 0 )); then
    echo "ERROR: No ROI labels supplied in work plan." >&2
    exit 1
fi

# NEW and RESET always represent a full recalculation. RESUME can contain
# only the unfinished subset (e.g., 7 remaining ROIs out of 82).
if [[ "$PLAN_MODE" != "RESUME" && \
      ${#SEEDS_TO_RUN[@]} -ne ${#ROI_LABELS[@]} ]]; then
    echo "ERROR: NEW/RESET plans must include all ${#ROI_LABELS[@]} ROIs." >&2
    exit 1
fi

echo "===== ProbtrackX execution ====="
echo "Subject: $SUBJECT_ID"
echo "Visit: $VISIT_ID"
echo "FA restriction: $FA_RESTRICTION"
echo "Distance weighting: $DISTANCE_WEIGHTING"
echo "Tracking mask: $TRACK_MASK"
echo "Work-plan action: $PLAN_MODE"
echo "Seed ROIs requested: ${#SEEDS_TO_RUN[@]}/${#ROI_LABELS[@]}"
echo "Concurrent ROI workers: $MAX_PARALLEL_ROIS"
echo "Output directory: $TRACT_OUTPUT_DIR"




# ------------------------------
# Prepare the tractography output directory
# ------------------------------
# NEW:    Require an absent output tree, then create it.
# RESUME: Require matching settings and target list in the existing tree.
# RESET:  Move the old tree to a named backup before creating a fresh one.
#
# These actions implement the master's work plan; they do not decide whether
# previous results should be reused. No old outputs are silently mixed into
# a new run with different settings.
BACKUP_PATH=""
PREVIOUS_BACKUPS=""

case "$PLAN_MODE" in
    NEW)
        if [[ -e "$TRACT_OUTPUT_DIR" || -L "$TRACT_OUTPUT_DIR" ]]; then
            echo "ERROR: NEW plan requires an absent output directory." >&2
            exit 1
        fi
        ;;

    RESUME)
        if [[ ! -d "$TRACT_OUTPUT_DIR" || -L "$TRACT_OUTPUT_DIR" ]]; then
            echo "ERROR: RESUME requires an existing output directory." >&2
            exit 1
        fi

        # Guard against the configuration changing after the work plan was made.
        if [[ ! -s "$TRACT_OUTPUT_DIR/run_settings.txt" ||
              "$(cat "$TRACT_OUTPUT_DIR/run_settings.txt")" != "$RUN_SETTINGS" ]]; then
            echo "ERROR: RESUME settings no longer match the requested run." >&2
            exit 1
        fi

        # Classification targets must match the current ROI list and order.
        if [[ ! -s "$TARGET_LIST" ||
              "$(cat "$TARGET_LIST")" != "$(printf '%s\n' "${TARGET_MASKS[@]}")" ]]; then
            echo "ERROR: RESUME target list does not match the current ROIs." >&2
            exit 1
        fi
        ;;

    RESET)
        if [[ -e "$TRACT_OUTPUT_DIR" || -L "$TRACT_OUTPUT_DIR" ]]; then
            if [[ ! -d "$TRACT_OUTPUT_DIR" || -L "$TRACT_OUTPUT_DIR" ]]; then
                echo "ERROR: Cannot archive an invalid output directory." >&2
                exit 1
            fi

            # Keep references to older backups from previously interrupted resets.
            if [[ -s "$TRACT_OUTPUT_DIR/previous_output_backups.txt" ]]; then
                PREVIOUS_BACKUPS="$(cat "$TRACT_OUTPUT_DIR/previous_output_backups.txt")"
            fi

            BACKUP_PATH="${TRACT_OUTPUT_DIR}.backup.$(date '+%Y%m%d_%H%M%S').$$"
            mv "$TRACT_OUTPUT_DIR" "$BACKUP_PATH"
            echo "Previous outputs archived: $BACKUP_PATH"
        fi
        ;;
esac

# NEW and RESET record a clean settings/targets definition. In RESUME the
# original settings and list remain untouched, so completed ROIs keep their
# provenance and future AUTO validation remains consistent.
if [[ "$PLAN_MODE" != "RESUME" ]]; then
    mkdir -p "$TRACT_OUTPUT_DIR"
    printf '%s\n' "$RUN_SETTINGS" > "$TRACT_OUTPUT_DIR/run_settings.txt"
    printf '%s\n' "${TARGET_MASKS[@]}" > "$TARGET_LIST"

    # Backup paths are retained until all 82 newly calculated ROIs finish.
    if [[ -n "$BACKUP_PATH" ]]; then
        if [[ -n "$PREVIOUS_BACKUPS" ]]; then
            printf '%s\n' "$PREVIOUS_BACKUPS" > "$TRACT_OUTPUT_DIR/previous_output_backups.txt"
        fi
        printf '%s\n' "$BACKUP_PATH" >> "$TRACT_OUTPUT_DIR/previous_output_backups.txt"
    fi
fi




# ------------------------------
# Configure ProbtrackX output and tracking options
# ------------------------------
# --opd:      Save a voxelwise pathway-distribution image (fdt_paths.nii.gz).
# --opathdir: Save average local pathway directions for visualization.
# --os2t:     Save one seed-voxel classification image for EACH target ROI.
PROBTRACKX_OPTIONS=(--opd --opathdir --os2t)

# Optional rejection of streamlines that loop back on themselves.
if [[ "$LOOP_CHECK" == "true" ]]; then
    PROBTRACKX_OPTIONS+=(--loopcheck)
fi

# Optional distance weighting of the pathway distribution (--pd).
if [[ "$DISTANCE_WEIGHTING" == "distance_weighted" ]]; then
    PROBTRACKX_OPTIONS+=(--pd)
fi




# ------------------------------
# Process one seed ROI
# ------------------------------
# The worker receives a numeric anatomical label, finds its seed mask,
# creates its own ROI-specific directory, runs ProbtrackX, and verifies
# the generated files. Each worker writes only to its own directory.
run_one_seed() {
    local label="$1"
    local i seed_mask seed_output_dir random_seed
    local start_epoch end_epoch elapsed status target_count target_label

    # Match the ROI label against the same manifest ordering used for targets.
    for ((i=0; i<${#ROI_LABELS[@]}; i++)); do
        if [[ "${ROI_LABELS[i]}" == "$label" ]]; then
            break
        fi
    done
    seed_mask="${SEED_MASKS[i]}"
    seed_output_dir="$TRACT_OUTPUT_DIR/ROI_${label}"

    # Give each seed ROI a reproducible but different random seed.
    # This is used for sampling BedpostX orientation distributions.
    random_seed=$((TRACTOGRAPHY_RANDOM_SEED + label))

    # A RESUME work plan may designate an ROI whose previous attempt was
    # interrupted. Remove only that ROI's incomplete directory so FSL does
    # not mix new files with partial files from the earlier attempt.
    # Completed ROI directories are protected; replacing them requires RESET.
    if [[ -e "$seed_output_dir" || -L "$seed_output_dir" ]]; then
        if [[ ! -d "$seed_output_dir" || -L "$seed_output_dir" ||
              -e "$seed_output_dir/COMPLETE" ]]; then
            echo "ERROR: Cannot replace completed/invalid ROI $label without RESET." >&2
            return 1
        fi
        rm -rf -- "$seed_output_dir"
    fi

    mkdir -p "$seed_output_dir"

    # Save start time before launching FSL; a running ROI can be monitored
    # even if the terminal disconnects. Save elapsed time after completion.
    start_epoch="$(date +%s)"
    printf 'roi=%s\nstart=%s\nstart_epoch=%s\nstatus=RUNNING\n' \
        "$label" "$(date '+%Y-%m-%d %H:%M:%S')" "$start_epoch" \
        > "$seed_output_dir/timing.txt"

    # One ProbtrackX invocation seeds every voxel in this ROI and evaluates
    # all classification targets listed in the shared targets.txt file.
    # Output/error from FSL go into this ROI's probtrackx_console.log.
    # All scientifically important options remain configurable.
    if probtrackx2 \
        -x "$seed_mask" \
        -s "$BEDPOSTX_SAMPLES" \
        -m "$TRACK_MASK" \
        --targetmasks="$TARGET_LIST" \
        --dir="$seed_output_dir" \
        --forcedir \
        -P "$NUM_SAMPLES" \
        -S "$MAX_STEPS" \
        --steplength="$STEP_LENGTH" \
        -c "$CURVATURE_THRESHOLD" \
        --fibthresh="$FIBER_THRESHOLD" \
        --distthresh="$DISTANCE_THRESHOLD" \
        --rseed="$random_seed" \
        "${PROBTRACKX_OPTIONS[@]}" \
        -o fdt_paths \
        > "$seed_output_dir/probtrackx_console.log" 2>&1; then

        status="SUCCESS"

        # Validate processing outputs (NOT reuse). A successful FSL exit code
        # alone does not guarantee that the files we need were written.
        # fdt_paths:          path distribution in the tracking domain
        # fdt_paths_localdir: local orientations saved by --opathdir
        # waytotal:           number of accepted pathways (text output)
        if [[ ! -s "$seed_output_dir/fdt_paths.nii.gz" ||
              ! -s "$seed_output_dir/fdt_paths_localdir.nii.gz" ||
              ! -s "$seed_output_dir/waytotal" ]]; then
            status="FAILED_OUTPUTS"
        fi

        # Check EVERY named target, not merely the total file count.
        # Expected names differ between anatomical and FA-restricted targets.
        for target_label in "${ROI_LABELS[@]}"; do
            if [[ ! -s "$seed_output_dir/seeds_to_${TARGET_PREFIX}${target_label}.nii.gz" ]]; then
                status="FAILED_OUTPUTS"
            fi
        done

        # Also reject an unexpected number of target classification outputs.
        target_count="$(find "$seed_output_dir" -maxdepth 1 -type f \
            -name 'seeds_to_*.nii.gz' | wc -l | tr -d '[:space:]')"
        if (( target_count != ${#ROI_LABELS[@]} )); then
            status="FAILED_OUTPUTS"
        fi
    else
        status="FAILED_PROBTRACKX"
    fi

    # Record what happened even if FSL failed. Only fully verified results
    # receive a COMPLETE marker, which the next AUTO validation can trust.
    end_epoch="$(date +%s)"
    elapsed=$((end_epoch - start_epoch))
    printf 'end=%s\nend_epoch=%s\nelapsed_seconds=%s\nfinal_status=%s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" "$end_epoch" "$elapsed" "$status" \
        >> "$seed_output_dir/timing.txt"

    if [[ "$status" != "SUCCESS" ]]; then
        return 1
    fi

    printf 'completed\n' > "$seed_output_dir/COMPLETE"
}




# ------------------------------
# ProbtrackX command reference
# ------------------------------
# -x             Seed ROI; launch samples from every seed voxel.
# -s             BedpostX posterior fiber-sample filename prefix.
# -m             Tracking domain; streamlines cannot propagate outside it.
# --targetmasks  Text file containing the complete list of classification ROIs.
# --dir          Output directory for the current seed ROI.
# --forcedir     Use exactly that output directory (no renamed + suffix).
# -P             Number of streamline attempts from each seed voxel.
# -S             Maximum number of propagation steps per attempt.
# --steplength   Distance advanced per step, in millimeters.
# -c             Cosine threshold controlling allowed turning curvature.
# --fibthresh    Minimum relevant fiber-fraction threshold.
# --distthresh   Minimum pathway length allowed by ProbtrackX.
# --rseed        Seed for random posterior sampling, distinct for each ROI.
# --opd          Save voxelwise path-distribution output.
# --opathdir     Save local pathway direction estimates.
# --os2t         Save seed-to-target classification images, one per target.
# --loopcheck    Exclude pathways that loop back on themselves.
# --pd           Distance-weight pathway distribution.
# -o fdt_paths   Output basename for pathway-distribution files.




# ------------------------------
# Monitor simultaneous workers and record progress
# ------------------------------
# The *parent* shell starts multiple ROI workers with '&'. Workers write
# separate ROI directories, while only the parent writes progress.log.
# This prevents the worker processes from writing conflicting log entries.
PROGRESS_LOG="$TRACT_OUTPUT_DIR/progress.log"
RUN_START_EPOCH="$(date +%s)"

# Parallel arrays: each element represents one currently active worker.
# ACTIVE_PIDS[k]   = process ID of that background worker
# ACTIVE_LABELS[k] = ROI label being processed by that worker
# ACTIVE_STARTS[k] = launch time, used for progress reporting
ACTIVE_PIDS=()
ACTIVE_LABELS=()
ACTIVE_STARTS=()

COMPLETED=0
FAILED=0

# Append timestamped progress messages to the terminal and progress.log.
log_progress() {
    printf '[%s] %s\n' \
        "$(date '+%Y-%m-%d %H:%M:%S')" "$1" | tee -a "$PROGRESS_LOG"
}

# Identify workers that have finished. 'jobs -pr' lists running background
# job PIDs; 'wait PID' collects a finished worker's actual exit status.
# Remove finished jobs from the active arrays to free worker slots.
collect_finished_jobs() {
    local running_pids pid label started j
    local -a keep_pids=() keep_labels=() keep_starts=()

    running_pids="$(jobs -pr)"

    for ((j=0; j<${#ACTIVE_PIDS[@]}; j++)); do
        pid="${ACTIVE_PIDS[j]}"
        label="${ACTIVE_LABELS[j]}"
        started="${ACTIVE_STARTS[j]}"

        if printf '%s\n' "$running_pids" | grep -qx "$pid"; then
            # Still running: retain this worker in our active lists.
            keep_pids+=("$pid")
            keep_labels+=("$label")
            keep_starts+=("$started")
        else
            # Finished: collect exit status and record success/failure.
            if wait "$pid"; then
                COMPLETED=$((COMPLETED + 1))
                log_progress "DONE ROI $label | elapsed $(($(date +%s) - started))s | $COMPLETED/${#SEEDS_TO_RUN[@]} processed"
            else
                FAILED=1
                log_progress "FAILED ROI $label | inspect ROI_${label}/timing.txt and probtrackx_console.log"
            fi
        fi
    done

    # With set -u, macOS Bash 3.2 raises "unbound variable" when an empty
    # array is expanded with [@]. This occurs naturally when the last ROI
    # worker finishes. Handle the zero-worker case explicitly.
    if [[ -n "${keep_pids[0]-}" ]]; then
        ACTIVE_PIDS=("${keep_pids[@]}")
        ACTIVE_LABELS=("${keep_labels[@]}")
        ACTIVE_STARTS=("${keep_starts[@]}")
    else
        ACTIVE_PIDS=()
        ACTIVE_LABELS=()
        ACTIVE_STARTS=()
    fi
}




# ------------------------------
# Launch requested seed ROIs with limited parallelism
# ------------------------------
# A background worker is started for each label in the master's work plan.
# Only MAX_PARALLEL_ROIS workers may run simultaneously. When all worker
# slots are occupied, the parent waits for a job to finish before starting
# another ROI. This limits CPU/memory pressure on the local machine.
log_progress "SESSION START | ${#SEEDS_TO_RUN[@]} requested ROIs | workers=$MAX_PARALLEL_ROIS"

for label in "${SEEDS_TO_RUN[@]}"; do

    # Wait until a worker slot is available (or a worker reports failure).
    while (( ${#ACTIVE_PIDS[@]} >= MAX_PARALLEL_ROIS )); do
        collect_finished_jobs

        if (( FAILED != 0 )); then
            break
        fi
        if (( ${#ACTIVE_PIDS[@]} >= MAX_PARALLEL_ROIS )); then
            sleep 1
        fi
    done

    # Stop launching NEW ROIs on failure; already running workers are
    # allowed to finish and will be collected by the final wait loop.
    if (( FAILED != 0 )); then
        break
    fi

    # '&' runs this seed worker in the background. '$!' retrieves its PID.
    run_one_seed "$label" &
    ACTIVE_PIDS+=("$!")
    ACTIVE_LABELS+=("$label")
    ACTIVE_STARTS+=("$(date +%s)")

    log_progress "START ROI $label | active=${#ACTIVE_PIDS[@]}/$MAX_PARALLEL_ROIS"
done

# Drain remaining active workers before reporting the session result.
while (( ${#ACTIVE_PIDS[@]} > 0 )); do
    collect_finished_jobs
    if (( ${#ACTIVE_PIDS[@]} > 0 )); then
        sleep 1
    fi
done




# ------------------------------
# Verify final results and summarize runtime
# ------------------------------
TOTAL_SECONDS=$(( $(date +%s) - RUN_START_EPOCH ))

if (( FAILED != 0 )); then
    log_progress "SESSION FAILED | $COMPLETED processed | total=${TOTAL_SECONDS}s"
    exit 1
fi

# FAST FINAL CHECK:
# run_one_seed() has already verified every new output file before writing
# COMPLETE. On RESUME, previous completed ROIs have been trusted by the
# master's AUTO validator. Here we only confirm that all expected ROIs
# have their COMPLETE marker, avoiding 82 x 82 network file checks again.
for label in "${ROI_LABELS[@]}"; do
    if [[ ! -s "$TRACT_OUTPUT_DIR/ROI_${label}/COMPLETE" ]]; then
        log_progress "ERROR: ROI $label has no valid COMPLETE marker."
        exit 1
    fi
done

log_progress "SESSION COMPLETE | all ${#ROI_LABELS[@]} ROIs marked complete | processed=$COMPLETED | total=${TOTAL_SECONDS}s"




# ------------------------------
# Clean up backups after successful full verification
# ------------------------------
# RESET keeps previous results in a separate backup while new jobs run.
# Delete backups ONLY after all 82 new ROI outputs have been validated.
# If the session fails or is interrupted, backups remain available.
if [[ -s "$TRACT_OUTPUT_DIR/previous_output_backups.txt" ]]; then

    while IFS= read -r backup_path; do
        case "$backup_path" in
            "${TRACT_OUTPUT_DIR}.backup."*)
                if [[ -d "$backup_path" && ! -L "$backup_path" ]]; then
                    rm -rf -- "$backup_path"
                    echo "Removed previous backup: $backup_path"
                fi
                ;;
            *)
                echo "WARNING: Unexpected backup path left untouched: $backup_path" >&2
                ;;
        esac
    done < "$TRACT_OUTPUT_DIR/previous_output_backups.txt"

    rm -f -- "$TRACT_OUTPUT_DIR/previous_output_backups.txt"
fi
