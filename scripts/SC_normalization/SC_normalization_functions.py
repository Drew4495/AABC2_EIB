#!/usr/bin/env python3

# ============================================================
# STRUCTURAL CONNECTIVITY NORMALIZATION
# ============================================================
# PURPOSE:
# Define reusable transformations of structural connectivity
# matrices, including normalization and symmetrization.
#
# INPUTS:
#   - NumPy structural connectivity matrix (N x N)
#   - ROI sizes, sampling parameters, or other metadata
#     required by the selected method
#
# OUTPUTS:
#   - Transformed NumPy connectivity matrix (N x N)
# ============================================================

import numpy as np




# ============================================================
# 1. SYMMETRIZATION
# ============================================================

def symmetrize(SC, method="mean"):
    """
    Make a directed connectivity matrix symmetric.

    Methods:
        mean: (C_ij + C_ji) / 2
        sum:   C_ij + C_ji

    Interpretation:
        Treats connectivity between two regions as undirected
        while preserving their combined or average weight. Also
        sets the diagonal to zero.
    """
    SC = np.asarray(SC, dtype=float)

    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a square 2D array.")

    if method == "mean":
        SC_sym = (SC + SC.T) / 2
    elif method == "sum":
        SC_sym = SC + SC.T
    else:
        raise ValueError(f"Unknown symmetrization method: {method}")

    np.fill_diagonal(SC_sym, 0)

    return SC_sym





# ============================================================
# 2. SAMPLE-COUNT NORMALIZATION
# ============================================================

def normalize__sample_count(SC, num_samples):
    """
    Normalize by the number of samples launched per seed voxel.

    Formula:
        W_ij = C_ij / P

    Output:
        Directed matrix.
    """
    SC = np.asarray(SC, dtype=float)

    if not np.isfinite(num_samples) or num_samples <= 0:
        raise ValueError("num_samples must be a positive finite number.")

    SC_normalized = SC / num_samples

    np.fill_diagonal(SC_normalized, 0)

    return SC_normalized




# ============================================================
# 3. SEED-SIZE NORMALIZATION
# ============================================================

def normalize__seed_size(SC, seed_voxels, num_samples):
    """
    Normalize by the total number of initiated samples per ROI.

    Formula:
        W_ij = C_ij / (V_i * P)

    Interpretation:
        Target-reaching counts per initiated sample.
        Removes the direct contribution of seed voxel count.

    Input:
        SC: structural connectome (2d array)
        seed_voxels: Seed voxel counts per ROI (1d array)
        num_samples: Total number of sample per seed voxel (scalar, shared across all ROIs)

    Output:
        Directed matrix.
    """
    SC = np.asarray(SC, dtype=float)
    seed_voxels = np.asarray(seed_voxels, dtype=float)

    # Check required parameters
    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a 2D square matrix")
    if seed_voxels.shape != (SC.shape[0], ) or np.any(~np.isfinite(seed_voxels)) or np.any(seed_voxels <= 0):
        raise ValueError("seed_voxels must be a 1D array with positive values")
    if not np.isfinite(num_samples) or num_samples <= 0:
        raise ValueError("num_samples must be positive and finite")

    # Divide each seed row by its total number of initiated samples
    SC_normalized = SC / (seed_voxels[:, None] * num_samples)
    np.fill_diagonal(SC_normalized, 0.0)

    return SC_normalized




# ============================================================
# 4. POOLED ROI-SIZE NORMALIZATION
# ============================================================

