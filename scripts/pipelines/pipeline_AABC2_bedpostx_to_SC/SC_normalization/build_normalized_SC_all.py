#!/usr/bin/env python3

# ============================================================
# BUILD ALL NORMALIZED STRUCTURAL CONNECTIVITY MATRICES
# ============================================================
# PURPOSE:
# Generate all predefined SC normalization variants from an
# existing raw directed structural connectivity matrix.
#
# INPUTS:
#   1. SC_raw_directed.csv
#   2. roi_metadata.csv
#   3. raw_SC_provenance.json
#
# OUTPUTS:
#   - One SC matrix per normalization recipe
#   - normalization_provenance.json
#
# NOTES:
#   - All normalization recipes are defined in this script.
#   - Scientific calculations are imported from SC_calculation.
#   - Every invocation regenerates all normalization outputs.
#   - Pipeline execution modes are controlled by the MASTER.
# ============================================================

import argparse
import csv
import json
from pathlib import Path
import sys

import numpy as np

# Import reusable normalization functions.
SCRIPTS_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(SCRIPTS_ROOT))

from SC_normalization import SC_normalization_functions as norm




# ============================================================
# BUILD NORMALIZED STRUCTURAL CONNECTIVITY
# ============================================================

def main():

    # --------------------------------------------------------
    # 1. READ INPUT ARGUMENTS
    # --------------------------------------------------------
    # Receive the input and output paths from the Bash runner.

    parser = argparse.ArgumentParser(
        description="Generate all normalized SC matrices."
    )

    parser.add_argument("--sc-dir", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)

    args = parser.parse_args()

    sc_dir = args.sc_dir
    output_dir = args.output_dir




    # --------------------------------------------------------
    # 2. LOAD RAW SC AND METADATA
    # --------------------------------------------------------
    # Load the raw directed connectivity matrix.
    # Load ROI metadata in matrix order.
    # Extract seed voxel counts and waytotal values.
    # Read num_samples from original tractography provenance.

    SC_raw = np.loadtxt(sc_dir / "SC_raw_directed.csv", delimiter=",")

    with (sc_dir / "roi_metadata.csv").open(newline="") as f:
        roi_rows = list(csv.DictReader(f))

    with (sc_dir / "raw_SC_provenance.json").open() as f:
        raw_provenance = json.load(f)

    seed_voxels = np.array([float(row["seed_voxels"]) for row in roi_rows])

    waytotal = np.array([float(row["waytotal"]) for row in roi_rows])

    num_samples = float(raw_provenance["tractography_settings"]["num_samples"])




    # --------------------------------------------------------
    # 3. VALIDATE INPUTS
    # --------------------------------------------------------

    # Confirm that raw SC dimensions match ROI metadata.
    if SC_raw.shape != (len(roi_rows), len(roi_rows)):
        raise ValueError("SC dimensions do not match ROI metadata.")

    # Confirm ROI ordering matches the original raw SC provenance.
    if (
            [int(row["matrix_index"]) for row in roi_rows] != list(range(len(roi_rows)))
            or [str(row["label_id"]) for row in roi_rows] !=
            [str(label) for label in raw_provenance["roi_labels_in_order"]]
    ):
        raise ValueError("ROI metadata ordering does not match raw SC provenance.")





    # --------------------------------------------------------
    # 4. CALCULATE ALL NORMALIZATION RECIPES
    # --------------------------------------------------------

    # Calculate shared intermediate matrices.
    SC_raw_symmetric_mean = norm.symmetrize(
        SC_raw, method="mean"
    )

    SC_pooled_roi_size = norm.normalize__pooled_roi_size(
        SC_raw, seed_voxels, num_samples
    )

    # Define all output matrices.
    results = {

        # Baseline: no normalization, only mean symmetrization.
        "raw_symmetric_mean": SC_raw_symmetric_mean,

        # Normalize by samples per seed voxel, then symmetrize.
        "sample_count_symmetric_mean": norm.symmetrize(
            norm.normalize__sample_count(SC_raw, num_samples)
        ),

        # Normalize by total initiated samples per seed ROI, then symmetrize.
        "seed_size_symmetric_mean": norm.symmetrize(
            norm.normalize__seed_size(
                SC_raw, seed_voxels, num_samples
            )
        ),

        # Normalize bidirectional counts by combined seed ROI sizes.
        "pooled_roi_size": SC_pooled_roi_size,

        # Normalize bidirectional counts by geometric mean ROI size.
        "geometric_roi_size": norm.normalize__geometric_roi_size(
            SC_raw, seed_voxels, num_samples
        ),

        # Normalize by accepted trajectories, then symmetrize.
        "valid_streamlines_symmetric_mean": norm.symmetrize(
            norm.normalize__valid_streamlines(SC_raw, waytotal)
        ),

        # Normalize each seed row by its total outgoing connectivity.
        "fractional_directed": norm.normalize__fractional_scaling(
            SC_raw
        ),

        # Scale pooled ROI-size connectivity by its maximum edge weight.
        "global_max_on_pooled_roi_size": norm.normalize__global(
            SC_pooled_roi_size, method="max"
        ),

        # Scale pooled ROI-size connectivity by its total matrix weight.
        "global_total_on_pooled_roi_size": norm.normalize__global(
            SC_pooled_roi_size, method="total"
        ),

        # Scale pooled ROI-size connectivity by its spectral radius.
        "spectral_radius_on_pooled_roi_size": norm.normalize__global(
            SC_pooled_roi_size, method="spectral_radius"
        ),

        # Normalize pooled ROI-size connectivity by both node strengths.
        "symmetric_degree_on_pooled_roi_size": norm.normalize__symmetric_degree(
            SC_pooled_roi_size
        ),
    }




    # --------------------------------------------------------
    # 5. SAVE NORMALIZED MATRICES
    # --------------------------------------------------------
    # Save each calculated normalization and record its filename.

    output_dir.mkdir(parents=True, exist_ok=True)

    saved_outputs = {}

    for method, SC_normalized in results.items():
        filename = f"SC_{method}.csv"

        np.savetxt(
            output_dir / filename,
            SC_normalized,
            delimiter=",",
            fmt="%.17g"
        )

        saved_outputs[method] = filename




    # --------------------------------------------------------
    # 6. SAVE NORMALIZATION PROVENANCE
    # --------------------------------------------------------
    # Record the source data, tractography parameters, and
    # normalization matrices generated during this run.

    provenance = {
        "source_files": {
            "raw_SC": str(sc_dir / "SC_raw_directed.csv"),
            "roi_metadata": str(sc_dir / "roi_metadata.csv"),
            "raw_SC_provenance": str(sc_dir / "raw_SC_provenance.json"),
        },
        "roi_labels_in_order": raw_provenance["roi_labels_in_order"],
        "num_samples_per_seed_voxel": num_samples,
        "tractography_settings": raw_provenance["tractography_settings"],
        "normalization_outputs": saved_outputs,
    }

    with (output_dir / "normalization_provenance.json").open("w") as f:
        json.dump(provenance, f, indent=2)






    # --------------------------------------------------------
    # 7. REPORT COMPLETION
    # --------------------------------------------------------

    print("\n============================================")
    print("SC Normalization Complete")
    print("============================================")
    print(f"Number of ROIs:       {SC_raw.shape[0]}")
    print(f"Matrix shape:         {SC_raw.shape}")
    print(f"Normalization methods: {len(saved_outputs)}")
    print(f"Output directory:     {output_dir}")
    print("Saved:")

    for filename in saved_outputs.values():
        print(f"  - {filename}")

    print("  - normalization_provenance.json")
    print("============================================")





# ============================================================
# EXECUTE SCRIPT
# ============================================================

if __name__ == "__main__":
    main()
