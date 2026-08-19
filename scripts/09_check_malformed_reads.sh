#!/usr/bin/env bash
#SBATCH -J check_malformed_reads
#SBATCH -t 12:00:00
#SBATCH --mem=8G -c 2
#SBATCH -o check_malformed_reads.out -e check_malformed_reads.err
#
# 09_check_malformed_reads.sh
#
# Scan a directory of BAMs for records where the SEQ/QUAL fields are
# malformed (mismatched lengths, or a "*" QUAL alongside a real SEQ) --
# both of which make downstream tools like GATK's BaseRecalibrator error
# out. Writes a per-BAM summary CSV plus a details TSV for each BAM.
#
# This script does the scan itself (not a per-sample job generator like the
# others) -- submit it directly, e.g.: sbatch 09_check_malformed_reads.sh
#
# Usage:
#   ./09_check_malformed_reads.sh [bam_dir]

set -euo pipefail
export LC_ALL=C LANG=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

# HPC environment-modules only; no-op if samtools is already on PATH
if command -v module >/dev/null 2>&1; then module load samtools; fi

BASE="${1:-${ALIGNED_DIR}}"
OUT="${QC_DIR}/malformed_read_summary.csv"
mkdir -p "${QC_DIR}"
echo "bam,malformed_count,total_records,details_file" > "$OUT"

find "$BASE" -type f -name "*.bam" | sort | while read -r bam; do
  det="${bam%.bam}.gatk_malformed.tsv"
  echo -e "QNAME\tFLAG\tRNAME\tPOS\tMAPQ\tCIGAR\tRNEXT\tPNEXT\tTLEN\tSEQ_LEN\tQUAL_LEN\tSEQ\tQUAL" > "$det"
  samtools view -h "$bam" | awk -v OFS="\t" -v DET="$det" -v B="$bam" '
    BEGIN{bad=0; tot=0}
    /^@/{next}
    { tot++; seqlen=length($10); quallen=length($11); badqual=($11=="*" && $10!="*"); badlen=(seqlen!=quallen);
      if(badqual||badlen){bad++; print $1,$2,$3,$4,$5,$6,$7,$8,$9,seqlen,quallen,$10,$11 >> DET} }
    END{ printf("%s,%d,%d,%s\n", B, bad, tot, DET) }' >> "$OUT"
done
echo "Done: $OUT"
