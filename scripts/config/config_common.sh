# ------------------------------------------------------------
# Pipeline stage execution modes
# ------------------------------------------------------------
# SKIP  = Do not execute the stage
# AUTO  = Reuse valid outputs when supported; otherwise execute
# FORCE = Request regeneration regardless of existing outputs

DIFFUSION_MODELING_MODE="SKIP"
ATLAS_PREP_MODE="AUTO"
FA_THRESHOLD_MODE="AUTO"
FA_SENSITIVITY_MODE="SKIP"
TRACT_MASKS_MODE="AUTO"
TRACTOGRAPHY_MODE="AUTO"




# --------------------------------------------
# Optional Booleans
# --------------------------------------------
# Diffusion-related
RUN_DIFFUSION_MODELING=false
RUN_FA_SENSITIVITY_ANALYSIS=false
CREATE_FA_THRESHOLD_MASK=false
PLOT_FA_SENSITIVITY=true

# Tractography related
CREATE_TRACTOGRAPHY_MASKS=true
RUN_TRACTOGRAPHY=true
CREATE_TRACTOGRAM=false # Optional tractogram generation (.trk file) for each seed roi.

# Reusing existing outputs - KEEP TRUE UNLESS YOU WANT TO RE-RUN SPECIFIC STEPS
# - indicates that the pipeline should skip steps that have already been completed and use existing outputs.
REUSE_EXISTING_ATLAS_PREP_WHEN_POSSIBLE=true # Atlas prep = resampling anatomical atlas into diffusion space.
#REUSE_EXISTING_DTI_FIT_WHEN_POSSIBLE=true # DTI fitting = diffusion tensor modeling.
#REUSE_EXISTING_TRACTOGRAPHY_MASKS_WHEN_POSSIBLE=true # Tractography masks = seed,




# --------------------------------------------
# Pipeline script selection
# --------------------------------------------
CHECK_INPUTS_SCRIPT="pipelines/pipeline_AABC2_bedpostx_to_SC/check_inputs.sh"

DIFFUSION_MODELING_SCRIPT="diffusion_modeling/run_dtifit.sh"
CHECK_DTI_OUTPUTS_SCRIPT="diffusion_modeling/check_existing_dtifit_outputs.sh"

PREPARE_ATLAS_SCRIPT="prep_atlas/resample_DK_aseg_to_subj_DWI.sh"
CHECK_ATLAS_OUTPUTS_SCRIPT="pipelines/pipeline_AABC2_bedpostx_to_SC/check_existing_atlas_and_roi_masks_in_diffusion_space.sh"

FA_THRESHOLD_SCRIPT="FA_thresholding/create_FA_threshold_mask.py"

FA_SENSITIVITY_SCRIPT="sensitivity_analyses/FA_threshold_sensitivity_analysis.py"
CHECK_FA_SENSITIVITY_OUTPUTS_SCRIPT="sensitivity_analyses/check_existing_FA_sensitivity_outputs.py"

PREPARE_TRACTOGRAPHY_MASKS_SCRIPT="tractography/prepare_tractography_masks.py"
CHECK_TRACT_MASKS_SCRIPT="tractography/check_existing_tractography_masks.py"

CHECK_TRACTOGRAPHY_OUTPUTS_SCRIPT="tractography/check_existing_probtrackx_outputs.sh"
TRACTOGRAPHY_SCRIPT="tractography/run_probtracx_on_bedpostx_parallelmac.sh"

EXTRACT_EDGES_SCRIPT="build_connectome/extract_edges.sh"

BUILD_MATRIX_SCRIPT="connectome/build_matrix.sh"




# --------------------------------------------
# AABC2 data directories
# --------------------------------------------
DATA_ROOT="/Volumes/DOMDATA/HOME/aburns/data/AABC2_BALSA_WUSTL"

SOURCE_DIR="$DATA_ROOT/sourcedata/raw_individual_downloads"
OUTPUT_ROOT="$DATA_ROOT/derivatives"

SUBJECT_DIR="$SOURCE_DIR/$SUBJECT_ID/$VISIT_ID"

STRUCT_DIR="$SUBJECT_DIR/${SUBJECT_ID}_${VISIT_ID}_MR_StructuralRecommended"
DWI_DIR="$SUBJECT_DIR/${SUBJECT_ID}_${VISIT_ID}_MR_DiffusionRecommended"
FMRI_DIR="$SUBJECT_DIR/${SUBJECT_ID}_${VISIT_ID}_MR_RestFmriRecommended"




