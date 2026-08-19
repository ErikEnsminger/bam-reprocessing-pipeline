#!/usr/bin/env bash
# 06_make_trimmed_fastq_yaml.sh
#
# Build a sample-manifest YAML (the format expected by an internal DNA-seq
# alignment pipeline -- see 07_run_alignment_pipeline.sh) from a directory
# of trimmed *_trim_{R1,R2}.fastq.gz files.
#
# Sample IDs with a "PREFIX-NNN-..." naming scheme are collapsed to just
# "PREFIX-NNN" (e.g. "SAMPLE-001-Control-1-cfDNA_S7" -> "SAMPLE-001");
# everything else is used as-is.
#
# Usage:
#   ./06_make_trimmed_fastq_yaml.sh [trimmed_fastq_dir] [output.yaml]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

OUTDIR="${1:-${TRIMMED_DIR}}"
OUTYAML="${2:-${PROJECT_ROOT}/data/generated_manifest.yaml}"

mapfile -t SAMPLES < <(find "$OUTDIR" -type f -name "*_trim_R1.fastq.gz" -printf "%f\n" \
  | sed 's/_trim_R1\.fastq\.gz$//' | sort -u)

: > "$OUTYAML"

for sample in "${SAMPLES[@]}"; do
  R1="${OUTDIR}/${sample}_trim_R1.fastq.gz"
  R2="${OUTDIR}/${sample}_trim_R2.fastq.gz"
  [[ -f "$R1" && -f "$R2" ]] || { echo "WARN: missing pair for $sample" >&2; continue; }

  # Collapse "PREFIX-NNN-..." names to "PREFIX-NNN"
  if [[ "$sample" =~ ^[A-Za-z]+-[0-9]+- ]]; then
    base="$(echo "$sample" | awk -F'-' '{print $1"-"$2}')"
  else
    base="$sample"
  fi

  cat >> "$OUTYAML" <<EOF
${base}:
    ${base}:
        type: tumour
        libraries:
            ${base}:
                runlanes:
                    L001:
                        fastq:
                            R1: ${R1}
                            R2: ${R2}
EOF
done

echo "YAML written to: $OUTYAML"
