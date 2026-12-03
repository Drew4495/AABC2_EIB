#!/usr/bin/env python3

# ==============================
# Check Atlas Label Integrity
# ==============================
# Purpose:
# Compare original and resampled anatomical atlas labels
# to identify missing, unexpected, or non-integer labels.
# Verify that all expected cortical and subcortical
# anatomical labels are preserved after resampling.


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
    LEFT_CORTICAL_LABELS,
    RIGHT_CORTICAL_LABELS,
    LEFT_SUBCORTICAL_LABELS,
    RIGHT_SUBCORTICAL_LABELS,
    ROI_LABELS
)


# ------------------------------
# Load input images
# ------------------------------
source_img = nib.load(sys.argv[1])
resampled_img = nib.load(sys.argv[2])

source = np.asanyarray(source_img.dataobj)
resampled = np.asanyarray(resampled_img.dataobj)


# ------------------------------
# Check atlas label integrity
# ------------------------------
for name, atlas in [
    ("Original", source),
    ("Resampled", resampled)
]:
    if atlas.ndim != 3:
        raise ValueError(f"{name} atlas is not 3D.")

    if not np.all(np.isfinite(atlas)):
        raise ValueError(f"{name} atlas contains non-finite values.")

    if not np.all(atlas == np.round(atlas)):
        raise ValueError(f"{name} atlas contains non-integer labels.")

    print(f"PASS: {name} atlas contains finite integer labels.")


# ------------------------------
# Identify unique atlas labels
# ------------------------------
source_labels = np.unique(source)
resampled_labels = np.unique(resampled)

print("===== Atlas label integrity =====")
print("Original unique labels:", len(source_labels))
print("Resampled unique labels:", len(resampled_labels))


# ------------------------------
# Identify missing and unexpected labels
# ------------------------------
missing = np.setdiff1d(source_labels, resampled_labels)
unexpected = np.setdiff1d(resampled_labels, source_labels)

print("Labels absent after resampling:", missing)
print("Unexpected new labels:", unexpected)

if len(unexpected) > 0:
    raise ValueError("Resampling introduced unexpected label values.")


# ------------------------------
# Verify expected anatomical labels
# ------------------------------
missing_source = np.setdiff1d(ROI_LABELS, source_labels)
missing_resampled = np.setdiff1d(ROI_LABELS, resampled_labels)

print("Expected labels missing from original atlas:", missing_source)
print("Expected labels missing from resampled atlas:", missing_resampled)

if len(missing_source) > 0:
    raise ValueError(
        f"Expected labels missing from original atlas: {missing_source}"
    )

if len(missing_resampled) > 0:
    raise ValueError(
        f"Expected labels missing from resampled atlas: {missing_resampled}"
    )


# ------------------------------
# Report anatomical region counts
# ------------------------------
print("===== Anatomical ROI verification =====")
print("Left cortical ROIs:", len(LEFT_CORTICAL_LABELS))
print("Right cortical ROIs:", len(RIGHT_CORTICAL_LABELS))
print("Left subcortical ROIs:", len(LEFT_SUBCORTICAL_LABELS))
print("Right subcortical ROIs:", len(RIGHT_SUBCORTICAL_LABELS))
print("Total expected ROIs:", len(ROI_LABELS))

print(f"PASS: All {len(ROI_LABELS)} expected anatomical labels are present.")
