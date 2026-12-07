#!/usr/bin/env python3

# ============================================================
# CALCULATE RAW STRUCTURAL CONNECTIVITY FROM PROBTRACKX --os2t
# ============================================================
#
# PURPOSE:
# Construct a raw, directed structural connectivity matrix
# from FSL Probtrackx seed-to-target classification maps.
#
# SCIENTIFIC METHOD:
# For each seed ROI i and target ROI j:
#
#   C[i,j] = sum of voxel values in the --os2t image
#    for seed ROI i and target ROI j
#
# INPUTS:
#   count_map_paths:
#       2D ordered collection of --os2t NIfTI image paths.
#       Rows = seed ROIs; columns = target ROIs.
#
# OUTPUT:
#   SC_raw:
#       N x N raw directed connectivity matrix.
# ============================================================

import numpy as np
import nibabel as nib




# ============================================================
# CALCULATE_OS2T_MATRIX
# ============================================================

def calculate_os2t_matrix(count_map_paths):
    """
    Calculate a raw, directed connectivity matrix from
    Probtrackx --os2t classification images.

    Returns
    -------
    SC_raw : numpy.ndarray
        N x N matrix of raw directed connection weights.
    """

    # VALIDATE SCIENTIFIC INPUTS
    # --------------------------------------------------------
    # Ensure every seed ROI has a corresponding FULL row of target ROIs.
    n_rois = len(count_map_paths)
    if n_rois == 0 or any(len(row) != n_rois for row in count_map_paths):
        raise ValueError("count_map_paths must be a nonempty NxN collection.")


    # Calculate connectivity
    # --------------------------------------------------------
    # INITIALIZE CONNECTIVITY MATRIX
    SC_raw = np.zeros((n_rois, n_rois), dtype=np.float64)

    # iterate over seed ROIs
    for i in range(n_rois):
        # iterate over target ROIs
        for j in range(n_rois):
            # load count_map for seed i and target j
            count_map = nib.load(count_map_paths[i][j])
            # Sum teh seed-voxel counts to obtain the raw connection weight
            SC_raw[i, j] = np.sum(np.asanyarray(count_map.dataobj), dtype=np.float64)

    return SC_raw


