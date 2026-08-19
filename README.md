# BAM Reprocessing Pipeline

A set of SLURM-oriented bash scripts for reprocessing whole-genome sequencing
BAMs from scratch: BAM -> FASTQ -> downsample -> trim -> QC -> realign ->
clean/recalibrate. Most scripts follow the same pattern: given a directory
or manifest of inputs, generate one small per-sample SLURM job script (so
jobs can be reviewed before submitting, and reruns only touch the samples
that need it), rather than submitting one big multi-sample job.

This is a portfolio/demo version of a real reprocessing pipeline: real
sample identifiers and institution-specific cluster paths have been removed,
every script now reads its paths from a config file instead of having them
hardcoded, and a handful of duplicate/one-off scripts (leftover ad-hoc test
versions of a couple of steps) have been consolidated down to one canonical
script per pipeline stage. **No real sequencing data is included, and no
data is committed to this repo at all** — `data/example/make_dummy_data.py`
deterministically generates a tiny synthetic FASTQ/BAM fixture set on demand
(fixed random seed, pure Python + `samtools`, no real reads or identifiers
anywhere) so the scripts can be run and inspected end-to-end.

## Pipeline stages

| # | Script | What it does |
|---|---|---|
| 1 | `01_bam_to_fastq.sh` | BAM -> paired FASTQ (name-sort + Picard `SamToFastq`) |
| 2 | `02_downsample_fastq.sh` | Downsample paired FASTQs with `seqtk` to a fixed read depth |
| 3 | `03_trim_fastq.sh` | Adapter/quality trim paired FASTQs with `cutadapt` |
| 4 | `04_run_fastqc.sh` | Run FastQC on trimmed FASTQs |
| 5 | `05_check_fastq_pairs.sh` | Sanity-check R1/R2 read-name pairing |
| 6 | `06_make_trimmed_fastq_yaml.sh` | Build a sample-manifest YAML from trimmed FASTQs |
| 7 | `07_run_alignment_pipeline.sh` | Hand off to an external alignment pipeline tool (BWA-MEM + markdup) |
| 8 | `08_make_bwa_bam_yaml.sh` | Build a sample -> final-BAM-path YAML from the aligner's output |
| 9 | `09_check_malformed_reads.sh` | Scan BAMs for malformed SEQ/QUAL records that would break GATK |
| 10 | `10_strip_bam_header_tag.sh` | Strip a header tag (e.g. `AH`) from `@SQ` lines, streaming |
| 11 | `11_clean_reads_and_run_bqsr.sh` | Remove malformed reads, then run GATK3 BaseRecalibrator + PrintReads |

Steps 1-6 operate on FASTQs, step 7 hands off to whatever alignment pipeline
your institution uses (see that script's header), and steps 8-11 operate on
the resulting BAMs.

## What was cleaned up from the original scripts

- **Paths**: every hardcoded absolute cluster path (`/cluster/projects/...`)
  now comes from `config/pipeline.env` (a git-ignored file you create from
  `config/pipeline.env.example`), with relative fallbacks under `data/` so
  the pipeline runs against the bundled example data with zero setup.
- **De-identified**: real patient/sample identifiers and the originating
  institution's project and cluster naming have been replaced with generic
  placeholders (`SAMPLE_001`, `/path/to/reference/...`, etc.) throughout the
  scripts, configs, and manifests.
- **De-duplicated**: the original set of scripts had grown a few redundant
  variants over time (two BAM-to-FASTQ converters, two FASTQ trimmers, and
  three overlapping BQSR scripts — two of which were one-off single-sample
  test versions). Each group has been consolidated into one general,
  parameterized script.
- **Dummy data, generated not committed**: `data/example/make_dummy_data.py`
  builds a tiny synthetic FASTQ/BAM fixture set (3 samples, 200 read pairs
  each, random sequence/quality data with a fixed seed) so every script can
  actually be run and its output inspected — without any real sequencing
  data, and without checking any binary files into the repo itself.

## Setup

Requires `samtools`, `picard`, `cutadapt`, `seqtk`, `fastqc`, and `gatk`
(v3.8, for the legacy `BaseRecalibrator`/`PrintReads` walkers) on your PATH
or available via `module load` on an HPC cluster with environment-modules.
None of these are required just to look at or generate the per-sample job
scripts — they're only needed when you actually submit/run a generated job.

```bash
cp config/pipeline.env.example config/pipeline.env
# edit config/pipeline.env: point REF_GENOME / DBSNP_VCF / KNOWN_1000G_VCF
# at your own reference bundle, and set SLURM_ACCOUNT if your cluster
# requires a billing account
```

## Running against the example data

Generate the synthetic fixtures first (requires `samtools` on PATH; this is
the only script here that isn't a pipeline stage itself):

```bash
python3 data/example/make_dummy_data.py
# -> data/example/fastq/*.fastq.gz, data/example/bams/*.bam, data/example/bam_manifest.tsv
```

Every script then defaults to those fixtures when run with no arguments, so
you can walk the whole pipeline shape without any further setup:

```bash
./scripts/01_bam_to_fastq.sh                       # data/example/bam_manifest.tsv -> data/generated_jobs/
./scripts/02_downsample_fastq.sh --input-dir data/example/fastq
./scripts/03_trim_fastq.sh data/example/fastq
./scripts/04_run_fastqc.sh data/example/fastq       # (rename files to *_trim_R[12].fastq.gz first, or point at real trimmed output)
./scripts/05_check_fastq_pairs.sh data/example/fastq
./scripts/06_make_trimmed_fastq_yaml.sh
./scripts/09_check_malformed_reads.sh data/example/bams
```

Each script writes small per-sample SLURM job scripts (or, for steps 5/9
which just scan and report, a results file) — inspect them under
`data/generated_jobs/` before submitting anything with `sbatch`.

Steps 7, 8, 10, and 11 expect BWA-aligned, markdup'd BAMs as input (i.e. the
output of step 7), which the bundled fixtures don't include since alignment
itself depends on an external tool — see each script's header for the
expected input layout.

## Project structure

```
.
├── config/
│   ├── pipeline.env.example          # copy to pipeline.env and fill in your paths
│   └── pipeline_config.example.yaml  # example config for the external alignment pipeline
├── data/
│   └── example/
│       └── make_dummy_data.py        # generates dummy FASTQ/BAM fixtures on demand (git-ignored output)
├── scripts/                          # the 11 pipeline stages, numbered in order
├── .gitignore
└── README.md
```
