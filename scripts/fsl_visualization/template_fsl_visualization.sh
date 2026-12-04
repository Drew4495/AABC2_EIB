# ==============================
# FSLeyes Visualization Template - AABC2
# ==============================
# Purpose:
# Scratchpad for quickly visualizing anatomical ROIs, diffusion masks,
# and probabilistic tractography outputs in FSLeyes.
#
# Usage:
# 1. Modify the variables below.
# 2. Copy Sections 1 and 2 into Terminal (same Terminal session).
# 3. Copy or customize ONE FSLeyes command at a time.
# Do not execute the entire script; this is a reference/scratchpad.




# ------------------------------------------------------------
# COMMANDS AND FLAGS REFERENCE
# ------------------------------------------------------------
#
# FSLeyes - visualize NIfTI images:
#   fsleyes       Open images in the FSL viewer
#   -s ortho      Open orthographic view (global option: before filenames)
#   -ot mask      Display image as a colored mask (ignores intensity differences)
#   -ot volume    Display image using continuous voxel intensities
#   -ot label     Display integer-valued atlas labels with distinct colors
#   -a 50         Opacity (0 = invisible; 100 = opaque)
#   -cm hot       Volume color map (e.g., hot, red-yellow, blue)
#   -mc 1 0 0     Mask color in RGB (red=1 0 0; green=0 1 0)
#   -dr 0 5000    Volume intensity display range (minimum, maximum)
#   -ls           Use logarithmic color scaling on a volume
#   -o            Show outline only (when applied to a mask or label)
#   -h            Show command-line help
#
# fslstats - inspect voxel values numerically:
#   fslstats      Calculate image statistics
#   -R            Full intensity range (minimum, maximum)
#   -r            Robust intensity range (less sensitive to outliers)
#   -M            Mean of nonzero voxel intensities
#   -m            Mean including zero-valued voxels
#   -V            Nonzero voxel count and volume in mm^3
#   -S            Standard deviation of nonzero voxel intensities
#   -k MASK       Restrict calculations using the specified mask
#
# IMPORTANT: Flags are command-specific. For example, -V in FSLeyes
# reports the version, whereas -V in fslstats reports nonzero volume.
#
# Command structure:
#   fsleyes [global options] IMAGE1 [image1 options] IMAGE2 [image2 options] ...
#   Options after each image apply to that image, until the next image.
#   A backslash (\) at the END of a line tells the shell to continue
#   the SAME command on the next line; it is not an FSLeyes option.
#   Do not put spaces or comments after a continuation backslash.
#   Do not put blank lines or comments inside a continued command.
#   The LAST line has no backslash.
#   Use straight ASCII double quotes around paths, as shown below.
#   Put inline comments AFTER the closing quote (not inside it).
#   A forward slash (/) separates directories; it does not continue a command.


# ------------------------------------------------------------
# COPY-AND-EDIT COMMAND STRUCTURE
# ------------------------------------------------------------
# Copy this example AFTER defining the variables in Sections 1 and 2.
# Keep the background; add or remove whole overlay lines as needed.
# Every line except the final one must end with a backslash.
# Change -ot, -mc/-cm, and -a independently for each overlay.
#
# Example: FA background + seed mask + target mask + count map

# Paste Sections 1 and 2 separately before using this command.
# The backslashes are ONLY for continuing the fsleyes command.
fsleyes \
    "$FA" \
    "$SEED_FA_MASK" -ot mask -mc 0 1 0 -a 40 \
    "$TARGET_FA_MASK" -ot mask -mc 0 0 1 -a 40 \
    "$COUNT_MAP" -ot volume -cm red-yellow -a 70




# ------------------------------------------------------------
# 1. SELECT VARIABLES
# ------------------------------------------------------------
SUBJECT_ID=HCA6000030
VISIT_ID=V1

SEED_ROI=10
TARGET_ROI=17




# ------------------------------------------------------------
# 2. DEFINE FILE PATHS
# ------------------------------------------------------------
# These paths use DK + aseg, FA >= 0.18 ROI restrictions, and
# unweighted FA_seed_target tractography. Edit paths if settings change.

