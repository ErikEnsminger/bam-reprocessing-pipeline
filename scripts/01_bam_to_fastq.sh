#!/usr/bin/env bash
# 01_bam_to_fastq.sh
#
# Generate one per-sample SLURM job script that converts a BAM back to
# paired FASTQ (name-sort + Picard SamToFastq). Reads a 2-column TSV
# manifest (no header): <bam_path><TAB><group_subdir>
#
# Usage:
#   ./01_bam_to_fastq.sh [manifest.tsv]
#
# Defaults to data/example/bam_manifest.tsv if no manifest is given, so this
# runs against the bundled dummy data out of the box.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

INPUT_TSV="${1:-${PROJECT_ROOT}/data/example/bam_manifest.tsv}"

mkdir -p "$SH_DIR"

# Normalize CRLF in-place (safe if already LF)
sed -i 's/\r$//' "${INPUT_TSV}"

# Track duplicates by sample basename
declare -A SAMPLE_TO_BAM

while IFS=$'\t' read -r BAM_FILE GROUP_DIR || [[ -n "${BAM_FILE:-}" ]]; do
  # Skip blanks/comments
  [[ -z "${BAM_FILE// }" ]] && continue
  [[ "${BAM_FILE}" =~ ^# ]] && continue

  # Trim whitespace
  BAM_FILE="${BAM_FILE#"${BAM_FILE%%[![:space:]]*}"}"
  BAM_FILE="${BAM_FILE%"${BAM_FILE##*[![:space:]]}"}"
  GROUP_DIR="${GROUP_DIR:-}"
  GROUP_DIR="${GROUP_DIR#"${GROUP_DIR%%[![:space:]]*}"}"
  GROUP_DIR="${GROUP_DIR%"${GROUP_DIR##*[![:space:]]}"}"

  if [[ -z "${GROUP_DIR}" ]]; then
    echo "WARN: Missing group_outdir for: ${BAM_FILE}" >&2
    continue
  fi
  # NOTE: in a real run you'd also `[[ -f "${BAM_FILE}" ]]` here before
  # proceeding; skipped in this demo since the example manifest points at
  # placeholder paths that don't exist.

  SAMPLE_NAME="$(basename "${BAM_FILE}" .bam)"
  SAMPLE_DIR="${FASTQ_DIR}/${GROUP_DIR}/${SAMPLE_NAME}"
  mkdir -p "${SAMPLE_DIR}/tmp"

  # Detect duplicate sample basenames pointing to different BAMs
  if [[ -n "${SAMPLE_TO_BAM[${SAMPLE_NAME}]:-}" && "${SAMPLE_TO_BAM[${SAMPLE_NAME}]}" != "${BAM_FILE}" ]]; then
    # Postfix a short hash to avoid overwrite
    HASH="$(printf "%s" "${BAM_FILE}" | md5sum | cut -c1-8)"
    SCRIPT_PATH="${SH_DIR}/convert_${SAMPLE_NAME}_${HASH}.sh"
    echo "WARN: duplicate sample basename '${SAMPLE_NAME}'. Writing ${SCRIPT_PATH} (hash=${HASH})." >&2
  else
    SCRIPT_PATH="${SH_DIR}/convert_${SAMPLE_NAME}.sh"
    SAMPLE_TO_BAM["${SAMPLE_NAME}"]="${BAM_FILE}"
  fi

  cat > "${SCRIPT_PATH}" <<EOF
#!/bin/bash
#SBATCH -t ${SLURM_TIME_DEFAULT}
#SBATCH --mem=${SLURM_MEM_DEFAULT}
#SBATCH -c ${SLURM_CPUS_DEFAULT}
#SBATCH -J fq_${SAMPLE_NAME}
#SBATCH -o ${SAMPLE_NAME}.out
#SBATCH -e ${SAMPLE_NAME}.err

module load picard
module load samtools

set -euo pipefail

BAM_IN="${BAM_FILE}"
SAMPLE_DIR="${SAMPLE_DIR}"
SAMPLE_NAME="${SAMPLE_NAME}"

# 1) Name-sort for paired FASTQ export
samtools sort -n -@ ${SLURM_CPUS_DEFAULT} -o "\${SAMPLE_DIR}/\${SAMPLE_NAME}.sorted.bam" "\${BAM_IN}"

# 2) Convert to FASTQ
java -Xmx3g -jar \$picard_dir/picard.jar SamToFastq \\
  I="\${SAMPLE_DIR}/\${SAMPLE_NAME}.sorted.bam" \\
  F="\${SAMPLE_DIR}/\${SAMPLE_NAME}_R1.fastq.gz" \\
  F2="\${SAMPLE_DIR}/\${SAMPLE_NAME}_R2.fastq.gz" \\
  FU="\${SAMPLE_DIR}/\${SAMPLE_NAME}_unpaired.fastq.gz" \\
  INCLUDE_NON_PF_READS=true \\
  INCLUDE_NON_PRIMARY_ALIGNMENTS=false \\
  VALIDATION_STRINGENCY=SILENT \\
  TMP_DIR="\${SAMPLE_DIR}/tmp"

# Optional cleanup to save space:
# rm -f "\${SAMPLE_DIR}/\${SAMPLE_NAME}.sorted.bam"
EOF

  chmod +x "${SCRIPT_PATH}"
  echo "Generated: ${SCRIPT_PATH}"
done < "${INPUT_TSV}"

echo "Done. Scripts are in: ${SH_DIR}"
echo "Submit later, e.g.: sbatch ${SH_DIR}/convert_<sample>.sh"
