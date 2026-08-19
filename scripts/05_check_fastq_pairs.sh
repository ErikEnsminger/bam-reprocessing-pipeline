#!/usr/bin/env bash
# 05_check_fastq_pairs.sh
#
# Sanity-check that R1/R2 FASTQ pairs have matching, correctly-ordered read
# names (a cheap way to catch truncated transfers or bad concatenation
# before spending compute on alignment).
#
# Usage:
#   ./05_check_fastq_pairs.sh [fastq_dir]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${SCRIPT_DIR}/../config/pipeline.env"
[[ -f "$CONFIG" ]] || CONFIG="${SCRIPT_DIR}/../config/pipeline.env.example"
source "$CONFIG"

DIR="${1:-${TRIMMED_DIR}}"
OUT_FILE="${QC_DIR}/check_fastq_pairs_results.txt"
mkdir -p "${QC_DIR}"

cd "$DIR"

echo -e "Sample_Name\tStatus\tComment" > "$OUT_FILE"

for R1 in *_R1*.fastq.gz; do
  [ -e "$R1" ] || continue
  stem="${R1%_R1*.fastq.gz}"
  R2="${R1/_R1/_R2}"

  if [[ ! -f "$R2" ]]; then
    echo -e "${stem}\tMISSING\tNo R2 found" >> "$OUT_FILE"
    continue
  fi

  mismatches=$(
    paste \
      <(zcat "$R1" | awk 'NR%4==1{gsub(/ .*/,""); sub(/\/[12]$/,""); print}') \
      <(zcat "$R2" | awk 'NR%4==1{gsub(/ .*/,""); sub(/\/[12]$/,""); print}') \
    | awk '$1!=$2{print NR":"$1":"$2; if(++c==5) exit} END{if(!c) print "OK"}'
  )

  if [[ "$mismatches" == "OK" ]]; then
    echo -e "${stem}\tOK\tPaired reads in order" >> "$OUT_FILE"
  else
    echo -e "${stem}\tMISMATCH\t${mismatches}" >> "$OUT_FILE"
  fi
done

echo "Check complete. Results written to: $OUT_FILE"