# --------------------------------------------
# Anatomical, diffusion, and atlas derived inputs
# --------------------------------------------
# Anatomical
T1_IMAGE="$STRUCT_DIR/T1w/T1w_acpc_dc_restore_brain.nii.gz"

# Diffusion
DWI_DATA="$DWI_DIR/T1w/Diffusion/data.nii.gz"
BEDPOSTX_DIR="$DWI_DIR/T1w/Diffusion.bedpostX"
BEDPOSTX_MASK="$BEDPOSTX_DIR/nodif_brain_mask.nii.gz"
BEDPOSTX_SAMPLES="$BEDPOSTX_DIR/merged"

# Atlas Choice
ATLAS_NAME="DK_ASEG"

# Atlases
#TODO: Need to simplify this to a single atlas choice and remove the others.
ATLAS_DK_ASEG="${STRUCT_DIR}/T1w/aparc+aseg.nii.gz" # Desikan-Killiany + subcortical segmentation
ATLAS_DESTRIEUX_ASEG="${STRUCT_DIR}/T1w/aparc.a2009s+aseg.nii.gz" # Destrieux (a2009s + subcortical segmentation)
ATLAS_WMPARC="${STRUCT_DIR}/T1w/wmparc.nii.gz" # FreeSurfer white matter segmentation
# ATLAS_HCP_MMP_CORTICAL_ATLAS_SOURCE= # HCP MMP cortical parcellation




# --------------------------------------------
# Output directories
# --------------------------------------------
# Subject-specific parent directory
SUBJECT_OUTPUT_DIR="$OUTPUT_ROOT/$SUBJECT_ID/$VISIT_ID"

# individual child diretories for each processing step
ATLAS_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/atlas_preparation"
ROI_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/roi_masks"
TRACTOGRAPHY_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/tractography"
SC_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/structural_connectomes"
FA_THRESHOLD_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/FA_thresholding"
FA_SENSITIVITY_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/sensitivity_analyses"
TRACTOGRAPHY_MASK_OUTPUT_DIR="$SUBJECT_OUTPUT_DIR/tractography_masks"



# --------------------------------------------
# Diffusion Modeling Parameters
# --------------------------------------------
# b-value for DTI fitting (in s/mm^2)
DTI_SHELL=1500
# Tensor fitting method: OLS or WLS
DTI_FIT_METHOD="WLS"



# --------------------------------------------
# FA Thresholding and  Sensitivity Analysis
# --------------------------------------------
### FA Thresholding  -----------------------------------------------
# Minimum FA for voxel inclusion (0–1, inclusive).
FA_THRESHOLD=0.18

### FA sensitivity analysis ----------------------------------------------
# FA thresholds to evaluate (0–1, inclusive).
# Only voxels with valid tensor estimates are considered.
FA_THRESHOLDS=(0.00 0.10 0.15 0.18 0.20 0.25 0.30)
# Threshold for detailed ROI retention reporting.
# Must be included in FA_THRESHOLDS; does not affect tractography.
FA_FOCUS_THRESHOLD=0.18



# --------------------------------------------
# Tractography parameters
# --------------------------------------------
# FA Restriction Conditions (baseline - no FA restriction,
# FA_seed - seed mask is FA restricted,
# FA_target - target mask is FA restricted,
# FA_seed_target - both seed and target masks are FA restricted,
# FA_full - seed, target, and tracking domain are all FA restricted)
FA_RESTRICTION=FA_seed_target

# ProbtrackX parameters
NUM_SAMPLES=5000 # Liang does 1000 but says 5000 is a reasonable alternative but just takes longer
MAX_STEPS=2000 # Liang does 500
STEP_LENGTH=0.5
CURVATURE_THRESHOLD=0.2
FIBER_THRESHOLD=0.01
LOOP_CHECK=true
DISTANCE_THRESHOLD=0
TRACTOGRAPHY_RANDOM_SEED=42
DISTANCE_WEIGHTING=unweighted # unweighted distance_weighted (--pd)

# Number of seed ROIs to process concurrently for tractography.
MAX_PARALLEL_ROIS=2