def normalize__pooled_roi_size(SC, seed_voxels, num_samples):
    """
    Normalize summed bidirectional counts by combined ROI size.

    Formula:
        W_ij = (C_ij + C_ji) / [P * (V_i + V_j)]

    Interpretation:
        Pooled bidirectional connectivity per initiated sample.
        Inspired by Liang's normalization approach.

    Input:
        SC: structural connectome (2d array)
        seed_voxels: Seed voxel counts per ROI (1d array)
        num_samples: Total number of sample per seed voxel (scalar, shared across all ROIs) 

    Output:
        Symmetric matrix.
    """
    SC = np.asarray(SC, dtype=float)
    seed_voxels = np.asarray(seed_voxels, dtype=float)

    # Check required parameters
    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a 2D square matrix")
    if seed_voxels.shape != (SC.shape[0],) or np.any(~np.isfinite(seed_voxels)) or np.any(seed_voxels <= 0):
        raise ValueError("seed_voxels must contain one positive, finite count per ROI.")
    if not np.isfinite(num_samples) or num_samples <= 0:
        raise ValueError("num_samples must be positive and finite.")

    # Combine both directions and their seed sizes
    combined_counts = SC + SC.T
    combined_voxels = seed_voxels[:, None] + seed_voxels[None, :] # broadcasting simplifies

    # Normalize by total sampling effort from both ROIs
    SC_normalized = combined_counts / (combined_voxels * num_samples)
    np.fill_diagonal(SC_normalized, 0)

    return SC_normalized




# ============================================================
# 5. GEOMETRIC ROI-SIZE NORMALIZATION
# ============================================================

def normalize__geometric_roi_size(SC, seed_voxels, num_samples):
    """
    Normalize bidirectional connectivity by geometric ROI size.

    Formula:
        W_ij = (C_ij + C_ji) / [2 * P * sqrt(V_i * V_j)]

    Interpretation:
        Alternative size correction involving both regions.
        Sensitive to the relative sizes of the two ROIs.

    Output:
        Symmetric matrix.
    """
    SC = np.asarray(SC, dtype=float)
    seed_voxels = np.asarray(seed_voxels, dtype=float)

    # Check required parameters
    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a 2D square matrix")
    if seed_voxels.shape != (SC.shape[0],) or np.any(~np.isfinite(seed_voxels)) or np.any(seed_voxels <= 0):
        raise ValueError("seed_voxels must contain one positive, finite count per ROI.")
    if not np.isfinite(num_samples) or num_samples <= 0:
        raise ValueError("num_samples must be positive and finite.")

    # Combine connectivity from both directions
    combined_counts = SC + SC.T

    # Calculate geometric mean ROI size for every ROI pair
    geometric_voxels = np.sqrt(seed_voxels[:, None] * seed_voxels[None, :])

    # Normalize by geometric ROI size and sampling intensity
    SC_normalized = combined_counts / (2 * geometric_voxels * num_samples)

    np.fill_diagonal(SC_normalized, 0)

    return SC_normalized




# ============================================================
# 6. VALID-STREAMLINE NORMALIZATION
# ============================================================

def normalize__valid_streamlines(SC, waytotal):
    """
    Normalize each row by its accepted streamline count.

    Formula:
        W_ij = C_ij / waytotal_i

    Interpretation:
        Target-reaching counts relative to the total number
        of accepted trajectories from the seed ROI.

    Output:
        Directed matrix.
    """
    SC = np.asarray(SC, dtype=float)
    waytotal = np.asarray(waytotal, dtype=float)

    # Check required normalization parameters.
    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a square matrix.")
    if waytotal.shape != (SC.shape[0],) or np.any(~np.isfinite(waytotal)) or np.any(waytotal <= 0):
        raise ValueError("waytotal must contain one positive, finite count per ROI")

    # Divide each seed row by its number of accepted trajectories
    SC_normalized = SC / waytotal[:, None]

    np.fill_diagonal(SC_normalized, 0)

    return SC_normalized




# ============================================================
# 7. FRACTIONAL SCALING
# ============================================================

