#!/usr/bin/env python3

# ==============================
# Verify Anatomical ROI Masks
# ==============================
# Purpose:
# Verify that all selected cortical and subcortical
# ROI masks correctly reconstruct the corresponding
# anatomical labels of the resampled atlas.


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

from atlas_labels_DK_aseg import ROI_LABELS


# ------------------------------
# Load input arguments
# ------------------------------
atlas_img = nib.load(sys.argv[1])
atlas = np.asanyarray(atlas_img.dataobj)
roi_dir = Path(sys.argv[2])


# ------------------------------
# Prepare reconstructed atlas and overlap counter
# ------------------------------
reconstructed = np.zeros(atlas.shape, dtype=np.int32)
overlap_count = np.zeros(atlas.shape, dtype=np.uint8)


# ------------------------------
# Verify individual anatomical ROI masks
# ------------------------------
print("===== Verifying individual ROI masks =====")

for i, label in enumerate(ROI_LABELS, start=1):

    print(f"Verifying ROI {i}/{len(ROI_LABELS)}: Label {label}", flush=True)

    path = roi_dir / f"ROI_{label}.nii.gz"

    if not path.is_file():
        raise FileNotFoundError(f"Missing ROI mask: {path}")

    roi_img = nib.load(path)
    roi = np.asanyarray(roi_img.dataobj)

    # Check image dimensions and spatial transformations
    if roi.shape != atlas.shape:
        raise ValueError(f"Shape mismatch for ROI {label}")

    if not np.allclose(
        roi_img.affine, atlas_img.affine, atol=1e-5
    ):
        raise ValueError(f"Affine mismatch for ROI {label}")

    # Check binary values and nonempty ROI
    if not np.all(np.isin(roi, [0, 1])):
        raise ValueError(f"Non-binary values in ROI {label}")

    if not np.any(roi):
        raise ValueError(f"Empty ROI mask: {label}")

    # Reconstruct anatomical atlas and track overlaps
    roi_bool = roi == 1

    overlap_count += roi_bool.astype(np.uint8)
    reconstructed[roi_bool] = label


# ------------------------------
# Check for overlapping ROI masks
# ------------------------------
if np.any(overlap_count > 1):
    raise ValueError("ROI masks overlap.")


# ------------------------------
# Verify anatomical atlas reconstruction
# ------------------------------
expected = np.where(np.isin(atlas, ROI_LABELS), atlas, 0)

if not np.array_equal(reconstructed, expected):
    raise ValueError(
        "ROI masks do not reconstruct the selected anatomical atlas."
    )


# ------------------------------
# Report verification results
# ------------------------------
print("===== Anatomical ROI mask verification =====")
print("Verified masks:", len(ROI_LABELS))
print("Overlapping voxels:", np.count_nonzero(overlap_count > 1))
print("Mismatched voxels:", np.count_nonzero(reconstructed != expected))

print(f"PASS: All {len(ROI_LABELS)} masks exactly reconstruct the selected anatomical atlas.")
