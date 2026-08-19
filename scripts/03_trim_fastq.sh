#!/usr/bin/env bash
# 03_trim_fastq.sh
#
# Generate one per-sample SLURM cutadapt job for each R1/R2 pair found under
# one or more input directories. Skips files that look already-trimmed.
#
# Usage:
#   ./03_trim_fastq.sh DIR [DIR2 ...]
#
# Defaults to data/example/fastq/ if no directories are given.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

INPUT_ROOTS=("$@")
if [[ ${#INPUT_ROOTS[@]} -eq 0 ]]; then
  INPUT_ROOTS=("${PROJECT_ROOT}/data/example/fastq")
fi

OUTDIR="${TRIMMED_DIR}"
JOB_DIR="${SH_DIR}/trim_jobs"
mkdir -p "${OUTDIR}" "${JOB_DIR}"

MINLEN=1
TRIM5_R1=5
TRIM5_R2=5

for ROOT in "${INPUT_ROOTS[@]}"; do
  while IFS= read -r -d '' R1; do
    # Skip already-trimmed FASTQs
    if [[ "$R1" == *"_trim_"* ]]; then
      echo "Skipping already trimmed file: $R1"
      continue
    fi

    dir="$(dirname "$R1")"
    fname="$(basename "$R1")"
    R2="${dir}/${fname/_R1/_R2}"
    if [[ ! -f "$R2" ]]; then
      echo "WARN: Missing R2 for $R1" >&2
      continue
    fi

    sample_base="${fname%%_R1*}"

    OUT_R1="${OUTDIR}/${sample_base}_trim_R1.fastq.gz"
    OUT_R2="${OUTDIR}/${sample_base}_trim_R2.fastq.gz"
    LOG="${OUTDIR}/${sample_base}_cutadapt.log"

    SCRIPT="${JOB_DIR}/trim_${sample_base}.sh"
    cat > "$SCRIPT" <<EOF
#!/bin/bash
#SBATCH -t ${SLURM_TIME_DEFAULT}
#SBATCH --mem=${SLURM_MEM_DEFAULT}
#SBATCH -c ${SLURM_CPUS_DEFAULT}
#SBATCH -J trim_${sample_base}
#SBATCH -o ${sample_base}.cutadapt.out
#SBATCH -e ${sample_base}.cutadapt.err

module load cutadapt
set -euo pipefail

cutadapt \\
  -j ${SLURM_CPUS_DEFAULT} \\
  -m ${MINLEN} \\
  -a "${ADAPTER_R1}" -A "${ADAPTER_R2}" \\
  -u ${TRIM5_R1} -U ${TRIM5_R2} \\
  -o "${OUT_R1}" -p "${OUT_R2}" \\
  "${R1}" "${R2}" > "${LOG}" 2>&1
EOF

    chmod +x "$SCRIPT"
    echo "Generated: $SCRIPT"
  done < <(find "$ROOT" -type f -name "*_R1*.fastq.gz" ! -name "*_trim_*" -print0)
done

echo "All trim scripts are in: ${JOB_DIR}"
echo "Trimmed outputs will be saved in: ${OUTDIR}"
echo "Submit with: cd ${JOB_DIR} && for f in trim_*.sh; do sbatch \"\$f\"; done"
