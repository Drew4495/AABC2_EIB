#!/usr/bin/env python3

# ==============================
# Prepare Tractography Masks
# ==============================
# Create FA-restricted anatomical ROIs and a restricted tracking domain.
# Preserve the original anatomical masks and BedpostX brain mask.
# Preserve manifest ordering and record the actual seed/target voxel counts.
# The master controls execution and reuse decisions.


# ------------------------------
# Import required libraries
# ------------------------------
import argparse
import csv
import shutil
import tempfile
import uuid
from pathlib import Path

import numpy as np


# ------------------------------
# Parse command-line arguments
# ------------------------------
def parse_args():
    parser = argparse.ArgumentParser(
        description="Prepare and verify FA-restricted tractography masks."
    )
    parser.add_argument("roi_dir", type=Path,
                        help="Anatomical ROI directory containing roi_manifest.csv")
    parser.add_argument("fa_mask", type=Path,
                        help="Validity-aware binary FA threshold mask")
    parser.add_argument("brain_mask", type=Path,
                        help="Original BedpostX brain mask")
    parser.add_argument("--output-dir", type=Path, required=True,
                        help="Output directory for the restricted masks")
    parser.add_argument("--expected-rois", type=int, default=82,
                        help="Expected number of anatomical ROIs (default: 82)")

    args = parser.parse_args()
    if args.expected_rois < 1:
        parser.error("--expected-rois must be positive.")
    return args


# ------------------------------
# Read and validate ROI manifest
# ------------------------------
def read_manifest(path, expected_rois):
    required = ["label_id", "hemisphere", "region_type", "filename", "n_voxels"]

    with path.open(newline="") as file:
        reader = csv.DictReader(file)
        if not set(required).issubset(reader.fieldnames or []):
            raise ValueError(f"Missing required manifest columns: {path}")
        rows = [{key: row[key] for key in required} for row in reader]

    if len(rows) != expected_rois:
        raise ValueError(f"Expected {expected_rois} ROIs, found {len(rows)}.")

    labels = set()
    filenames = set()

    for row in rows:
        label = int(row["label_id"])
        n_voxels = int(row["n_voxels"])
        filename = row["filename"]

        if label <= 0 or n_voxels <= 0 or label in labels:
            raise ValueError(f"Invalid or duplicate label/count: {row}")

        if (not filename or Path(filename).name != filename
                or not filename.endswith(".nii.gz") or filename in filenames):
            raise ValueError(f"Invalid or duplicate ROI filename: {filename}")

        if row["hemisphere"] not in ("L", "R"):
            raise ValueError(f"Unexpected hemisphere for ROI {label}.")

        if row["region_type"] not in ("cortical", "subcortical"):
            raise ValueError(f"Unexpected region type for ROI {label}.")

        row["label_id"] = label
        row["n_voxels"] = n_voxels
        labels.add(label)
        filenames.add(filename)

    return rows


# ------------------------------
# Load and verify binary NIfTI masks
# ------------------------------
def load_mask(path, reference=None):
    import nibabel as nib

    img = nib.load(path)

    if len(img.shape) != 3 or not np.isfinite(img.affine).all():
        raise ValueError(f"Expected a 3D image with a finite affine: {path}")

    if reference is not None and (
        img.shape != reference.shape
        or not np.allclose(img.affine, reference.affine, atol=1e-5, rtol=0)
    ):
        raise ValueError(f"Mask is not on the BedpostX brain grid: {path}")

    data = np.asanyarray(img.dataobj)

    if not np.all((data == 0) | (data == 1)):
        raise ValueError(f"Mask contains values other than 0 and 1: {path}")

    return img, data == 1


