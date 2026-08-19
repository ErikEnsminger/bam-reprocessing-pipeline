#!/usr/bin/env bash
# 02_downsample_fastq.sh
#
# Generate one per-sample SLURM job that downsamples paired FASTQs with
# seqtk (deterministic seed, so R1/R2 stay paired). Supports two input
# naming conventions:
#   --single      <stem>_R1.fastq.gz / <stem>_R2.fastq.gz            (default)
#   --multi-lane  <stem>_L00?_R1_001.fastq.gz / ..._R2_001.fastq.gz  (lanes concatenated at runtime)
#
# Usage:
#   ./02_downsample_fastq.sh --input-dir DIR [--single|--multi-lane] [--reads N]
#
# Defaults to data/example/fastq/ (--single) if --input-dir is omitted.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

MODE="single"
INPUT_DIR="${PROJECT_ROOT}/data/example/fastq"
READS_PER_MATE=25000000  # 25M reads/mate = 25M read pairs

while [[ $# -gt 0 ]]; do
  case "$1" in
    --input-dir) INPUT_DIR="$2"; shift 2 ;;
    --single) MODE="single"; shift ;;
    --multi-lane) MODE="multi-lane"; shift ;;
    --reads) READS_PER_MATE="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 1 ;;
  esac
done

OUT_DIR="${DOWNSAMPLED_DIR}"
JOB_DIR="${SH_DIR}/downsample_jobs"
mkdir -p "$OUT_DIR" "$JOB_DIR"

if [[ "$MODE" == "multi-lane" ]]; then
  stems=$(ls -1 "${INPUT_DIR}"/*_L00?_R1_001.fastq.gz 2>/dev/null \
          | sed -E 's@.*/@@; s/_L00._R1_001\.fastq\.gz$//' | sort -u)
else
  stems=$(ls -1 "${INPUT_DIR}"/*_R1.fastq.gz 2>/dev/null \
          | sed -E 's@.*/@@; s/_R1\.fastq\.gz$//' | sort -u)
fi

if [[ -z "$stems" ]]; then
  echo "No matching FASTQs found in ${INPUT_DIR} (mode=${MODE})." >&2
  exit 0
fi

for stem in $stems; do
  SH_FILE="${JOB_DIR}/downsample_${stem}.sh"

  if [[ "$MODE" == "multi-lane" ]]; then
    R1_GLOB="${INPUT_DIR}/${stem}_L00?_R1_001.fastq.gz"
    R2_GLOB="${INPUT_DIR}/${stem}_L00?_R2_001.fastq.gz"
  else
    R1_GLOB="${INPUT_DIR}/${stem}_R1.fastq.gz"
    R2_GLOB="${INPUT_DIR}/${stem}_R2.fastq.gz"
  fi

  cat > "$SH_FILE" <<EOF
#!/bin/bash
#SBATCH -t ${SLURM_TIME_DEFAULT}
#SBATCH --mem=24G
#SBATCH -c 1
#SBATCH -J ds_${stem}
#SBATCH -o ${OUT_DIR}/${stem}_downsample.out

module load seqtk

# Concatenate lanes if present, then sample ${READS_PER_MATE} reads per mate
zcat ${R1_GLOB} | seqtk sample -s100 - ${READS_PER_MATE} | gzip > ${OUT_DIR}/${stem}_R1_downsampled.fastq.gz
zcat ${R2_GLOB} | seqtk sample -s100 - ${READS_PER_MATE} | gzip > ${OUT_DIR}/${stem}_R2_downsampled.fastq.gz
EOF
  chmod +x "$SH_FILE"
  echo "Generated: $SH_FILE"
done

echo "Scripts in: $JOB_DIR"
echo 'Submit: cd '"$JOB_DIR"' && for f in downsample_*.sh; do sbatch "$f"; done'
