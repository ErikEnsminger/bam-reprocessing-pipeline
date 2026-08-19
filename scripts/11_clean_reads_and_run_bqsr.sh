#!/usr/bin/env bash
# 11_clean_reads_and_run_bqsr.sh
#
# For every aligned+markdup BAM found under a directory, generate one
# per-sample SLURM job that:
#   1. Removes reads with malformed SEQ/QUAL fields (see 09_check_malformed_reads.sh
#      for a read-only version of the same check), which otherwise crash GATK
#   2. Builds a BQSR recalibration table (GATK3 BaseRecalibrator)
#   3. Applies BQSR (GATK3 PrintReads)
#
# Usage:
#   ./11_clean_reads_and_run_bqsr.sh [aligned_bam_dir]
#
# NOTE: this consolidates what used to be three near-duplicate scripts (two
# one-off single-sample test versions plus this general/looped version) into
# a single source of truth.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

BWA_DIR="${1:-${ALIGNED_DIR}/BWA}"
JOB_DIR="${SH_DIR}/bqsr_jobs"
FINAL_BASE="${FINAL_BAM_DIR}"

mkdir -p "$JOB_DIR" "$FINAL_BASE"

# find every expected BWA-markdup BAM
find "$BWA_DIR" -mindepth 2 -maxdepth 2 -type f -name "*_bwamem_aligned_sorted_merged_markdup.bam" | while read -r BAM_IN; do
  sample="$(basename "$(dirname "$BAM_IN")")"
  outdir="${FINAL_BASE}/${sample}"
  mkdir -p "$outdir"

  shfile="${JOB_DIR}/${sample}_clean_bqsr.sh"
  cat > "$shfile" <<EOF
#!/bin/bash
#SBATCH -J ${sample}_clean_bqsr
#SBATCH -t 48:00:00
#SBATCH --mem=16G
#SBATCH -c 8
#SBATCH -o ${outdir}/${sample}_clean_bqsr.out
#SBATCH -e ${outdir}/${sample}_clean_bqsr.err
#SBATCH -D ${outdir}

set -euo pipefail; export LC_ALL=C LANG=C
module load samtools/1.20 gatk/3.8

OUTDIR="${outdir}"
TMP="\${OUTDIR}/tmp"; mkdir -p "\$TMP"

BAM_IN="${BAM_IN}"
DET="\${OUTDIR}/${sample}.gatk_malformed.tsv"
CLEAN="\${OUTDIR}/${sample}.clean.sorted.bam"

REF="${REF_GENOME}"
DBSNP="${DBSNP_VCF}"
K1K="${KNOWN_1000G_VCF}"

echo -e "QNAME\\tFLAG\\tRNAME\\tPOS\\tMAPQ\\tCIGAR\\tRNEXT\\tPNEXT\\tTLEN\\tSEQ_LEN\\tQUAL_LEN\\tSEQ\\tQUAL" > "\$DET"

# 0) Clean BAM & log removed reads
samtools view -h "\$BAM_IN" \
| awk -v OFS="\\t" -v DET="\$DET" '
  /^@/{print; next}
  {
    seqlen=length(\$10); quallen=length(\$11);
    bad = (\$11=="*" && \$10!="*") || (seqlen!=quallen);
    if (bad) print \$1,\$2,\$3,\$4,\$5,\$6,\$7,\$8,\$9,seqlen,quallen,\$10,\$11 >> DET;
    else print;
  }' \
| samtools view -bo "\${OUTDIR}/${sample}.clean.bam" -
samtools sort -@8 -o "\$CLEAN" "\${OUTDIR}/${sample}.clean.bam"
samtools index -@8 "\$CLEAN"
rm -f "\${OUTDIR}/${sample}.clean.bam"

# Optional summary
REMOVED=\$(( \$(wc -l < "\$DET")-1 )); TOTAL=\$(samtools view -c "\$BAM_IN"); echo "Removed=\$REMOVED of \$TOTAL" >&2

# 1) Build recal table
java -Xmx11g -Djava.io.tmpdir="\$TMP" -jar \$gatk_dir/GenomeAnalysisTK.jar -T BaseRecalibrator \
  -I "\$CLEAN" -R "\$REF" \
  -knownSites "\$DBSNP" -knownSites "\$K1K" \
  -o "\${OUTDIR}/${sample}.recal_data.grp" \
  --disable_auto_index_creation_and_locking_when_reading_rods -nct 8 -rf BadCigar \
  --covariate ReadGroupCovariate --covariate QualityScoreCovariate --covariate CycleCovariate --covariate ContextCovariate -dt None

# 2) Apply BQSR
java -Xmx11g -Djava.io.tmpdir="\$TMP" -jar \$gatk_dir/GenomeAnalysisTK.jar -T PrintReads \
  -I "\$CLEAN" -R "\$REF" -BQSR "\${OUTDIR}/${sample}.recal_data.grp" \
  -o "\${OUTDIR}/${sample}_markdup_bqsr.bam" \
  --generate_md5 --disable_auto_index_creation_and_locking_when_reading_rods -nct 8 -rf BadCigar -dt None
samtools index -@8 "\${OUTDIR}/${sample}_markdup_bqsr.bam"

# 3) Remove intermediate cleaned BAM if final exists
if [ -s "\${OUTDIR}/${sample}_markdup_bqsr.bam" ]; then
  rm -f "\$CLEAN" "\$CLEAN.bai"
fi

echo "Done. Final: \${OUTDIR}/${sample}_markdup_bqsr.bam  | Removed reads: \$DET"
EOF

  chmod +x "$shfile"
  echo "Wrote $shfile"
done

echo "All per-sample job scripts are in: $JOB_DIR"
echo "Outputs will go to: $FINAL_BASE/<sample>/"
