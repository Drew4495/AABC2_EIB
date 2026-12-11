# ============================================================
# To run pipeline in terminal
# ============================================================
SUBJECT_ID="HCA6000030"
VISIT_ID="V1"
CONFIG_PATH="/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/config/config_common.sh"

caffeinate -i bash MASTER_pipeline_AABC2_bedpostx_to_SC.sh \
    "$SUBJECT_ID" \
    "$VISIT_ID" \
    "$CONFIG_PATH"



# ============================================================
# To run QC for normalized SCs
# ============================================================
# Define subject, visit, and configuration
SUBJECT_ID="HCA6000030"
VISIT_ID="V1"
CONFIG_PATH="/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/config/config_common.sh"

# Define project directories
PROJECT_ROOT="/Users/apburns2/Codebook/Projects/AABC2_EIB"
SCRIPTS_ROOT="$PROJECT_ROOT/scripts"

export PROJECT_ROOT SCRIPTS_ROOT

# Run scientific QC for all normalized SC matrices
bash "$SCRIPTS_ROOT/qc/run_QC_SC_normalized_all.sh" \
    "$SUBJECT_ID" \
    "$VISIT_ID" \
    "$CONFIG_PATH"




# ============================================================
# RUN WHOLE-BRAIN TRACTOGRAPHY FOR VISUALIZATION
# ============================================================
# Subject and visit
SUBJECT_ID="HCA6000030"
VISIT_ID="V1"

# Project configuration
CONFIG_PATH="/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/config/config_common.sh"

# Standalone tractography script
SCRIPT="/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/pipelines/pipeline_AABC2_bedpostx_to_SC/tractography_whole_brain/tractography_whole_brain.sh"

# Load configuration to inspect the whole-brain FA seed mask.
source "$CONFIG_PATH"

# Show the number of FA seed voxels.
echo "FA seed mask:"
fslstats "$FA_MASK" -V

# Run whole-brain Probtrackx followed by fsl_streamlines.
# Prevent the Mac from sleeping during execution.
caffeinate -i bash "$SCRIPT" "$SUBJECT_ID" "$VISIT_ID" "$CONFIG_PATH"
