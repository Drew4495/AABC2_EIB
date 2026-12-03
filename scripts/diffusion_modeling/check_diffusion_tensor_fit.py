#!/usr/bin/env python3


# ==============================
# Check Diffusion Tensor Fit
# ==============================
# Purpose:
# Verify spatial and numerical integrity of
# DTIFIT estimates, generate a binary tensor
# validity mask, and save a numerical QC report.


# ------------------------------
# Import required libraries
# ------------------------------
import sys
import csv
from pathlib import Path

import numpy as np
import nibabel as nib


# ------------------------------
# Load input arguments
# ------------------------------
dti_prefix = Path(sys.argv[1])
mask_path = Path(sys.argv[2])

mask_img = nib.load(mask_path)
mask = mask_img.get_fdata()

# Verify brain mask integrity
if mask.ndim != 3:
    raise ValueError("Expected a 3D brain mask.")

if not np.all(np.isin(mask, [0, 1])):
    raise ValueError("Brain mask contains nonbinary values.")

brain = mask == 1
n_brain = np.count_nonzero(brain)

if n_brain == 0:
    raise ValueError("Brain mask is empty.")


# ------------------------------
# Load and verify tensor images
# ------------------------------
def load_image(path):

    img = nib.load(path)

    # Verify matching image dimensions
    if img.shape != mask_img.shape:
        raise ValueError(f"Shape mismatch: {path}")

    # Verify matching spatial transformations
    if not np.allclose(
        img.affine,
        mask_img.affine,
        atol=1e-5,
        rtol=0
    ):
        raise ValueError(f"Affine mismatch: {path}")

    return img.get_fdata()


print("===== Loading diffusion tensor maps =====")

fa = load_image(f"{dti_prefix}_FA.nii.gz")
l1 = load_image(f"{dti_prefix}_L1.nii.gz")
l2 = load_image(f"{dti_prefix}_L2.nii.gz")
l3 = load_image(f"{dti_prefix}_L3.nii.gz")

print("PASS: All loaded images are spatially compatible.")


# ------------------------------
# Identify invalid tensor estimates
# ------------------------------

# Nonfinite values (NaN or infinity)
finite = (
    np.isfinite(fa)
    & np.isfinite(l1)
    & np.isfinite(l2)
    & np.isfinite(l3)
)

# Negative eigenvalues
negative_eigenvalue = (
    (l1 < 0)
    | (l2 < 0)
    | (l3 < 0)
)

# FA outside its theoretical range
invalid_fa = (fa < 0) | (fa > 1)

# Degenerate tensor estimates
zero_tensor = (
    (l1 == 0)
    & (l2 == 0)
    & (l3 == 0)
)

# Combine all invalidity criteria
invalid = (
    ~finite
    | negative_eigenvalue
    | invalid_fa
    | zero_tensor
)

# Restrict valid tensor estimates to brain mask
valid = brain & ~invalid

n_valid = np.count_nonzero(valid)
n_invalid = np.count_nonzero(brain & invalid)

if n_valid == 0:
    raise ValueError("No valid tensor estimates remain.")


# ------------------------------
# Generate numerical QC report
# ------------------------------
conditions = {
    "nonfinite_estimates": ~finite,
    "fa_below_zero": fa < 0,
    "fa_above_one": fa > 1,
    "fa_equal_zero": fa == 0,
    "negative_l1": l1 < 0,
    "negative_l2": l2 < 0,
    "negative_l3": l3 < 0,
    "any_negative_eigenvalue": negative_eigenvalue,
    "all_eigenvalues_zero": zero_tensor,
    "invalid_tensor": invalid,
    "valid_tensor": valid,
}

report = {
    "dti_prefix": str(dti_prefix),
    "total_brain_voxels": n_brain,
}

print("\n===== Diffusion tensor numerical QC =====")
print("Total brain-mask voxels:", n_brain)

for name, condition in conditions.items():

    n_voxels = np.count_nonzero(condition & brain)
    percentage = 100 * n_voxels / n_brain

    report[f"{name}_voxels"] = n_voxels
    report[f"{name}_percent"] = percentage

    print(
        f"{name}: "
        f"{n_voxels} ({percentage:.4f}%)"
    )


# ------------------------------
# Calculate FA statistics for valid tensors
# ------------------------------
valid_fa = fa[valid]

report["valid_fa_min"] = float(np.min(valid_fa))
report["valid_fa_max"] = float(np.max(valid_fa))
report["valid_fa_mean"] = float(np.mean(valid_fa))
report["valid_fa_median"] = float(np.median(valid_fa))
report["valid_fa_std"] = float(np.std(valid_fa))

print("\n===== FA statistics for valid tensors =====")

print("Minimum FA:", report["valid_fa_min"])
print("Maximum FA:", report["valid_fa_max"])
print("Mean FA:", report["valid_fa_mean"])
print("Median FA:", report["valid_fa_median"])
print("FA standard deviation:", report["valid_fa_std"])


# ------------------------------
# Create tensor-validity mask
# ------------------------------
valid_mask = valid.astype(np.uint8)

valid_mask_path = Path(
    f"{dti_prefix}_valid_tensor_mask.nii.gz"
)

valid_img = nib.Nifti1Image(
    valid_mask,
    mask_img.affine,
    header=mask_img.header.copy()
)

valid_img.set_data_dtype(np.uint8)

# Preserve original spatial transformation metadata
qform, qcode = mask_img.get_qform(coded=True)
sform, scode = mask_img.get_sform(coded=True)

if qform is not None:
    valid_img.set_qform(qform, int(qcode))

if sform is not None:
    valid_img.set_sform(sform, int(scode))

nib.save(valid_img, valid_mask_path)


# ------------------------------
# Verify saved validity mask
# ------------------------------
saved_mask = load_image(valid_mask_path)

if not np.array_equal(saved_mask, valid_mask):
    raise ValueError("Saved validity mask differs from expected mask.")

print("\nPASS: Saved tensor-validity mask verified.")


# ------------------------------
# Save numerical QC report
# ------------------------------
report_path = Path(f"{dti_prefix}_tensor_QC.csv")

with open(report_path, "w", newline="") as f:

    writer = csv.DictWriter(
        f,
        fieldnames=list(report.keys())
    )

    writer.writeheader()
    writer.writerow(report)


# ------------------------------
# Completion
# ------------------------------
print("\n===== Diffusion tensor QC summary =====")

print("Total brain voxels:", n_brain)
print("Valid tensor voxels:", n_valid)
print("Invalid tensor voxels:", n_invalid)
print(f"Valid tensors: {100*n_valid/n_brain:.4f}%")

print("Validity mask:", valid_mask_path)
print("QC report:", report_path)

print("PASS: Diffusion tensor QC completed.")
