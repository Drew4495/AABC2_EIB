#!/usr/bin/env python3


# ==============================
# DK + aseg Atlas Label Definitions
# ==============================
# Purpose:
# Define the 68 cortical Desikan-Killiany and 14
# subcortical aseg labels used for connectome generation.
# Maintain consistent ROI selection and ordering
# across all processing and verification scripts.


# ------------------------------
# Define cortical DK labels
# ------------------------------
# Exclude unknown cortical labels (1000 and 2000)
# Exclude corpus callosum labels (1004 and 2004)

LEFT_CORTICAL_LABELS = list(range(1001, 1004)) + list(range(1005, 1036))
RIGHT_CORTICAL_LABELS = list(range(2001, 2004)) + list(range(2005, 2036))


# ------------------------------
# Define subcortical aseg labels
# ------------------------------
# Left and right labels, respectively:
# Thalamus:          10, 49
# Caudate:           11, 50
# Putamen:           12, 51
# Pallidum:          13, 52
# Hippocampus:       17, 53
# Amygdala:          18, 54
# Nucleus accumbens: 26, 58

LEFT_SUBCORTICAL_LABELS = [10, 11, 12, 13, 17, 18, 26]
RIGHT_SUBCORTICAL_LABELS = [49, 50, 51, 52, 53, 54, 58]


# ------------------------------
# Combine labels by region type
# ------------------------------
CORTICAL_LABELS = LEFT_CORTICAL_LABELS + RIGHT_CORTICAL_LABELS
SUBCORTICAL_LABELS = LEFT_SUBCORTICAL_LABELS + RIGHT_SUBCORTICAL_LABELS


# ------------------------------
# Combine labels by hemisphere
# ------------------------------
LEFT_LABELS = LEFT_CORTICAL_LABELS + LEFT_SUBCORTICAL_LABELS
RIGHT_LABELS = RIGHT_CORTICAL_LABELS + RIGHT_SUBCORTICAL_LABELS


# ------------------------------
# Define ordered connectome labels
# ------------------------------
ROI_LABELS = CORTICAL_LABELS + SUBCORTICAL_LABELS