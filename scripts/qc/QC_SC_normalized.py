
#!/usr/bin/env python3

# ============================================================
# STRUCTURAL CONNECTIVITY SCIENTIFIC QC
# ============================================================
# PURPOSE:
# Visualize the anatomical and weight structure of ONE SC
# matrix. A separate pipeline wrapper can run this for all
# normalization variants.
#
# INPUTS:
#   - One SC_*.csv matrix
#   - roi_metadata.csv (same ROI ordering)
#
# OUTPUTS:
#   - SC_log_heatmap.png
#   - SC_edge_weight_distribution.png
#   - SC_roi_size_dependence.png
# ============================================================

import argparse
import csv
from pathlib import Path

import numpy as np
import matplotlib.pyplot as plt
import seaborn as sns
from matplotlib.colors import LogNorm




# ============================================================
# SCIENTIFIC QC FOR ONE STRUCTURAL CONNECTOME
# ============================================================

def main():

    # --------------------------------------------------------
    # 1. READ INPUT ARGUMENTS
    # --------------------------------------------------------

    parser = argparse.ArgumentParser(
        description="Generate scientific QC plots for one SC matrix."
    )

    parser.add_argument("--sc", type=Path, required=True)
    parser.add_argument("--roi-metadata", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)

    args = parser.parse_args()

    sc_path = args.sc
    output_dir = args.output_dir

    output_dir.mkdir(parents=True, exist_ok=True)




    # --------------------------------------------------------
    # 2. LOAD SC AND ROI METADATA
    # --------------------------------------------------------
    # Preserve ROI ordering. Use each undirected edge once for
    # symmetric matrices and both directions otherwise.

    SC = np.loadtxt(sc_path, delimiter=",", ndmin=2)

    with args.roi_metadata.open(newline="") as f:
        roi_rows = list(csv.DictReader(f))

    n_rois = len(roi_rows)

    if SC.shape != (n_rois, n_rois):
        raise ValueError("SC dimensions do not match ROI metadata.")

    roi_labels = [row["region_name"] for row in roi_rows]
    seed_voxels = np.array([
        float(row["seed_voxels"]) for row in roi_rows
    ])

    # Exclude self-connections.
    SC_offdiag = SC.copy()
    np.fill_diagonal(SC_offdiag, 0)

    # Determine whether connectivity is directed or symmetric.
    is_symmetric = np.allclose(
        SC_offdiag, SC_offdiag.T, rtol=1e-10, atol=0
    )

    if is_symmetric:
        edge_weights = SC_offdiag[np.triu_indices(n_rois, k=1)]
        strength_label = "Node strength (sum of connected weights)"
        edge_label = "Undirected ROI pairs"
    else:
        edge_weights = SC_offdiag[~np.eye(n_rois, dtype=bool)]
        strength_label = "Outgoing strength (sum of row weights)"
        edge_label = "Directed ROI-to-ROI edges"

    # Use positive edges for logarithmic plots.
    positive_edges = edge_weights[edge_weights > 0]

    if positive_edges.size == 0:
        raise ValueError("Cannot plot log-scale edge weights: no positive connections.")

    # Use the input filename to identify the normalization method.
    matrix_name = sc_path.stem.removeprefix("SC_").replace("_", " ")




    # --------------------------------------------------------
    # 3. LOG-SCALE SC HEATMAP
    # --------------------------------------------------------
    # Use logarithmic color scaling rather than log10(SC + 1),
    # since normalized weights may be much smaller than 1.
    # Zero edges and self-connections appear blank.

    fig, ax = plt.subplots(figsize=(20, 22))

    sns.heatmap(
        SC_offdiag,
        mask=(SC_offdiag <= 0) | np.eye(n_rois, dtype=bool),
        cmap="viridis",
        norm=LogNorm(
            vmin=positive_edges.min(),
            vmax=positive_edges.max()
        ),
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

    # Configure color bar appearance.
    cbar = ax.collections[0].colorbar
    cbar.set_label("SC weight (log scale)", fontsize=25, labelpad=15)
    cbar.ax.tick_params(labelsize=18)

    ax.set_xticklabels(roi_labels, rotation=90, fontsize=10)
    ax.set_yticklabels(roi_labels, rotation=0, fontsize=10)

    ax.set_xlabel("Target ROI", fontsize=20)
    ax.set_ylabel("Seed ROI", fontsize=20)
    ax.set_title(f"SC Heatmap: {matrix_name}", fontsize=22)

    fig.tight_layout()
    fig.savefig(output_dir / "SC_log_heatmap.png", dpi=200)
    plt.close(fig)

    print("Saved: SC_log_heatmap.png")




    # --------------------------------------------------------
    # LINEAR-SCALE SC HEATMAP
    # --------------------------------------------------------
    # Visualize normalized connectivity on a linear color scale.
    # Zero edges and self-connections appear blank.

    fig, ax = plt.subplots(figsize=(20, 22))

    sns.heatmap(
        SC_offdiag,
        mask=(SC_offdiag <= 0) | np.eye(n_rois, dtype=bool),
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
    cbar.set_label("SC weight", fontsize=25, labelpad=15)
    cbar.ax.tick_params(labelsize=18)

    ax.set_xticklabels(roi_labels, rotation=90, fontsize=10)
    ax.set_yticklabels(roi_labels, rotation=0, fontsize=10)

    ax.set_xlabel("Target ROI", fontsize=20)
    ax.set_ylabel("Seed ROI", fontsize=20)
    ax.set_title(f"SC Heatmap (Linear Scale): {matrix_name}", fontsize=22)

    fig.tight_layout()
    fig.savefig(output_dir / "SC_linear_heatmap.png", dpi=200)
    plt.close(fig)

    print("Saved: SC_linear_heatmap.png")




    # --------------------------------------------------------
    # 4. EDGE-WEIGHT DISTRIBUTION
    # --------------------------------------------------------
    # Plot log10 of positive off-diagonal edge weights.
    # Unlike log10(SC + 1), this preserves variation below 1.

    fig, ax = plt.subplots(figsize=(9, 6))

    ax.hist(
        np.log10(positive_edges),
        bins=50,
        color="steelblue"
    )

    ax.set_yscale("log")

    ax.set_xlabel("log10(positive SC edge weight)")
    ax.set_ylabel(f"Number of {edge_label.lower()} (log scale)")
    ax.set_title(f"Edge-Weight Distribution: {matrix_name}")

    fig.tight_layout()
    fig.savefig(
        output_dir / "SC_edge_weight_distribution.png",
        dpi=200
    )
    plt.close(fig)

    print("Saved: SC_edge_weight_distribution.png")




    # --------------------------------------------------------
    # 5. ROI-SIZE DEPENDENCE
    # --------------------------------------------------------
    # Compare seed ROI voxel counts against connectivity strength.
    # For directed matrices, row strength represents outgoing
    # connectivity. A symlog Y-axis keeps disconnected ROIs visible.

    if sc_path.stem == "SC_fractional_directed":
        node_strength = SC_offdiag.sum(axis=0)
        strength_label = "Incoming fractional connectivity"
    else:
        node_strength = SC_offdiag.sum(axis=1)

    fig, ax = plt.subplots(figsize=(9, 7))

    ax.scatter(
        seed_voxels,
        node_strength,
        color="steelblue",
        alpha=0.7,
        s=50
    )

    ax.set_xscale("log")

    # Use log-like scaling while retaining zero-strength ROIs.
    positive_strength = node_strength[node_strength > 0]

    if np.all(node_strength > 0):
        ax.set_yscale("log")
    else:
        ax.set_yscale("symlog", linthresh=node_strength[node_strength > 0].min() / 10)

    ax.set_xlabel("Seed ROI size (voxels)")
    ax.set_ylabel(f"{strength_label} ({ax.get_yscale()} scale)")
    ax.set_title(f"ROI Size vs. Connectivity Strength: {matrix_name}")
    ax.grid(True, alpha=0.2)

    fig.tight_layout()
    fig.savefig(
        output_dir / "SC_roi_size_dependence.png",
        dpi=200
    )
    plt.close(fig)

    print("Saved: SC_roi_size_dependence.png")




    # --------------------------------------------------------
    # 6. REPORT COMPLETION
    # --------------------------------------------------------

    print(f"Scientific QC complete: {sc_path.name}")
    print(f"Output directory: {output_dir}")




# ============================================================
# EXECUTE SCRIPT
# ============================================================

if __name__ == "__main__":
    main()
