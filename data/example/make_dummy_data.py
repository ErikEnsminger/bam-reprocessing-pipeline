#!/usr/bin/env python3
"""
make_dummy_data.py — one-off generator for the tiny synthetic FASTQ/BAM
fixtures under data/example/. Not part of the pipeline itself; re-run this
if you want to regenerate the fixtures (e.g. with more reads or samples).

Produces, for each dummy sample:
  data/example/fastq/<sample>_R1.fastq.gz
  data/example/fastq/<sample>_R2.fastq.gz
  data/example/bams/<sample>.bam (+ .bai)
and:
  data/example/bam_manifest.tsv  (input for scripts/01_bam_to_fastq.sh)

Requires `samtools` on PATH.
"""
import gzip
import random
import subprocess
import sys
from pathlib import Path

random.seed(42)

HERE = Path(__file__).resolve().parent
FASTQ_DIR = HERE / "fastq"
BAM_DIR = HERE / "bams"
FASTQ_DIR.mkdir(parents=True, exist_ok=True)
BAM_DIR.mkdir(parents=True, exist_ok=True)

SAMPLES = ["SAMPLE_001", "SAMPLE_002", "CONTROL_001"]
N_READS = 200
READ_LEN = 100
BASES = "ACGT"


def random_seq(n):
    return "".join(random.choice(BASES) for _ in range(n))


def random_qual(n):
    # Phred+33, mostly high quality
    return "".join(chr(33 + random.randint(30, 40)) for _ in range(n))


def write_fastq_pair(sample):
    r1_path = FASTQ_DIR / f"{sample}_R1.fastq.gz"
    r2_path = FASTQ_DIR / f"{sample}_R2.fastq.gz"
    # Write via GzipFile directly (filename="", mtime=0) so the gzip header
    # doesn't embed this machine's original filename/timestamp as metadata.
    for path, mate in ((r1_path, 1), (r2_path, 2)):
        with open(path, "wb") as raw, gzip.GzipFile(filename="", mtime=0, fileobj=raw, mode="wb") as gz:
            for i in range(N_READS):
                name = f"@READ_{sample}_{i:04d}"
                line = f"{name}/{mate}\n{random_seq(READ_LEN)}\n+\n{random_qual(READ_LEN)}\n"
                gz.write(line.encode("ascii"))
    return r1_path, r2_path


def write_bam(sample):
    """Build a tiny unaligned BAM (unmapped paired reads) via samtools, then
    strip the @PG header line samtools adds (it records the local build
    command/paths, which we don't want baked into a committed fixture)."""
    sam_path = BAM_DIR / f"{sample}.sam"
    bam_path = BAM_DIR / f"{sample}.bam"
    header_path = BAM_DIR / f"{sample}.header.sam"
    with open(sam_path, "w") as f:
        f.write("@HD\tVN:1.6\tSO:unsorted\n")
        f.write("@SQ\tSN:chr_dummy\tLN:1000000\n")
        for i in range(N_READS):
            qname = f"READ_{sample}_{i:04d}"
            seq1, seq2 = random_seq(READ_LEN), random_seq(READ_LEN)
            qual1, qual2 = random_qual(READ_LEN), random_qual(READ_LEN)
            # flags: paired + mate unmapped + unmapped (77 / 141) - simplest valid unmapped pair
            f.write(f"{qname}\t77\t*\t0\t0\t*\t*\t0\t0\t{seq1}\t{qual1}\n")
            f.write(f"{qname}\t141\t*\t0\t0\t*\t*\t0\t0\t{seq2}\t{qual2}\n")
    subprocess.run(["samtools", "view", "-b", "-o", str(bam_path), str(sam_path)], check=True)

    # Re-header with just @HD/@SQ, and -P/--no-PG so reheader itself doesn't
    # add a new @PG line (which would otherwise record this machine's local
    # build command/paths in the committed fixture).
    header_path.write_text("@HD\tVN:1.6\tSO:unsorted\n@SQ\tSN:chr_dummy\tLN:1000000\n")
    reheadered = BAM_DIR / f"{sample}.reheader.bam"
    with open(reheadered, "wb") as out:
        subprocess.run(
            ["samtools", "reheader", "-P", str(header_path), str(bam_path)],
            check=True, stdout=out,
        )
    reheadered.replace(bam_path)

    sam_path.unlink()
    header_path.unlink()
    return bam_path


def main():
    manifest_lines = []
    for sample in SAMPLES:
        write_fastq_pair(sample)
        bam_path = write_bam(sample)
        group = "example_group"
        # Path relative to repo root, matching how scripts/01_bam_to_fastq.sh's
        # manifest is normally written (absolute paths in a real run).
        rel_path = bam_path.relative_to(HERE.parent.parent)
        manifest_lines.append(f"./{rel_path}\t{group}")
        print(f"Generated: {bam_path}")

    manifest_path = HERE / "bam_manifest.tsv"
    manifest_path.write_text(
        "# <bam_path>\\t<group_outdir>\n" + "\n".join(manifest_lines) + "\n"
    )
    print(f"Generated: {manifest_path}")


if __name__ == "__main__":
    main()
