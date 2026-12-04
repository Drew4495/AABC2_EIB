#!/usr/bin/env python3

# ==============================
# FA Threshold Sensitivity Analysis
# ==============================
# Assess retention of anatomical DK + aseg ROIs across FA thresholds.
# Uses a previously generated FA map and tensor-validity mask.
# Writes CSV reports; never modifies the source images or ROI masks.
# Dependencies: numpy, nibabel; matplotlib only with --plot.

import argparse
import csv
import sys
from pathlib import Path

import numpy as np
import json

DEFAULT_THRESHOLDS = [0.00, 0.10, 0.15, 0.18, 0.20, 0.25, 0.30]


# ------------------------------
# Command-line arguments
# ------------------------------
def parse_args():
    parser = argparse.ArgumentParser(description=__doc__ or
        "Assess FA threshold sensitivity of anatomical DK + aseg ROIs.")
    parser.add_argument("dti_prefix", type=Path,
                        help="Tensor output prefix, without _FA.nii.gz")
    parser.add_argument("atlas", type=Path, help="DK + aseg atlas in DWI space")
    parser.add_argument("--thresholds", nargs="+", type=float,
                        default=DEFAULT_THRESHOLDS,
                        help="FA thresholds in [0, 1] (default: %(default)s)")
    parser.add_argument("--focus", type=float, default=None,
                        help="Threshold for detailed rankings; default: 0.18 if present")
    parser.add_argument("--output-dir", type=Path,
                        help="Report directory; default: participant's sensitivity_analyses folder")
    parser.add_argument("--config-dir", type=Path,
                        default=Path(__file__).resolve().parents[1] / "config",
                        help="Directory containing atlas_labels_DK_aseg.py")
    parser.add_argument("--plot", action="store_true",
                        help="Also save a PNG plot (requires matplotlib)")
    args = parser.parse_args()
    if any(not np.isfinite(t) or not 0 <= t <= 1 for t in args.thresholds):
        parser.error("All FA thresholds must be finite and in [0, 1].")
    args.thresholds = sorted(set(args.thresholds))
    if args.focus is not None and args.focus not in args.thresholds:
        parser.error("--focus must be one of the requested thresholds.")
    if args.focus is None and 0.18 in args.thresholds:
        args.focus = 0.18
    if args.output_dir is None:
        args.output_dir = args.dti_prefix.parent.parent / "sensitivity_analyses"
    return args


# ------------------------------
# Load and validate inputs
# ------------------------------
def load_inputs(prefix, atlas_path):
    import nibabel as nib

    atlas_img = nib.load(atlas_path)
    atlas = atlas_img.get_fdata()
    if atlas.ndim != 3 or not np.all(np.isfinite(atlas)):
        raise ValueError("Atlas must be a finite 3D image.")
    if not np.all(atlas == np.rint(atlas)):
        raise ValueError("Atlas contains noninteger labels.")
    if not np.all(np.isfinite(atlas_img.affine)):
        raise ValueError("Atlas affine contains nonfinite values.")

    def load_aligned(path):
        img = nib.load(path)
        if img.shape != atlas_img.shape:
            raise ValueError(f"Shape mismatch: {path}")
        if not np.allclose(img.affine, atlas_img.affine, atol=1e-5, rtol=0):
            raise ValueError(f"Affine mismatch: {path}")
        return img.get_fdata()

    fa = load_aligned(f"{prefix}_FA.nii.gz")
    mask = load_aligned(f"{prefix}_valid_tensor_mask.nii.gz")
    if not np.all(np.isin(mask, [0, 1])):
        raise ValueError("Tensor-validity mask is not binary.")
    valid = mask == 1
    if not np.any(valid):
        raise ValueError("Tensor-validity mask is empty.")
    if not np.all(np.isfinite(fa[valid]) & (fa[valid] >= 0) & (fa[valid] <= 1)):
        raise ValueError("Validity mask includes nonfinite or out-of-range FA.")
    print("PASS: Atlas, FA map and validity mask are spatially compatible.")
    return atlas, fa, valid


def load_labels(config_dir):
    sys.path.insert(0, str(config_dir.resolve()))
    from atlas_labels_DK_aseg import ROI_LABELS, LEFT_LABELS, CORTICAL_LABELS

    labels = [int(x) for x in ROI_LABELS]
    left = set(LEFT_LABELS)
    cortical = set(CORTICAL_LABELS)
    if not labels or len(labels) != len(set(labels)) or 0 in labels:
        raise ValueError("ROI_LABELS must contain unique, nonzero labels.")
    if not left.issubset(labels) or not cortical.issubset(labels):
        raise ValueError("Atlas configuration contains inconsistent label sets.")
    return labels, left, cortical


