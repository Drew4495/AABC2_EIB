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
# To run QC for raw SC
# ============================================================

conda activate AABC2_EIB

# Define participant and visit
SUBJECT_ID="HCA6000030"
VISIT_ID="V1"

# Define root directories
PROJECT_ROOT="/Users/apburns2/Codebook/Projects/AABC2_EIB"
SCRIPTS_ROOT="$PROJECT_ROOT/scripts"
DATA_ROOT="/Volumes/DOMDATA/HOME/aburns/data/AABC2_BALSA_WUSTL"

# Define tractography configuration
ATLAS_NAME="DK_ASEG"
FA_RESTRICTION="FA_seed_target"
DISTANCE_WEIGHTING="unweighted"

# Define configuration subpath
SC_SUBPATH="$SUBJECT_ID/$VISIT_ID/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

# Define structural connectome input directory (mapped drive)
SC_DIR="$DATA_ROOT/derivatives/$SUBJECT_ID/$VISIT_ID/structural_connectomes/$ATLAS_NAME/$FA_RESTRICTION/$DISTANCE_WEIGHTING"

# Define QC script and output directory (local)
QC_SC_RAW_SCRIPT="$SCRIPTS_ROOT/qc/QC_SC_raw.py"
QC_OUTPUT_DIR="$PROJECT_ROOT/qc/raw_SC/$SC_SUBPATH"

# Run raw structural connectome QC
python "$QC_SC_RAW_SCRIPT" \
    --raw-sc "$SC_DIR/SC_raw_directed.csv" \
    --roi-metadata "$SC_DIR/roi_metadata.csv" \
    --output-dir "$QC_OUTPUT_DIR"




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
# RUN PER ROI TRACTOGRAPHY FOR ALL ROIs
# ============================================================
SUBJECT_ID="HCA6000030"
VISIT_ID="V1"

SCRIPT="/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/tractography/run_all_rois_tractogram.sh"

caffeinate -i bash "$SCRIPT" "$SUBJECT_ID" "$VISIT_ID"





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
