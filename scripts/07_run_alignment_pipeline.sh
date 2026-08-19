#!/usr/bin/env bash
# 07_run_alignment_pipeline.sh
#
# Kick off the trim -> align -> markdup stage via an internal DNA-seq
# alignment pipeline tool (not included in this repo -- swap in whatever
# your own institution/lab uses, e.g. nf-core/sarek, a Snakemake workflow,
# or your own wrapper around BWA-MEM + Picard/GATK).
#
# This script just shows how the two manifests produced earlier
# (06_make_trimmed_fastq_yaml.sh output, and config/pipeline_config.example.yaml)
# get passed to that tool.
#
# Usage:
#   ./07_run_alignment_pipeline.sh <pipeline_config.yaml> <sample_manifest.yaml>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

PIPELINE_CONFIG="${1:-${PROJECT_ROOT}/config/pipeline_config.example.yaml}"
SAMPLE_MANIFEST="${2:-${PROJECT_ROOT}/data/generated_manifest.yaml}"
ALIGN_PIPELINE_SCRIPT="${ALIGN_PIPELINE_SCRIPT:-/path/to/your/alignment_pipeline.pl}"

module load perl
module load samtools

perl "${ALIGN_PIPELINE_SCRIPT}" \
  -t "${PIPELINE_CONFIG}" \
  -d "${SAMPLE_MANIFEST}" \
  --preprocessing \
  -c slurm \
  --remove
