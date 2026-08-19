#!/usr/bin/env bash
# 08_make_bwa_bam_yaml.sh
#
# After alignment, build a simple "sample -> final BAM path" YAML manifest
# from the aligner's per-sample output directories.
#
# Usage:
#   ./08_make_bwa_bam_yaml.sh [aligned_bam_dir] [output.yaml]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

BWA_DIR="${1:-${ALIGNED_DIR}/BWA}"
OUT_YAML="${2:-${PROJECT_ROOT}/data/bwa_bams.yaml}"

echo "---" > "$OUT_YAML"

for d in "$BWA_DIR"/*; do
  if [[ -d "$d" ]]; then
    sample=$(basename "$d")
    bam="$d/${sample}_bwamem_aligned_sorted_merged_markdup.bam"
    if [[ -f "$bam" ]]; then
      echo "$sample:" >> "$OUT_YAML"
      echo "    tumour:" >> "$OUT_YAML"
      echo "        $sample: $bam" >> "$OUT_YAML"
    fi
  fi
done

echo "YAML written to $OUT_YAML"