# ------------------------------
# Calculate ROI-level retention
# ------------------------------
def calculate_retention(atlas, fa, valid, labels, left, cortical, thresholds):
    rows = []
    thresholds = np.asarray(thresholds, dtype=float)
    for label in labels:
        roi = atlas == label
        n_total = int(np.count_nonzero(roi))
        if n_total == 0:
            raise ValueError(f"Empty or missing anatomical ROI: {label}")
        # Select valid measurements once; compare to every threshold.
        values = fa[roi & valid]
        n_valid = int(values.size)
        counts = np.array([np.count_nonzero(values >= t) for t in thresholds])
        if np.any(np.diff(counts) > 0):
            raise ValueError(f"Retention must be nonincreasing: ROI {label}")
        rows.append({
            "label": label,
            "hemisphere": "L" if label in left else "R",
            "region_type": "cortical" if label in cortical else "subcortical",
            "total_voxels": n_total,
            "valid_voxels": n_valid,
            "counts": counts,
            "retention": 100 * counts / n_total,
        })
    return rows


def summarize(rows, thresholds):
    summary = []
    for group in ("cortical", "subcortical", "all"):
        subset = [r for r in rows if group == "all" or r["region_type"] == group]
        if not subset:
            continue
        total = sum(r["total_voxels"] for r in subset)
        n_valid = sum(r["valid_voxels"] for r in subset)
        counts = np.stack([r["counts"] for r in subset])
        percents = np.stack([r["retention"] for r in subset])
        for i, t in enumerate(thresholds):
            n = counts[:, i]
            p = percents[:, i]
            summary.append({
                "region_type": group, "fa_threshold": t,
                "n_rois": len(subset), "total_voxels": total,
                "valid_voxels": n_valid, "retained_voxels": int(n.sum()),
                "mean_roi_retention_percent": float(p.mean()),
                "median_roi_retention_percent": float(np.median(p)),
                "min_roi_retention_percent": float(p.min()),
                "max_roi_retention_percent": float(p.max()),
                "pooled_retention_percent": float(100 * n.sum() / total),
                "empty_rois": int(np.count_nonzero(n == 0)),
                "rois_below_10_voxels": int(np.count_nonzero(n < 10)),
                "rois_below_10_percent": int(np.count_nonzero(p < 10)),
                "rois_below_25_percent": int(np.count_nonzero(p < 25)),
                "rois_below_50_percent": int(np.count_nonzero(p < 50)),
            })
    return summary


# ------------------------------
# Print terminal reports
# ------------------------------
def print_report(rows, summary, thresholds, focus):
    # Use sufficient precision to distinguish custom thresholds.
    headings = [f"{t:.12g}" for t in thresholds]
    width = max(9, max(map(len, headings)) + 1)
    print("\n===== FA threshold sensitivity analysis =====")
    print(f"{'Label':<7}{'Hemi':<6}{'Type':<13}{'Total':>7}"
          + "".join(f"{h:>{width}}" for h in headings))
    for r in rows:
        print(f"{r['label']:<7}{r['hemisphere']:<6}{r['region_type']:<13}"
              f"{r['total_voxels']:>7}"
              + "".join(f"{p:>{width}.2f}" for p in r["retention"]))

    for group in ("cortical", "subcortical", "all"):
        print(f"\n===== {group.capitalize()} ROI summary =====")
        print(f"{'FA':>{width}}{'Mean_%':>10}{'Median_%':>10}"
              f"{'Min_%':>10}{'Max_%':>10}{'Pooled_%':>10}{'Empty':>8}")
        for s in summary:
            if s["region_type"] != group:
                continue
            print(f"{s['fa_threshold']:>{width}.12g}"
                  f"{s['mean_roi_retention_percent']:>10.2f}"
                  f"{s['median_roi_retention_percent']:>10.2f}"
                  f"{s['min_roi_retention_percent']:>10.2f}"
                  f"{s['max_roi_retention_percent']:>10.2f}"
                  f"{s['pooled_retention_percent']:>10.2f}"
                  f"{s['empty_rois']:>8}")

    if focus is None:
        print("\nNo focus threshold selected; use --focus for detailed rankings.")
        return
    i = thresholds.index(focus)
    s = next(s for s in summary if s["region_type"] == "all" and s["fa_threshold"] == focus)
    print(f"\n===== Detailed assessment at FA >= {focus:g} =====")
    print("ROIs with zero retained voxels:", s["empty_rois"])
    print("ROIs with fewer than 10 retained voxels:", s["rois_below_10_voxels"])
    for cutoff in (10, 25, 50):
        print(f"ROIs retaining less than {cutoff}%:", s[f"rois_below_{cutoff}_percent"])
    for title, key in (("lowest proportional retention", "retention"),
                       ("fewest remaining voxels", "counts")):
        print(f"\n===== 15 ROIs with {title} =====")
        for r in sorted(rows, key=lambda r: r[key][i])[:15]:
            print(f"ROI {r['label']}: {r['counts'][i]}/{r['total_voxels']} voxels "
                  f"({r['retention'][i]:.2f}%)")


