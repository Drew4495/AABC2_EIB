#!/usr/bin/env python3

# ============================================================
# RAW STRUCTURAL CONNECTIVITY QUALITY CONTROL
# ============================================================
# PURPOSE:
# Generate diagnostic plots to assess whether a raw
# directed structural connectivity matrix is broadly plausible.
#
# INPUT:
#   - SC_raw_directed.csv (N x N matrix)
#
# OUTPUTS:
#   - log_heatmap.png
#   - raw_histogram.png
#   - log_histogram.png
#   - directional_scatter.png
#   - row_strength.png
# ============================================================

import argparse
from pathlib import Path
import csv
import numpy as np
import matplotlib.pyplot as plt
import seaborn as sns




# ============================================================
# RAW SC QUALITY CONTROL
# ============================================================

def main():

    # --------------------------------------------------------
    # 1. READ INPUT ARGUMENTS
    # --------------------------------------------------------
    # Read the raw SC CSV, ROI metadta, and output directory
    parser = argparse.ArgumentParser(
        description="Generate diagnostic QC plots for a raw structural connectivity matrix."
    )

    parser.add_argument("--raw-sc", type=Path, required=True)
    parser.add_argument("--roi-metadata", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)

    args = parser.parse_args()
    raw_sc_path = args.raw_sc
    roi_metadata_path = args.roi_metadata
    output_dir = args.output_dir

    output_dir.mkdir(parents=True, exist_ok=True)




    # --------------------------------------------------------
    # 2. LOAD AND VALIDATE RAW SC
    # --------------------------------------------------------
    # Load the N x N matrix and perform basic sanity checks.
    # Prepare off-diagonal connectivity values for plotting.

    # Load the raw directed SC matrix from CSV
    SC = np.loadtxt(raw_sc_path, delimiter=",", ndmin=2)

    # Load anatomical ROI information in matrix order
    with roi_metadata_path.open(newline="") as f:
        reader = csv.DictReader(f)
        required_columns = {
            "matrix_index", "label_id", "hemisphere",
            "region_name", "seed_voxels"
        }
        if not required_columns.issubset(reader.fieldnames or []):
            raise ValueError("ROI metadata is missing required columns.")
        roi_rows = list(reader)

    # Check matrix dimensions and numerical validity.
    if SC.shape[0] != SC.shape[1] or SC.shape[0] < 2:
        raise ValueError("SC must be a square matrix with at least 2 ROIs.")
    if not np.all(np.isfinite(SC)):
        raise ValueError("SC contains NaN or infinite values.")
    if np.any(SC < 0):
        raise ValueError("Raw SC contains negative connectivity weights.")

    # Confirm that ROI metadata matches the matrix ordering.
    n_rois = SC.shape[0]
    if len(roi_rows) != n_rois:
        raise ValueError("Number of ROI metadata rows does not match SC dimensions.")
    matrix_indices = [int(row["matrix_index"]) for row in roi_rows]
    if matrix_indices != list(range(n_rois)):
        raise ValueError("ROI metadata indices are not in matrix order.")

    # Prepare anatomical labels for plotting.
    roi_labels = [row["region_name"] for row in roi_rows]

    # Exclude self-connections from edge-level QC.
    SC_offdiag = SC.copy()
    np.fill_diagonal(SC_offdiag, 0)

    edge_weights = SC[~np.eye(n_rois, dtype=bool)]

    # Report basic matrix statistics.
    print(f"\nRaw SC loaded: {n_rois} x {n_rois}")
    print(f"Off-diagonal edges: {edge_weights.size}")
    print(f"Nonzero edges: {np.count_nonzero(edge_weights)}")
    print(f"Zero edges: {100 * np.mean(edge_weights == 0):.1f}%")
    print(f"Maximum edge weight: {np.max(edge_weights):,.0f}")
    print(f"Mean edge weight: {np.mean(edge_weights):,.1f}")
    print(f"QC output directory: {output_dir}")




    # --------------------------------------------------------
    # LOG-TRANSFORMED SC HEATMAP
    # --------------------------------------------------------
    # Visualize directed connectivity using log10(SC + 1) <- addeed 1 to avoid log(0) issues.
    # Mask self-connections and label anatomical ROIs.

    SC_log = np.log10(SC + 1)

    fig, ax = plt.subplots(figsize=(20, 22))

    sns.heatmap(
        SC_log,
        mask=np.eye(n_rois, dtype=bool),
        cmap="viridis",
        xticklabels=roi_labels,
        yticklabels=roi_labels,
        square=True,
        cbar_kws={
            "shrink": 0.60,
            "aspect": 30,
            "pad": 0.02
        },
        ax=ax
    )

    #Configure color bar
    cbar = ax.collections[0].colorbar
    cbar.set_label("log10(SC+1)", fontsize=25, labelpad=15)
    cbar.ax.tick_params(labelsize=18)

    ax.set_xticklabels(roi_labels, rotation=90, fontsize=12)
    ax.set_yticklabels(roi_labels, rotation=0, fontsize=12)

    ax.set_xlabel("Target ROI", fontsize=25)
    ax.set_ylabel("Seed ROI", fontsize=25)
    ax.set_title("Raw Directed Structural Connectivity", fontsize=30)

    fig.tight_layout()
    fig.savefig(output_dir / "SC_log_heatmap.png", dpi=200)
    plt.close(fig)

    print("Saved: SC_log_heatmap.png")




    # --------------------------------------------------------
    # LINEAR-SCALE SC HEATMAP
    # --------------------------------------------------------
    # Visualize raw directed connectivity without log transform.
    # This helps compare absolute edge magnitudes directly.

    fig, ax = plt.subplots(figsize=(20, 22))

    sns.heatmap(
        SC,
        mask=np.eye(n_rois, dtype=bool),
        cmap="viridis",
        xticklabels=roi_labels,
        yticklabels=roi_labels,
        square=True,
        cbar_kws={
            "shrink": 0.60,
            "aspect": 30,
            "pad": 0.02
        },
        ax=ax
    )

    cbar = ax.collections[0].colorbar
    cbar.set_label("Raw SC weight", fontsize=25, labelpad=15)
    cbar.ax.tick_params(labelsize=18)

    ax.set_xticklabels(roi_labels, rotation=90, fontsize=12)
    ax.set_yticklabels(roi_labels, rotation=0, fontsize=12)

    ax.set_xlabel("Target ROI", fontsize=25)
    ax.set_ylabel("Seed ROI", fontsize=25)
    ax.set_title("Raw Directed Structural Connectivity (Linear Scale)", fontsize=30)

    fig.tight_layout()
    fig.savefig(output_dir / "SC_linear_heatmap.png", dpi=200)
    plt.close(fig)

    print("Saved: SC_linear_heatmap.png")




    # --------------------------------------------------------
    # RAW EDGE-WEIGHT HISTOGRAM
    # --------------------------------------------------------
    # Examine the distribution of raw directed edge weights.
    # Exclude diagonal values but retain zero-weight edges.

    fig, ax = plt.subplots(figsize=(9, 6))

    ax.hist(edge_weights,bins=50)

    ax.set_yscale("log")

    ax.set_xlabel("Raw SC weight")
    ax.set_ylabel("Number of directed edges (log-scale)")
    ax.set_title("Distribution of Raw SC Weights")

    fig.tight_layout()

    fig.savefig(
        output_dir / "SC_raw_weight_histogram.png",
        dpi=200,
        bbox_inches="tight"
    )

    plt.close(fig)

    print("Saved: SC_raw_weight_histogram.png")




    # --------------------------------------------------------
    # LOG EDGE-WEIGHT HISTOGRAM
    # --------------------------------------------------------
    # Examine the distribution of off-diagonal edge weights
    # after log10(SC + 1) transformation. Retain zero edges.

    log_edge_weights = np.log10(edge_weights + 1)

    fig, ax = plt.subplots(figsize=(9, 6))

    sns.histplot(
        log_edge_weights,
        bins=50,
        color="steelblue",
        ax=ax
    )

    ax.set_xlabel("log10(SC + 1)", fontsize=20)
    ax.set_ylabel("Number of directed edges", fontsize=20)
    ax.set_title("Distribution of Log-Transformed SC Weights")

    fig.tight_layout()
    fig.savefig(output_dir / "SC_log_weight_histogram.png", dpi=200)
    plt.close(fig)

    print("Saved: SC_log_weight_histogram.png")




    # --------------------------------------------------------
    # DIRECTIONAL CONNECTIVITY SCATTERPLOT
    # --------------------------------------------------------
    # Compare SC[i,j] against SC[j,i] for each unique ROI pair.
    # Use log10(SC + 1) to accommodate the large dynamic range.
    # The identity line represents equal connectivity both ways.

    # Select each unordered ROI pair once (upper triangle).
    i, j = np.triu_indices(n_rois, k=1)

    forward = np.log10(SC[i, j] + 1)
    reverse = np.log10(SC[j, i] + 1)

    fig, ax = plt.subplots(figsize=(8, 8))

    sns.scatterplot(
        x=forward,
        y=reverse,
        color="steelblue",
        alpha=0.35,
        s=20,
        linewidth=0,
        ax=ax
    )

    # Draw the identity line and use matching axis ranges.
    axis_max = max(1.0, forward.max(), reverse.max())

    ax.plot(
        [0, axis_max],
        [0, axis_max],
        linestyle="--",
        color="black",
        linewidth=1
    )

    ax.set_xlim(0, axis_max * 1.02)
    ax.set_ylim(0, axis_max * 1.02)
    ax.set_aspect("equal")

    ax.set_xlabel("log10(SC[i,j] + 1)")
    ax.set_ylabel("log10(SC[j,i] + 1)")
    ax.set_title("Directional Consistency of Raw SC")

    fig.tight_layout()
    fig.savefig(output_dir / "SC_directionality_scatter.png", dpi=200)
    plt.close(fig)

    print("Saved: SC_directionality_scatter.png")




    # --------------------------------------------------------
    # OUTGOING STRENGTH BY ROI
    # --------------------------------------------------------
    # Compare outgoing raw connectivity with seed voxel count.
    # Exclude self-connections and sort both plots by outgoing strength.

    # Calculate outgoing strength and retrieve seed voxel counts.
    outgoing_strength = SC_offdiag.sum(axis=1)
    seed_voxels = np.array([int(row["seed_voxels"]) for row in roi_rows])

    # Sort ROIs by outgoing strength.
    sorted_indices = np.argsort(outgoing_strength)
    sorted_strength = outgoing_strength[sorted_indices]
    sorted_voxels = seed_voxels[sorted_indices]
    sorted_labels = [roi_labels[i] for i in sorted_indices]

    # Create two plots with shared anatomical ROI labels.
    fig, (ax1, ax2) = plt.subplots(
        1, 2,
        figsize=(17, max(8, n_rois * 0.30)),
        sharey=True,
        gridspec_kw={"width_ratios": [2, 1]}
    )

    ax1.barh(range(n_rois), sorted_strength, color="steelblue")
    ax2.barh(range(n_rois), sorted_voxels, color="darkorange")

    ax1.set_yticks(range(n_rois))
    ax1.set_yticklabels(sorted_labels, fontsize=15)

    ax1.set_xlabel("Total outgoing raw SC weight")
    ax2.set_xlabel("Seed voxel count")

    ax1.set_title("Outgoing Connectivity Strength", fontsize=20)
    ax2.set_title("Seed ROI Size", fontsize=20)

    fig.tight_layout()
    fig.savefig(
        output_dir / "SC_outgoing_strength_and_seed_size.png",
        dpi=200,
        bbox_inches="tight"
    )
    plt.close(fig)

    print("Saved: SC_outgoing_strength_and_seed_size.png")




# ============================================================
# EXECUTE SCRIPT
# ============================================================

if __name__ == "__main__":
    main()