# ------------------------------
# Validate masks and apply restrictions
# ------------------------------
def restrict_rois(brain, fa, anatomical_masks):
    if brain.ndim != 3 or fa.shape != brain.shape:
        raise ValueError("Brain and FA masks must have matching 3D shapes.")

    if not brain.any() or not fa.any():
        raise ValueError("Brain mask or FA mask is empty.")

    # FA validity may extend beyond the BedpostX tracking domain.
    # Intersect both masks instead of rejecting partial coverage.
    n_fa_outside = int(np.count_nonzero(fa & ~brain))

    if n_fa_outside:
        print(f"INFO: Excluding {n_fa_outside} FA-mask voxels outside the brain mask.")

    tracking = brain & fa
    occupied = np.zeros(brain.shape, dtype=bool)
    restricted = []
    empty_labels = []

    # Store retained voxel indices rather than 82 full 3D arrays.
    # All input ROIs are validated before writing outputs.
    for row, roi in anatomical_masks:
        label = row["label_id"]

        if roi.shape != brain.shape:
            raise ValueError(f"ROI {label} has an incompatible shape.")

        indices = np.flatnonzero(roi)
        n_original = len(indices)

        if n_original == 0 or n_original != row["n_voxels"]:
            raise ValueError(f"ROI {label}: voxel count disagrees with manifest.")

        # Anatomical ROIs may extend outside the BedpostX brain mask.
        # Report this loss of coverage and apply the intersection below.
        n_outside_brain = int(np.count_nonzero(roi & ~brain))

        if n_outside_brain:
            print(f"INFO: ROI {label}: {n_outside_brain} voxels outside the brain mask.")

        if np.any(occupied.ravel()[indices]):
            raise ValueError(f"ROI {label}: overlaps another anatomical ROI.")

        occupied.ravel()[indices] = True

        # Retain voxels inside both the brain mask and FA threshold mask.
        retained = indices[tracking.ravel()[indices]]

        if not len(retained):
            empty_labels.append(label)

        restricted.append((row, retained))

    # Preserve the requirement that every ROI remain usable.
    if empty_labels:
        raise ValueError(
            f"FA restriction emptied ROIs {empty_labels}. "
            "Do not launch tracking with these masks; review the threshold."
        )

    return tracking, restricted


# ------------------------------
# Save and verify binary NIfTI masks
# ------------------------------
def save_mask(path, mask, reference):
    import nibabel as nib

    data = mask.astype(np.uint8, copy=False)
    img = nib.Nifti1Image(data, reference.affine, header=reference.header.copy())

    img.set_data_dtype(np.uint8)
    img.header.set_slope_inter(1.0, 0.0)
    img.header.set_intent("none")
    img.header["cal_min"] = 0
    img.header["cal_max"] = 1

    # Preserve the spatial transformations of the original tracking grid.
    qform, qcode = reference.get_qform(coded=True)
    sform, scode = reference.get_sform(coded=True)
    img.set_qform(qform, int(qcode))
    img.set_sform(sform, int(scode))

    nib.save(img, path)

    saved, saved_mask = load_mask(path, reference)

    if (saved.get_data_dtype() != np.dtype(np.uint8)
            or not np.array_equal(saved_mask, mask)):
        raise ValueError(f"Saved mask failed verification: {path}")


# ------------------------------
# Publish a fully generated output set
# ------------------------------
# Generate and verify all files before replacing existing outputs.
# If publication fails, restore the previous output directory.
def publish_outputs(staged_dir, output_dir):
    backup_dir = None

    if output_dir.exists():
        if not output_dir.is_dir() or output_dir.is_symlink():
            raise ValueError(f"Output path must be an ordinary directory: {output_dir}")

        backup_dir = output_dir.with_name(
            f".{output_dir.name}.backup.{uuid.uuid4().hex}"
        )
        output_dir.rename(backup_dir)

    try:
        staged_dir.rename(output_dir)

    except Exception:
        if backup_dir is not None:
            backup_dir.rename(output_dir)
        raise

    if backup_dir is not None:
        try:
            shutil.rmtree(backup_dir)
        except OSError as error:
            print(f"WARNING: Could not delete old output backup: {backup_dir}: {error}")


