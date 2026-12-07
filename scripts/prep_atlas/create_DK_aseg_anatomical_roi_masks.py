#!/usr/bin/env python3

# ==============================
# Create Anatomical ROI Masks
# ==============================
# Purpose:
# Extract selected cortical Desikan-Killiany and
# subcortical aseg ROIs from a resampled atlas.
# Preserve the atlas voxel grid and affine.


# ------------------------------
# Import required libraries
# ------------------------------
import sys
import csv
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
    CORTICAL_LABELS,
    SUBCORTICAL_LABELS
)


# ------------------------------
# Load input atlas and output directory
# ------------------------------
atlas_path = sys.argv[1]
output_dir = Path(sys.argv[2])
output_dir.mkdir(parents=True, exist_ok=True)

atlas_img = nib.load(atlas_path)
atlas = np.asanyarray(atlas_img.dataobj)


# ------------------------------
# Check atlas label integrity
# ------------------------------
if atlas.ndim != 3:
    raise ValueError("Expected a 3D anatomical atlas.")

if not np.all(np.isfinite(atlas)):
    raise ValueError("Atlas contains non-finite values.")

if not np.all(atlas == np.round(atlas)):
    raise ValueError("Atlas contains non-integer labels.")

missing = [
    label for label in ROI_LABELS
    if not np.any(atlas == label)
]

if missing:
    raise ValueError(f"Missing expected anatomical labels: {missing}")




# ------------------------------
# Load anatomical region names
# ------------------------------
# Map FreeSurfer atlas label IDs to their anatomical names.
lut_path = CONFIG_DIR / "FreeSurferColorLUT.txt"

region_names = {}

with lut_path.open() as f:
    for line in f:
        fields = line.split("#", 1)[0].split()

        if len(fields) >= 2 and fields[0].isdigit():
            region_names[int(fields[0])] = fields[1]

# Ensure every selected ROI has a recognized anatomical name.
missing_names = [label for label in ROI_LABELS if label not in region_names]

if missing_names:
    raise ValueError(f"Missing anatomical names for ROI labels: {missing_names}")




# ------------------------------
# Generate anatomical ROI masks
# ------------------------------
manifest = []

# Retrieve atlas spatial transformations
qform, qcode = atlas_img.get_qform(coded=True)
sform, scode = atlas_img.get_sform(coded=True)

for label in ROI_LABELS:
    roi = (atlas == label).astype(np.uint8)

    filename = f"ROI_{label}.nii.gz"
    output_path = output_dir / filename

    # Preserve atlas spatial information
    roi_img = nib.Nifti1Image(
        roi,
        atlas_img.affine,
        header=atlas_img.header.copy()
    )
    roi_img.set_data_dtype(np.uint8)

    if qform is not None:
        roi_img.set_qform(qform, int(qcode))

    if sform is not None:
        roi_img.set_sform(sform, int(scode))

    nib.save(roi_img, output_path)

    # Determine ROI properties
    n_voxels = int(np.count_nonzero(roi))
    hemisphere = "L" if label in LEFT_LABELS else "R"
    region_type = "cortical" if label in CORTICAL_LABELS else "subcortical"

    # Add ROI information to manifest
    manifest.append({
        "label_id": label,
        "hemisphere": hemisphere,
        "region_name": region_names[label],
        "region_type": region_type,
        "filename": filename,
        "n_voxels": n_voxels
    })




# ------------------------------
# Save ROI manifest
# ------------------------------
manifest_path = output_dir / "roi_manifest.csv"

with open(manifest_path, "w", newline="") as f:
    writer = csv.DictWriter(
        f,
        fieldnames=[
            "label_id",
            "hemisphere",
            "region_name",
            "region_type",
            "filename",
            "n_voxels"
        ]
    )
    writer.writeheader()
    writer.writerows(manifest)


# ------------------------------
# Report results
# ------------------------------
print("===== Anatomical ROI generation =====")
print("Atlas:", atlas_path)
print("Output directory:", output_dir)
print("Expected cortical ROIs:", len(CORTICAL_LABELS))
print("Expected subcortical ROIs:", len(SUBCORTICAL_LABELS))
print("Total expected ROIs:", len(ROI_LABELS))
print("Created ROI masks:", len(manifest))
print("ROI manifest:", manifest_path)

print(f"PASS: All {len(ROI_LABELS)} anatomical ROI masks created.")