# ------------------------------
# Save tidy CSV reports
# ------------------------------
def write_csv(path, rows):
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


def save_reports(rows, summary, args):
    args.output_dir.mkdir(parents=True, exist_ok=True)
    stem = f"{args.dti_prefix.name}_FA_threshold"
    metadata = {"dti_prefix": str(args.dti_prefix.resolve()),
                "atlas": str(args.atlas.resolve())}
    detail = []
    for r in rows:
        for i, t in enumerate(args.thresholds):
            detail.append({
                **metadata, "label": r["label"], "hemisphere": r["hemisphere"],
                "region_type": r["region_type"], "fa_threshold": t,
                "total_voxels": r["total_voxels"], "valid_voxels": r["valid_voxels"],
                "invalid_or_outside_voxels": r["total_voxels"] - r["valid_voxels"],
                "retained_voxels": int(r["counts"][i]),
                "retention_percent": float(r["retention"][i]),
            })
    roi_path = args.output_dir / f"{stem}_ROI_retention.csv"
    summary_path = args.output_dir / f"{stem}_summary.csv"
    write_csv(roi_path, detail)
    write_csv(summary_path, [{**metadata, **s} for s in summary])
    print("\nROI report:", roi_path)
    print("Summary report:", summary_path)
    return stem


# ------------------------------
# Optional visualization
# ------------------------------
def save_plot(summary, output_path, focus):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    fig, axes = plt.subplots(1, 2, figsize=(11, 4.5), sharey=True)
    for ax, metric, title in (
        (axes[0], "mean_roi_retention_percent", "Mean ROI retention"),
        (axes[1], "pooled_retention_percent", "Pooled voxel retention"),
    ):
        for group in ("cortical", "subcortical", "all"):
            subset = [s for s in summary if s["region_type"] == group]
            if subset:
                ax.plot([s["fa_threshold"] for s in subset],
                        [s[metric] for s in subset], marker="o", label=group.capitalize())
        if focus is not None:
            ax.axvline(focus, linestyle="--", alpha=0.5, color="gray")
        ax.set(title=title, xlabel="FA threshold", ylim=(0, 102))
        ax.grid(alpha=0.2)
        ax.legend()
    axes[0].set_ylabel("Original anatomical voxels retained (%)")
    fig.tight_layout()
    fig.savefig(output_path, dpi=180, bbox_inches="tight")
    plt.close(fig)
    print("Retention plot:", output_path)


# ------------------------------
# Main execution
# ------------------------------
def main():
    args = parse_args()

    if args.plot:
        # Check optional dependency before analysis or output writing.
        import matplotlib

    labels, left, cortical = load_labels(args.config_dir)
    atlas, fa, valid = load_inputs(args.dti_prefix, args.atlas)

    rows = calculate_retention(
        atlas, fa, valid, labels, left, cortical, args.thresholds
    )

    summary = summarize(rows, args.thresholds)

    print_report(rows, summary, args.thresholds, args.focus)


    # Generate sensitivity analysis reports
    # ------------------------------
    # Remove the previous completion record before replacing reports.
    # If processing fails, incomplete results cannot be reused.
    stem = f"{args.dti_prefix.name}_FA_threshold"
    parameters_path = args.output_dir / f"{stem}_parameters.json"

    parameters_path.unlink(missing_ok=True)

    stem = save_reports(rows, summary, args)

    if args.plot:
        save_plot(
            summary,
            args.output_dir / f"{stem}_retention.png",
            args.focus
        )


    # Record parameters for future output reuse
    # ------------------------------
    # Write this record only after all requested reports are generated.
    parameters = {
        "dti_prefix": str(args.dti_prefix.resolve()),
        "atlas": str(args.atlas.resolve()),
        "thresholds": args.thresholds,
        "focus": args.focus,
        "plot": args.plot,
    }

    with parameters_path.open("w", encoding="utf-8") as file:
        json.dump(parameters, file, indent=2)

    print("Parameter record:", parameters_path)
    print("\nPASS: FA threshold sensitivity analysis completed.")


if __name__ == "__main__":
    main()