# ------------------------------
# Main workflow
# ------------------------------
def main():
    args = parse_args()

    roi_dir = args.roi_dir.resolve()
    output_dir = args.output_dir.absolute()
    resolved_output = output_dir.resolve()

    # Never allow generated outputs to replace anatomical input masks.
    if (resolved_output == roi_dir or roi_dir in resolved_output.parents
            or resolved_output in roi_dir.parents):
        raise ValueError("Output directory must be separate from anatomical ROIs.")

    if output_dir.is_symlink() or (output_dir.exists() and not output_dir.is_dir()):
        raise ValueError(f"Output path must be an ordinary directory: {output_dir}")

    # Load the original brain mask as the reference for all voxel-wise operations.
    reference, brain = load_mask(args.brain_mask)
    _, fa = load_mask(args.fa_mask, reference)
    rows = read_manifest(roi_dir / "roi_manifest.csv", args.expected_rois)

    print(f"Anatomical ROI directory: {roi_dir}")
    print(f"FA threshold mask: {args.fa_mask}")
    print(f"BedpostX brain mask: {args.brain_mask}")

    # Load ROI masks one at a time, preserving the manifest ordering.
    anatomical_masks = (
        (row, load_mask(roi_dir / row["filename"], reference)[1])
        for row in rows
    )

    tracking, restricted = restrict_rois(brain, fa, anatomical_masks)

    print("PASS: Input masks are binary, spatially compatible, and nonoverlapping.")
    print("PASS: All restricted ROIs are nonempty and inside the tracking domain.")

    # Generate and verify everything in a temporary sibling directory.
    output_dir.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(
        prefix=f".{output_dir.name}.staging.", dir=output_dir.parent
    ) as temporary_parent:

        staged_dir = Path(temporary_parent) / "results"
        staged_dir.mkdir()

        mask_dir = staged_dir / "roi_masks"
        mask_dir.mkdir()

        save_mask(staged_dir / "tracking_mask.nii.gz", tracking, reference)
        output_rows = []

        print("\n===== FA-restricted anatomical ROIs =====")
        print(f"{'Label':>6} {'Original':>10} {'Retained':>10} {'Retention (%)':>15}")

        for row, indices in restricted:
            label = row["label_id"]
            mask = np.zeros(brain.shape, dtype=bool)
            mask.ravel()[indices] = True

            filename = f"FA_ROI_{label}.nii.gz"
            save_mask(mask_dir / filename, mask, reference)

            # Preserve actual restricted seed/target size for normalization.
            n_original = row["n_voxels"]
            n_retained = len(indices)
            retention = 100 * n_retained / n_original

            output_rows.append({
                **row,
                "filename": filename,
                "n_voxels": n_retained,
                "n_anatomical_voxels": n_original,
                "retention_percent": f"{retention:.6f}"
            })

            print(f"{label:6d} {n_original:10d} {n_retained:10d} {retention:15.4f}")

        # Write the manifest after every generated NIfTI passes verification.
        manifest_path = staged_dir / "roi_manifest.csv"

        with manifest_path.open("w", newline="") as file:
            writer = csv.DictWriter(file, fieldnames=list(output_rows[0]))
            writer.writeheader()
            writer.writerows(output_rows)

        # Replace the existing output set only after generation succeeds.
        publish_outputs(staged_dir, output_dir)

    total_original = sum(row["n_anatomical_voxels"] for row in output_rows)
    total_retained = sum(row["n_voxels"] for row in output_rows)

    print("\n===== Tractography mask summary =====")
    print(f"Original brain voxels: {np.count_nonzero(brain)}")
    print(f"FA-restricted tracking voxels: {np.count_nonzero(tracking)}")
    print(f"Restricted ROIs: {len(output_rows)}")
    print("Empty restricted ROIs: 0")
    print(f"Original anatomical ROI voxels: {total_original}")
    print(f"Retained anatomical ROI voxels: {total_retained}")
    print(f"Pooled ROI retention: {100 * total_retained / total_original:.4f}%")
    print(f"Tracking mask: {output_dir / 'tracking_mask.nii.gz'}")
    print(f"Restricted ROI masks: {output_dir / 'roi_masks'}")
    print(f"Restricted ROI manifest: {output_dir / 'roi_manifest.csv'}")
    print("PASS: All tractography masks saved and verified.")


# ------------------------------
# Script entry point
# ------------------------------
if __name__ == "__main__":
    main()
