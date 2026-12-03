#!/usr/bin/env python3

# ==============================
# Validate Existing Atlas and Anatomical ROI Masks
# ==============================
# Purpose:
# Verify that a resampled anatomical atlas and its associated
# diffusion-space anatomical ROI masks are available for reuse.
#
# The expected number of ROIs is determined from the manifest.
# This script does not modify files or perform voxelwise QC.





# ------------------------------
# 1. Import libraries and read inputs
# ------------------------------
import csv
import sys
from pathlib import Path

if len(sys.argv) != 3:
    print("ERROR: Expected atlas image and ROI directory.", file=sys.stderr)
    sys.exit(2)

atlas_image = Path(sys.argv[1])
roi_dir = Path(sys.argv[2])
manifest = roi_dir / "roi_manifest.csv"





# ------------------------------
# 2. Determine whether atlas preparation has previously run
# ------------------------------
existing_masks = list(roi_dir.glob("ROI_*.nii.gz"))

# No atlas, manifest, or ROI masks means this participant needs processing.
if not atlas_image.exists() and not manifest.exists() and not existing_masks:
    print("INFO: No prepared atlas outputs found; generation is needed.")
    sys.exit(10)

# If preparation has started, both the atlas and manifest must exist.
if (not atlas_image.is_file() or atlas_image.stat().st_size == 0
        or not manifest.is_file() or manifest.stat().st_size == 0):
    print("ERROR: Existing atlas outputs are incomplete.", file=sys.stderr)
    sys.exit(11)





# ------------------------------
# 3. Verify the ROI manifest and corresponding mask files
# ------------------------------
try:
    # Read the manifest written during anatomical ROI generation.
    with manifest.open(newline="") as file:
        reader = csv.DictReader(file)

        required = {"label_id", "filename", "n_voxels"}
        if not required.issubset(reader.fieldnames or []):
            raise ValueError("ROI manifest is missing required columns.")

        rows = list(reader)

    if not rows:
        raise ValueError("ROI manifest contains no ROI entries.")

    # Verify every listed ROI has a unique label and a nonempty mask.
    filenames = set()
    labels = set()

    for row in rows:
        label = int(row["label_id"])
        n_voxels = int(row["n_voxels"])
        filename = row["filename"]
        path = roi_dir / filename

        if (label <= 0 or n_voxels <= 0
                or filename != f"ROI_{label}.nii.gz"
                or label in labels or filename in filenames):
            raise ValueError(f"Invalid or duplicate ROI entry: {filename}")

        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError(f"Missing or empty ROI mask: {filename}")

        labels.add(label)
        filenames.add(filename)

    # Confirm that the generated ROI files match the manifest.
    actual_files = {path.name for path in existing_masks}

    if filenames != actual_files:
        raise ValueError("ROI mask files do not match the manifest.")

except (OSError, ValueError, TypeError, KeyError, csv.Error) as error:
    print(f"ERROR: Incomplete atlas outputs: {error}", file=sys.stderr)
    sys.exit(11)





# ------------------------------
# 4. Report successful validation
# ------------------------------
print(f"PASS: Existing atlas and {len(rows)} anatomical ROI masks are reusable.")
