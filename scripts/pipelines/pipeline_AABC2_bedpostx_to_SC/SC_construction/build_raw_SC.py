#!/usr/bin/env python3

# ============================================================
# BUILD RAW STRUCTURAL CONNECTIVITY MATRIX
# ============================================================
# PURPOSE:
# Organize existing Probtrackx --os2t outputs, calculate
# the raw directed SC matrix, and save results and metadata.
#
# INPUTS:
#   1. Tractography output directory
#   2. ROI manifest
#   3. SC output directory
#
# OUTPUTS:
#   - SC_raw_directed.csv
#   - roi_metadata.csv
#   - raw_SC_provenance.json
# ============================================================

import argparse
import csv
import json
from pathlib import Path
import numpy as np
import nibabel as nib
import sys

# Import the reusable scientific calculation from SC_calculation/.
SCRIPTS_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(SCRIPTS_ROOT))

from SC_calculation.calc_SC_from_os2t_counts import calculate_os2t_matrix




# ============================================================
# BUILD RAW STRUCTURAL CONNECTIVITY
# ============================================================

def main():

    # --------------------------------------------------------
    # 1. READ INPUT ARGUMENTS
    # --------------------------------------------------------
    # Receive the input and output paths from the Bash runner.
    parser = argparse.ArgumentParser(
        description = "Build a raw directed SC matrix from Probtrackx --os2t outputs."
    )

    parser.add_argument("--tract-dir", type=Path, required=True)
    parser.add_argument("--roi-manifest", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)

    args = parser.parse_args()
    tract_dir = args.tract_dir
    roi_manifest = args.roi_manifest
    output_dir = args.output_dir




    # --------------------------------------------------------
    # 2. READ ROI AND TRACTOGRAPHY METADATA
    # --------------------------------------------------------
    # Load the ROI ordering, original tracking settings, and target masks used by Probtrackx

    # Read anatomical ROI records, preserving manifest order
    with roi_manifest.open(newline="") as f:
        roi_rows = list(csv.DictReader(f))

    roi_labels = [row["label_id"] for row in roi_rows]

    # Read the original Probtrackx settings (key=value format)
    run_settings = dict(
        line.split("=", 1)
        for line in (tract_dir / "run_settings.txt").read_text().splitlines()
        if line.strip()
    )

    # Read the ordered target-mask paths used by Probtrackx.
    target_masks = [
        Path(line.strip())
        for line in (tract_dir / "targets.txt").read_text().splitlines()
        if line.strip()
    ]

    print(f"Loaded {len(roi_labels)} ROIs and {len(target_masks)} targets.")




    # --------------------------------------------------------
    # 3. ORGANIZE SEED-TO-TARGET IMAGE PATHS
    # --------------------------------------------------------
    # Construct an N x N collection of count-map paths.
    # Rows correspond to ordered seed ROIs.
    # Columns correspond to ordered target ROIs.

    # Match each target's anatomical label to its mask path.
    # Example: FA_ROI_17.nii.gz -> label "17"
    target_by_label = {
        path.name.split("_")[-1].removesuffix(".nii.gz"): path
        for path in target_masks
    }

    # Confirm that all anatomical ROIs are represented exactly once.
    if (
            len(target_masks) != len(roi_labels)
            or len(target_by_label) != len(target_masks)
            or set(target_by_label) != set(roi_labels)
    ):
        raise ValueError("Target ROI labels do not match the ROI manifest.")

    # Construct the ordered N x N collection of count-map paths.
    count_map_paths = [
        [
            tract_dir / f"ROI_{seed_label}" /
            f"seeds_to_{target_by_label[target_label].name}"
            for target_label in roi_labels
        ]
        for seed_label in roi_labels
    ]

    # Identify the original seed masks for later metadata collection.
    # FA-restricted seeds use FA_ROI_* rather than ROI_* masks.
    fa_seed_modes = {"FA_seed", "FA_seed_target", "FA_full"}

    seed_prefix = (
        "FA_ROI_" if run_settings["fa_restriction"] in fa_seed_modes
        else "ROI_"
    )

    seed_mask_paths = [
        Path(run_settings["seed_dir"]) / f"{seed_prefix}{label}.nii.gz"
        for label in roi_labels
    ]

    print(f"Organized {len(roi_labels)} x {len(roi_labels)} seed-to-target paths.")




    # --------------------------------------------------------
    # 4. CALCULATE RAW DIRECTED SC
    # --------------------------------------------------------
    SC_raw = calculate_os2t_matrix(count_map_paths)




    # --------------------------------------------------------
    # 5. COLLECT METADATA AND PROVENANCE
    # --------------------------------------------------------
    roi_metadata = []

    for i, roi in enumerate(roi_rows):

        label = roi["label_id"]

        # Locate the original seed and target masks.
        seed_mask_path = seed_mask_paths[i]
        target_mask_path = target_by_label[label]

        # Count voxels in the actual seed and target masks.
        seed_voxels = np.count_nonzero(
            np.asanyarray(nib.load(seed_mask_path).dataobj) > 0
        )

        if seed_mask_path == target_mask_path:
            target_voxels = seed_voxels
        else:
            target_voxels = np.count_nonzero(
                np.asanyarray(nib.load(target_mask_path).dataobj) > 0
            )

        # Read the original Probtrackx waytotal for this seed.
        waytotal = float(
            (tract_dir / f"ROI_{label}" / "waytotal").read_text().strip()
        )

        # Preserve anatomical information and tracking metadata.
        roi_metadata.append({
            "matrix_index": i,
            **roi,
            "seed_voxels": int(seed_voxels),
            "target_voxels": int(target_voxels),
            "waytotal": waytotal,
            "seed_mask": str(seed_mask_path),
            "target_mask": str(target_mask_path),
        })

    provenance = {
        "method": "Probtrackx --os2t voxel sum",
        "description": "Sum of all voxel values in each seed-to-target classification image",
        "matrix_orientation": "Rows = seeds; columns = targets",
        "roi_labels_in_order": roi_labels,
        "normalization": "none",
        "symmetrization": "none",
        "tractography_directory": str(tract_dir),
        "roi_manifest": str(roi_manifest),
        "targets_file": str(tract_dir / "targets.txt"),
        "tractography_settings": run_settings,
    }

    print(f"Collected metadata for {len(roi_metadata)} ROIs.")




    # --------------------------------------------------------
    # 6. SAVE RAW SC AND METADATA
    # --------------------------------------------------------
    output_dir.mkdir(parents=True, exist_ok=True)

    # Save raw N x N connectivity matrix.
    np.savetxt(
        output_dir / "SC_raw_directed.csv",
        SC_raw,
        delimiter=",",
        fmt="%.17g"
    )

    # Save ROI information in the same order as the SC matrix.
    with (output_dir / "roi_metadata.csv").open("w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=roi_metadata[0].keys())
        writer.writeheader()
        writer.writerows(roi_metadata)

    # Save the calculation method and original tracking settings.
    with (output_dir / "raw_SC_provenance.json").open("w") as f:
        json.dump(provenance, f, indent=2)




    # --------------------------------------------------------
    # 7. REPORT COMPLETION
    # --------------------------------------------------------
    print("\n============================================")
    print("Raw Structural Connectivity Complete")
    print("============================================")
    print(f"Number of ROIs:  {SC_raw.shape[0]}")
    print(f"Matrix shape:    {SC_raw.shape}")
    print(f"Output directory: {output_dir}")
    print("Saved:")
    print("  - SC_raw_directed.csv")
    print("  - roi_metadata.csv")
    print("  - raw_SC_provenance.json")
    print("============================================")




# ============================================================
# EXECUTE SCRIPT
# ============================================================

if __name__ == "__main__":
    main()