def normalize__fractional_scaling(SC):
    """
    Normalize each row by its total outgoing connectivity.

    Formula:
        W_ij = C_ij / sum_k(C_ik)

    Interpretation:
        Relative allocation of outgoing connectivity across
        target ROIs. Produces a row-stochastic matrix for
        nodes with nonzero outgoing connectivity.

    Output:
        Directed matrix, generally asymmetric.
    """
    SC = np.asarray(SC, dtype=float)

    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a square matrix.")
    if np.any(~np.isfinite(SC)) or np.any(SC < 0):
        raise ValueError("SC must contain finite, nonnegative weights.")

    # Exclude self-connections.
    SC_offdiag = SC.copy()
    np.fill_diagonal(SC_offdiag, 0)

    # Calculate the total outgoing connectivity of each ROI.
    row_strength = SC_offdiag.sum(axis=1, keepdims=True)

    # Normalize each row, leaving zero-strength rows unchanged.
    SC_normalized = np.divide(
        SC_offdiag,
        row_strength,
        out=np.zeros_like(SC_offdiag),
        where=row_strength > 0
    )

    return SC_normalized




# ============================================================
# 8. GLOBAL NORMALIZATION
# ============================================================

def normalize__global(SC, method="spectral_radius", custom_scalar=None):
    """
    Normalize the entire matrix by one global scalar.

    Methods:
        max:             Divide by maximum edge weight.
        total:           Divide by total matrix weight.
        spectral_radius: Divide by spectral radius.
        custom_scalar:   Divide by custom scalar.

    Interpretation:
        Preserves relative edge weights while changing the
        overall network scale.

    Output:
        Same directionality as the input matrix.
    """
    SC = np.asarray(SC, dtype=float)

    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a square matrix.")
    if np.any(~np.isfinite(SC)) or np.any(SC < 0):
        raise ValueError("SC must contain finite, nonnegative weights.")

    # Exclude self-connections.
    SC_offdiag = SC.copy()
    np.fill_diagonal(SC_offdiag, 0)

    # Calculate the selected global normalization factor.
    if method == "max":
        scale = np.max(SC_offdiag)

    elif method == "total":
        scale = np.sum(SC_offdiag)

    elif method == "spectral_radius":
        eigenvalues = np.linalg.eigvals(SC_offdiag)
        scale = np.max(np.abs(eigenvalues))

    elif method == "custom_scalar":
        if custom_scalar is None:
            raise ValueError("custom_scalar must be provided.")
        scale = custom_scalar

    else:
        raise ValueError(f"Unknown global normalization method: {method}")

    if not np.isfinite(scale) or scale <= 0:
        raise ValueError("Global normalization factor must be positive and finite.")

    SC_normalized = SC_offdiag / scale

    return SC_normalized




# ============================================================
# 9. SYMMETRIC DEGREE NORMALIZATION
# ============================================================

def normalize__symmetric_degree(SC):
    """
    Normalize a symmetric connectivity matrix by node strength.

    Formula:
        W_normalized = D^(-1/2) * W * D^(-1/2)

        D_ii = sum_j(W_ij)

    Interpretation:
        Corrects for node-strength differences while preserving
        symmetry. Useful for network-based analyses.

    Input:
        Symmetric, nonnegative connectivity matrix.

    Output:
        Symmetric matrix.
    """
    SC = np.asarray(SC, dtype=float)

    if SC.ndim != 2 or SC.shape[0] != SC.shape[1]:
        raise ValueError("SC must be a square matrix.")
    if np.any(~np.isfinite(SC)) or np.any(SC < 0):
        raise ValueError("SC must contain finite, nonnegative weights.")
    if not np.allclose(SC, SC.T):
        raise ValueError("SC must be symmetric.")

    # Exclude self-connections.
    SC_offdiag = SC.copy()
    np.fill_diagonal(SC_offdiag, 0)

    # Calculate total connectivity strength of each ROI.
    node_strength = SC_offdiag.sum(axis=1)

    # Calculate inverse square-root strengths.
    inv_sqrt_strength = np.zeros_like(node_strength)
    valid = node_strength > 0

    inv_sqrt_strength[valid] = 1 / np.sqrt(node_strength[valid])

    # Normalize each edge by the strengths of both connected ROIs.
    SC_normalized = (
            SC_offdiag
            * inv_sqrt_strength[:, None]
            * inv_sqrt_strength[None, :]
    )

    return SC_normalized
