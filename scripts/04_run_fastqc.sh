#!/usr/bin/env bash
# 04_run_fastqc.sh
#
# Generate one per-sample SLURM FastQC job for every trimmed R1/R2 pair.
#
# Usage:
#   ./04_run_fastqc.sh [trimmed_fastq_dir]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

BASE="${1:-${TRIMMED_DIR}}"
OUT="${QC_DIR}/fastqc"
JOB_DIR="${SH_DIR}/fastqc_jobs"
mkdir -p "$OUT" "$JOB_DIR"

find "$BASE" -type f -name "*_trim_R1.fastq.gz" | while read -r R1; do
    R2="${R1/_trim_R1.fastq.gz/_trim_R2.fastq.gz}"
    sample=$(basename "$R1" _trim_R1.fastq.gz)
    script="${JOB_DIR}/fastqc_${sample}.sh"

    cat > "$script" <<EOF
#!/bin/bash
#SBATCH -t 04:00:00
#SBATCH --mem=4G
#SBATCH -c 2
#SBATCH -J fq_${sample}
#SBATCH -o ${sample}.fastqc.out
#SBATCH -e ${sample}.fastqc.err

module load fastqc
set -euo pipefail

fastqc -t 2 -o "$OUT" "$R1" "$R2"
EOF

    chmod +x "$script"
    echo "Generated: $script"
done
