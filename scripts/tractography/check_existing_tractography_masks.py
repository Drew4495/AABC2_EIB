
#!/usr/bin/env python3

# ==============================
# Check Existing Tractography Masks
# ==============================
# Purpose:
# Determine whether an existing FA-restricted mask directory is complete.
# Read-only checker called by the master in AUTO mode.
#
# Exit codes:
#   0 = Reusable outputs
#  10 = Outputs absent
#  11 = Incomplete or invalid outputs


# ------------------------------
# Parse arguments
# ------------------------------
import argparse
import csv
import sys
from pathlib import Path

parser = argparse.ArgumentParser(
    description="Validate existing tractography-mask outputs."
)
parser.add_argument("output_dir", type=Path)
parser.add_argument("--expected-rois", type=int, default=82)
args = parser.parse_args()

output_dir = args.output_dir

if not output_dir.exists():
    print(f"INFO: Tractography masks not yet generated: {output_dir}")
    sys.exit(10)

if not output_dir.is_dir() or output_dir.is_symlink():
    print(f"ERROR: Expected ordinary output directory: {output_dir}", file=sys.stderr)
    sys.exit(11)


# ------------------------------
# Check tracking mask and manifest
# ------------------------------
tracking_mask = output_dir / "tracking_mask.nii.gz"
manifest_path = output_dir / "roi_manifest.csv"
mask_dir = output_dir / "roi_masks"

if (not tracking_mask.is_file() or tracking_mask.stat().st_size == 0
        or not manifest_path.is_file() or manifest_path.stat().st_size == 0
        or not mask_dir.is_dir()):

    print(
        "ERROR: Missing tracking mask, ROI manifest, or ROI mask directory.",
        file=sys.stderr
    )
    sys.exit(11)


# ------------------------------
# Verify manifest and restricted ROI files
# ------------------------------
try:
    with manifest_path.open(newline="") as file:
        reader = csv.DictReader(file)
        required = {
            "label_id", "filename", "n_voxels",
            "n_anatomical_voxels", "retention_percent"
        }

        if not required.issubset(reader.fieldnames or []):
            raise ValueError("Manifest is missing required columns.")

        rows = list(reader)

    if len(rows) != args.expected_rois:
        raise ValueError(
            f"Expected {args.expected_rois} ROIs; found {len(rows)}."
        )

    labels = set()
    filenames = set()

    for row in rows:
        label = int(row["label_id"])
        count = int(row["n_voxels"])
        original = int(row["n_anatomical_voxels"])
        retention = float(row["retention_percent"])
        filename = row["filename"]

        if (label <= 0 or label in labels
                or count <= 0 or count > original
                or filename != f"FA_ROI_{label}.nii.gz"
                or filename in filenames
                or not 0 <= retention <= 100):
            raise ValueError(f"Invalid manifest row for ROI {label}.")

        path = mask_dir / filename

        if not path.is_file() or path.stat().st_size == 0:
            raise ValueError(f"Missing or empty ROI mask: {path}")

        labels.add(label)
        filenames.add(filename)

    existing = {
        path.name for path in mask_dir.glob("FA_ROI_*.nii.gz")
    }

    if existing != filenames:
        raise ValueError("Restricted ROI masks differ from the manifest.")

except (OSError, ValueError, TypeError, KeyError) as error:
    print(f"ERROR: Incomplete tractography masks: {error}", file=sys.stderr)
    sys.exit(11)

print(f"PASS: Reusable tractography masks found ({len(rows)} ROIs).")
