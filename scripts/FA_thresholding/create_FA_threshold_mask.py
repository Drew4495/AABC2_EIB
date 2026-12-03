#!/usr/bin/env python3

# ==============================
# Create FA Threshold Mask
# ==============================
# Retain valid tensor voxels with FA >= the requested threshold.
# Preserve original diffusion maps and anatomical masks.
# Input validity mask comes from check_diffusion_tensor_fit.py.
# Outputs: one binary NIfTI mask and a terminal QC summary.

# ------------------------------
# Import required libraries
# ------------------------------
import argparse
from pathlib import Path

import numpy as np


# ------------------------------
# Parse command-line arguments
# ------------------------------
def parse_args():
    parser = argparse.ArgumentParser(
        description=__doc__ or "Create a validity-aware binary FA threshold mask."
    )
    parser.add_argument("dti_prefix", type=Path,
                        help="DTIFIT output prefix (without metric suffix)")
    parser.add_argument("--threshold", type=float, default=0.18,
                        help="Minimum FA for inclusion (default: 0.18)")
    parser.add_argument("--output-dir", type=Path, required=True,
                        help="Directory for the output mask")
    args = parser.parse_args()

    # Reject thresholds outside the physical FA range, including NaN/Inf.
    if not np.isfinite(args.threshold) or not 0 <= args.threshold <= 1:
        parser.error("--threshold must be finite and between 0 and 1.")
    return args


# ------------------------------
# Validate input arrays and apply FA threshold
# ------------------------------
def threshold_fa(fa, validity, threshold):
    # Validate inputs even when called directly rather than through the CLI.
    if not np.isfinite(threshold) or not 0 <= threshold <= 1:
        raise ValueError("FA threshold must be finite and between 0 and 1.")
    if fa.ndim != 3 or validity.shape != fa.shape:
        raise ValueError("Expected two matching 3D arrays.")
    if not np.all(np.isin(validity, [0, 1])):
        raise ValueError("Tensor-validity mask must be binary (0 or 1).")

    # Convert the saved binary validity mask to a Boolean selection.
    valid = validity == 1
    if not np.any(valid):
        raise ValueError("Tensor-validity mask is empty.")

    # Every voxel marked valid must have finite FA within [0, 1].
    # Eigenvalue QC was already performed when the validity mask was created.
    valid_fa = fa[valid]
    if np.any(~np.isfinite(valid_fa) | (valid_fa < 0) | (valid_fa > 1)):
        raise ValueError("Invalid FA values found inside the tensor-validity mask.")

    # Retain only valid tensors meeting the inclusive FA threshold.
    # Store the resulting binary mask as unsigned 8-bit integers.
    return (valid & (fa >= threshold)).astype(np.uint8)


# ------------------------------
# Main workflow
# ------------------------------
def main():
    args = parse_args()
    import nibabel as nib

    # ------------------------------
    # Load input NIfTI images
    # ------------------------------
    # Derive both input paths from the same DTIFIT output prefix.
    fa_path = Path(f"{args.dti_prefix}_FA.nii.gz")
    validity_path = Path(f"{args.dti_prefix}_valid_tensor_mask.nii.gz")

    fa_img = nib.load(fa_path)
    validity_img = nib.load(validity_path)

    # ------------------------------
    # Verify spatial compatibility
    # ------------------------------
    # Matching shape and affine ensure a voxel-wise intersection on the same grid.
    if len(fa_img.shape) != 3 or validity_img.shape != fa_img.shape:
        raise ValueError("FA map and validity mask must have matching 3D shapes.")
    if not (
        np.isfinite(fa_img.affine).all()
        and np.isfinite(validity_img.affine).all()
        and np.allclose(
            fa_img.affine, validity_img.affine, atol=1e-5, rtol=0
        )
    ):
        raise ValueError("FA map and validity mask have incompatible affines.")

    print("PASS: Input images are spatially compatible.")

    # ------------------------------
    # Generate FA threshold mask
    # ------------------------------
    # Load voxel values and intersect the FA criterion with tensor validity.
    fa = fa_img.get_fdata()
    validity = validity_img.get_fdata()
    mask = threshold_fa(fa, validity, args.threshold)

    # ------------------------------
    # Save binary mask
    # ------------------------------
    # Encode the threshold in the filename (e.g., 0.18 becomes 0p18).
    threshold_tag = np.format_float_positional(
        args.threshold, trim="-"
    ).replace(".", "p")
    output_path = args.output_dir / (
        f"{args.dti_prefix.name}_FA_ge_{threshold_tag}_mask.nii.gz"
    )
    args.output_dir.mkdir(parents=True, exist_ok=True)

    # Reuse the FA image geometry but store binary rather than scalar data.
    mask_img = nib.Nifti1Image(
        mask, fa_img.affine, header=fa_img.header.copy()
    )
    mask_img.set_data_dtype(np.uint8)
    # Reset scaling, intent and display range for a binary mask.
    mask_img.header.set_slope_inter(1.0, 0.0)
    mask_img.header.set_intent("none")
    mask_img.header["cal_min"] = 0
    mask_img.header["cal_max"] = 1
    # Preserve both NIfTI spatial transforms and their coordinate codes.
    qform, qcode = fa_img.get_qform(coded=True)
    sform, scode = fa_img.get_sform(coded=True)
    mask_img.set_qform(qform, int(qcode))
    mask_img.set_sform(sform, int(scode))

    # Repeating the same fit and threshold replaces only the generated mask.
    if output_path.exists():
        print(f"Replacing existing threshold mask: {output_path}")
    nib.save(mask_img, output_path)

    # ------------------------------
    # Verify saved mask
    # ------------------------------
    # Reload the file to verify geometry, datatype and exact voxel values.
    saved = nib.load(output_path)
    if (
        saved.shape != fa_img.shape
        or not np.allclose(saved.affine, fa_img.affine, atol=1e-5, rtol=0)
        or saved.get_data_dtype() != np.dtype(np.uint8)
        or not np.array_equal(saved.get_fdata(), mask)
    ):
        raise ValueError("Saved FA threshold mask failed verification.")

    # ------------------------------
    # Report retention statistics
    # ------------------------------
    # Use valid tensor voxels as the denominator, not the entire brain mask.
    n_valid = np.count_nonzero(validity)
    n_retained = np.count_nonzero(mask)

    print("\n===== FA threshold mask summary =====")
    print(f"FA threshold: {args.threshold}")
    print(f"Valid tensor voxels: {n_valid}")
    print(f"Retained voxels: {n_retained}")
    print(f"Excluded valid voxels (below threshold): {n_valid - n_retained}")
    print(f"Retention among valid tensor voxels: {100*n_retained/n_valid:.4f}%")
    # An empty mask is a valid threshold result, but cannot seed tractography.
    if n_retained:
        retained_fa = fa[mask == 1]
        print(f"Retained FA range: {retained_fa.min():.6f} to {retained_fa.max():.6f}")
    else:
        print("WARNING: Threshold mask is empty; do not use for tractography.")
    print(f"Output mask: {output_path}")
    print("PASS: Saved FA threshold mask verified.")


# ------------------------------
# Script entry point
# ------------------------------
if __name__ == "__main__":
    main()
