#!/usr/bin/env bash
set -euo pipefail


# ==============================
# Test DK + aseg Atlas Preparation
# ==============================
# Subject: HCA6000030
# Visit: V1
# Purpose: Manually test atlas preparation and QC
# before developing the reusable processing script.
# Steps include:
# 1. (QC) Header compatibility: b/w original atlas and diffusion reference
# 2. Resample atlas into diffusion space
# 3. (QC) Grid Compatibility: b/w resampled atlas and diffusion reference
# 4. (QC) Visual Alignment: b/w resampled atlas and diffusion reference
# 5. (QC) Label Integrity: check discrete values and expected atlas regions
# 6. (QC) ROI coverage: atlas regions vs. BedpostX mask
# 7. Generate and verify individual ROI masks


# Set subject and visit
SUBJECT_ID="HCA6000030"
VISIT_ID="V1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"


# Load existing configuration file
source "/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/config/config_common.sh"


# Define atlas output directory
ATLAS_OUTPUT_DIR="$OUTPUT_ROOT/$SUBJECT_ID/$VISIT_ID/atlas_preparation/DK_ASEG"
ATLAS_DWI="$ATLAS_OUTPUT_DIR/DK_ASEG_in_DWI.nii.gz"
mkdir -p "$ATLAS_OUTPUT_DIR"


# Inspect original image geometry
# TEST: Manually review spatial dimensions, resolutions,
# and qform/sform transformations.
# REUSABLE: Automatically check header validity and
# required spatial relationships; flag mismatches.
echo ""
echo "===== Original DK + aseg atlas ====="
fslinfo "$ATLAS_DK_ASEG"
fslhd "$ATLAS_DK_ASEG" | grep -E '^(qform_|sform_|qto_|sto_)'

echo ""
echo "===== Diffusion reference ====="
fslinfo "$BEDPOSTX_MASK"
fslhd "$BEDPOSTX_MASK" | grep -E '^(qform_|sform_|qto_|sto_)'


# Resample atlas into diffusion space using nearest neighbor interpolation
flirt \
    -in "$ATLAS_DK_ASEG" \
    -ref "$BEDPOSTX_MASK" \
    -out "$ATLAS_DWI" \
    -applyxfm \
    -usesqform \
    -interp nearestneighbour


# Inspect resampled atlas geometry and spatial transformations
# TEST: Review output dimensions, resolution, and affine.
# REUSABLE: Automatically verify exact output/reference
# grid compatibility, including voxel-to-world transforms.
echo ""
echo "===== Resampled DK + aseg atlas ====="
fslinfo "$ATLAS_DWI"
fslhd "$ATLAS_DWI" | grep -E '^(qform_|sform_|qto_|sto_)'


# Inspect resampled atlas label range and volume
# TEST: Confirm expected label range and nonzero voxel volume.
# REUSABLE: Check discrete integer labels, expected ROI IDs,
# and missing or unexpected atlas labels.
# Label range (min and max for labels. Should be ??? for DK atlas)
echo ""
echo "===== Resampled atlas label range ====="
fslstats "$ATLAS_DWI" -R

# Nonzero voxel count and volume (good for detcting extreme low numbers)
echo ""
echo "===== Resampled atlas nonzero voxel count and volume ====="
fslstats "$ATLAS_DWI" -V


# Visual atlas-to-anatomy alignment
# TEST: Inspect original and resampled atlas overlays
# in FSLeyes using anatomical and diffusion references.
# REUSABLE: Save QC overlays; retain manual review for
# initial validation and flagged cases.


# ------------------------------
# Verify atlas label integrity
# ------------------------------
# TEST: Compare unique label IDs in original and resampled atlases.
# REUSABLE: Automatically flag non-integer values, missing
# cortical ROIs, and unexpected atlas labels.
python3 "/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/prep_atlas/check_atlas_labels.py" \
    "$ATLAS_DK_ASEG" \
    "$ATLAS_DWI"


# ------------------------------
# Check DK cortical ROI sizes and BedpostX coverage
# ------------------------------
# TEST: Examine ROI voxel counts, volumes, and mask overlap.
# REUSABLE: Automatically generate an ROI QC report
# and flag missing or poorly covered regions.
python3 "/Users/apburns2/Codebook/Projects/AABC2_EIB/scripts/prep_atlas/check_roi_coverage.py" \
    "$ATLAS_DWI" \
    "$BEDPOSTX_MASK"


# ------------------------------
# Generate individual anatomical ROI masks
# ------------------------------
# TEST: Create 68 DK cortical ROI masks and a label manifest.
# REUSABLE: Automatically verify mask integrity and
# correspondence with the resampled anatomical atlas.
ROI_OUTPUT_DIR="$OUTPUT_ROOT/$SUBJECT_ID/$VISIT_ID/roi_masks/DK_ASEG"

python3 "$SCRIPTS_ROOT/prep_atlas/create_DK_aseg_anatomical_roi_masks.py" \
    "$ATLAS_DWI" \
    "$ROI_OUTPUT_DIR"



# ------------------------------
# Verify anatomical ROI masks
# ------------------------------
# TEST: Confirm masks are binary, nonempty, correctly aligned,
# nonoverlapping, and reconstruct all cortical DK labels.
# REUSABLE: Stop processing if ROI integrity checks fail.
echo ""
echo "===== Verify anatomical ROI masks ====="

python3 "$SCRIPTS_ROOT/prep_atlas/verify_anatomical_roi_masks.py" \
    "$ATLAS_DWI" \
    "$ROI_OUTPUT_DIR"

