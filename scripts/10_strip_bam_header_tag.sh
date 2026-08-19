#!/usr/bin/env bash
# 10_strip_bam_header_tag.sh
#
# Generate one per-sample SLURM job that streams a BAM through samtools to
# strip a given tag (default: AH, the alt-contig "alternate haplotype" tag)
# from @SQ header lines, then re-indexes it. Useful when a downstream tool
# chokes on a header field it doesn't expect.
#
# Reads a "sample -> bam path" YAML manifest (see 08_make_bwa_bam_yaml.sh)
# in the form:
#     sample_name:
#         tumour:
#             sample_name: /path/to/sample.bam
#
# Usage:
#   ./10_strip_bam_header_tag.sh [manifest.yaml] [tag_to_strip]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

YAML="${1:-${PROJECT_ROOT}/data/bwa_bams.yaml}"
TAG="${2:-AH}"
JOB_DIR="${SH_DIR}/strip_tag_jobs"
OUTDIR="${FINAL_BAM_DIR}/header_stripped"

mkdir -p "$JOB_DIR" "$OUTDIR"

# Parse YAML: lines like "    SAMPLE: /abs/path.bam" -> "SAMPLE<TAB>/abs/path.bam"
mapfile -t entries < <(grep -E '^[[:space:]]{2,}[^:#]+:[[:space:]]*/' "$YAML" \
  | sed -E 's/^[[:space:]]*([^:]+):[[:space:]]*(.*)$/\1\t\2/')

if [[ ${#entries[@]} -eq 0 ]]; then
  echo "No entries parsed from YAML: $YAML" >&2
  exit 1
fi

for line in "${entries[@]}"; do
  sample="${line%%$'\t'*}"
  in_bam="${line#*$'\t'}"

  bn="$(basename "$in_bam" .bam)"
  out_bam="${OUTDIR}/${bn}_no${TAG}.bam"

  job_sh="${JOB_DIR}/strip_${TAG}_${sample}.sh"
  job_out="${JOB_DIR}/${sample}.strip_${TAG}.out"
  job_err="${JOB_DIR}/${sample}.strip_${TAG}.err"

  # Write one sbatch script per sample (streaming, low-RAM)
  cat > "$job_sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

#SBATCH -t 04:00:00
#SBATCH --mem=16G
#SBATCH -c 2
#SBATCH -J strip_${TAG}_${sample}
#SBATCH -o ${job_out}
#SBATCH -e ${job_err}

module load samtools

IN_BAM="${in_bam}"
OUT_BAM="${out_bam}"

echo "[\$(date)] Stripping ${TAG} tag from: \$IN_BAM"
echo "[\$(date)] Writing to: \$OUT_BAM"

# STREAMING REWRITE:
# - Reads BAM with header (-h)
# - Strips only ${TAG}:... from @SQ lines
# - Rewrites BAM with new header
samtools view -h "\$IN_BAM" \
  | awk 'BEGIN{OFS="\t"} /^@SQ/ { gsub(/\t${TAG}:[^\\t\\r\\n]*/,"") } {print}' \
  | samtools view -b -o "\$OUT_BAM" -

samtools index "\$OUT_BAM"

echo "[\$(date)] Done."
EOF

  chmod +x "$job_sh"
  echo "Wrote: $job_sh"
done

echo
echo "All job scripts generated in: $JOB_DIR"
echo "Submit manually when ready, e.g.:"
echo '  for s in '"$JOB_DIR"'/strip_'"${TAG}"'_*.sh; do sbatch "$s"; done'