# Root, subject, and visit-specific output directories
DATA_ROOT="/Volumes/DOMDATA/HOME/aburns/data/AABC2_BALSA_WUSTL" # Data root directory
OUT="$DATA_ROOT/derivatives/$SUBJECT_ID/$VISIT_ID" # Subject and visit derivatives

# Diffusion related
FA="$OUT/diffusion_modeling/dti_b1500_WLS_FA.nii.gz" # Continuous FA image (not thresholded)
DIF_BRAIN_MASK="$DATA_ROOT/sourcedata/raw_individual_downloads/$SUBJECT_ID/$VISIT_ID/${SUBJECT_ID}_${VISIT_ID}_MR_DiffusionRecommended/T1w/Diffusion.bedpostX/nodif_brain_mask.nii.gz"

# Tractography related
SEED_FA_MASK="$OUT/tractography_masks/DK_ASEG/dti_b1500_WLS_FA_ge_0p18/roi_masks/FA_ROI_${SEED_ROI}.nii.gz" # FA-restricted seed ROI
TARGET_FA_MASK="$OUT/tractography_masks/DK_ASEG/dti_b1500_WLS_FA_ge_0p18/roi_masks/FA_ROI_${TARGET_ROI}.nii.gz" # FA-restricted target ROI
TRACT_DIR="$OUT/tractography/DK_ASEG/FA_seed_target/unweighted/ROI_${SEED_ROI}" # Output directory for the seed ROI
PATH_MAP="$TRACT_DIR/fdt_paths.nii.gz" # Whole pathway-visitation image for the seed
COUNT_MAP="$TRACT_DIR/seeds_to_FA_ROI_${TARGET_ROI}.nii.gz" # Target-reaching counts at seed voxels




# ------------------------------------------------------------
# 3. FSLEYES VISUALIZATION COMMANDS
# ------------------------------------------------------------
# Copy ONE complete multi-line command at a time.
# Optional: Check paths before opening FSLeyes (copy this line by itself):
ls -lh "$FA" "$DIF_BRAIN_MASK" "$SEED_FA_MASK" "$TARGET_FA_MASK" "$PATH_MAP" "$COUNT_MAP"

# A. Continuous FA image alone
fsleyes \
    "$FA"


# B. FA background + diffusion brain mask (blue)
fsleyes \
    "$FA" \
    "$DIF_BRAIN_MASK" -ot mask -mc 0 0 1 -a 40


# C. FA background + seed ROI (green) + target ROI (blue)
fsleyes \
    "$FA" \
    "$SEED_FA_MASK" -ot mask -mc 0 1 0 -a 50 \
    "$TARGET_FA_MASK" -ot mask -mc 0 0 1 -a 50


# D. FA background + seed ROI + pathway distribution
# Green = seed; red-yellow = pathway visitation values throughout brain
fsleyes \
    "$FA" \
    "$SEED_FA_MASK" -ot mask -mc 0 1 0 -a 40 \
    "$PATH_MAP" -ot volume -cm red-yellow -ls -a 70


# E. FA background + seed ROI + target ROI + target-reaching counts
# Red-yellow = number of trajectories from each seed voxel reaching the target
fsleyes \
    "$FA" \
    "$SEED_FA_MASK" -ot mask -mc 0 1 0 -a 40 \
    "$TARGET_FA_MASK" -ot mask -mc 0 0 1 -a 40 \
    "$COUNT_MAP" -ot volume -cm red-yellow -a 70




# ------------------------------------------------------------
# 4. QUICK NUMERICAL INSPECTION
# ------------------------------------------------------------

# Full range, nonzero mean, and nonzero voxel count / volume
fslstats "$COUNT_MAP" -R -M -V

# Robust intensity range
fslstats "$COUNT_MAP" -r

# Pathway distribution statistics
fslstats "$PATH_MAP" -R -M -V

# Mean count inside the seed mask, including zero-valued seed voxels
fslstats "$COUNT_MAP" -k "$SEED_FA_MASK" -m
