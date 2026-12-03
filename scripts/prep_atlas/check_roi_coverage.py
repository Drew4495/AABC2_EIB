#!/usr/bin/env python3

# ==============================
# Check Anatomical ROI Coverage
# ==============================
# Purpose:
# Quantify the coverage of cortical and subcortical
# anatomical ROIs by the BedpostX brain mask.


# ------------------------------
# Import required libraries
# ------------------------------
import sys
from pathlib import Path

import numpy as np
import nibabel as nib


# ------------------------------
# Import shared atlas configuration
# ------------------------------
CONFIG_DIR = Path(__file__).resolve().parents[1] / "config"
sys.path.insert(0, str(CONFIG_DIR))

from atlas_labels_DK_aseg import (
    ROI_LABELS,
    LEFT_LABELS,
    CORTICAL_LABELS
)


# ------------------------------
# Load input arguments
# ------------------------------
atlas_img = nib.load(sys.argv[1])
mask_img = nib.load(sys.argv[2])

atlas = np.asanyarray(atlas_img.dataobj)
mask = np.asanyarray(mask_img.dataobj) > 0


# ------------------------------
# Check atlas and mask dimensions
# ------------------------------
if atlas.shape != mask.shape or not np.allclose(
    atlas_img.affine, mask_img.affine, atol=1e-5
):
    raise ValueError("Atlas and BedpostX mask grids do not match.")


# ------------------------------
# Check BedpostX mask coverage of anatomical ROIs
# ------------------------------
# Get voxel volume in mm^3
voxel_volume = np.prod(atlas_img.header.get_zooms()[:3])

# Check coverage for each expected anatomical label
print("===== Anatomical ROI coverage =====")
print("Label   Hemi   Type          Voxels   Volume_mm3   In_mask   Coverage_%")

for label in ROI_LABELS:
    roi = atlas == label

    # Count anatomical ROI voxels
    n_voxels = int(np.count_nonzero(roi))

    if n_voxels == 0:
        raise ValueError(f"Missing or empty anatomical ROI: {label}")

    # Count ROI voxels within the BedpostX brain mask
    n_overlap = int(np.count_nonzero(roi & mask))
    coverage = 100 * n_overlap / n_voxels

    # Identify hemisphere and region type
    hemisphere = "L" if label in LEFT_LABELS else "R"
    region_type = "cortical" if label in CORTICAL_LABELS else "subcortical"

    # Report ROI coverage
    print(
        f"{label:<7} "
        f"{hemisphere:<6} "
        f"{region_type:<13} "
        f"{n_voxels:<8} "
        f"{n_voxels * voxel_volume:<12.1f} "
        f"{n_overlap:<9} "
        f"{coverage:.1f}"
    )

print(f"\nCompleted coverage assessment for {len(ROI_LABELS)} anatomical ROIs.")
