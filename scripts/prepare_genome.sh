#!/usr/bin/env bash
# =============================================================================
# prepare_genome.sh — cfMeDIP
# -----------------------------------------------------------------------------
# Build the reference that nf-core/chipseq consumes for BWA alignment + MACS3,
# from the UNMASKED Ensembl GRCh38.p14 / genebuild 2026_04 genome, so the
# pipeline can be run REPEATEDLY against one fixed reference.
#
# WHAT "PREPARE_GENOME" MEANS HERE
#   nf-core/chipseq ships subworkflows/local/prepare_genome.nf, but nf-core
#   DSL2 subworkflows are NOT separately invocable. They are driven by the
#   pipeline's TOP-LEVEL parameters. So "make the reference with PREPARE_GENOME"
#   == run chipseq with the params below, which force it to build & SAVE:
#       * BWA index  (--save_reference)
#       * gene BED    (from --gtf via gffread)
#       * MACS3 gsize (--macs_gsize)
#   chipseq has no "prepare-only" mode and REQUIRES --input + --outdir, so we
#   use a minimal placeholder samplesheet and skip every analysis/QC step. The
#   reference is saved with --save_reference and reused on every later run via
#   --bwa_index (and the gene bed / gsize).
#
# UNMASKED, NOT MASKED
#   versions.yml pins the UNMASKED genome and warns: do NOT mix with nf-core's
#   masked 'GRCh38' iGenomes. We therefore pass --igenomes_ignore so the
#   bundled masked GRCh38 config cannot clash with our unmasked sequence.
#
# IDEMPOTENT
#   Re-running is safe: downloads skip if present; the index skips if a .done
#   marker exists. Point --bwa_index at the saved dir on every chipseq run.
#
# RUNS BOTH LOCALLY AND INSIDE THE DOCKERFILE IMAGE
#   PIPELINE_DIR defaults to /opt/pipelines/chipseq (where the Dockerfile clones
#   it); override for a local checkout. Requires `nextflow`, `curl`, `tar`,
#   `gzip`, `bash`.
# =============================================================================
set -euo pipefail

# ---- Config (defaults mirror container/versions.yml, FROZEN 2026-12-03) ------
# Override any of these via env vars, e.g.:  REF_DIR=/data/ref ./prepare_genome.sh
#
# Default REF_DIR lives OUTSIDE the git repo (in the sibling Proj3_cfMeDIP_data),
# because this is a PUBLIC repo and BWA index aux files (.bwt/.pac/.amb/.ann)
# would otherwise risk being pushed. Still overridable via env for the in-
# container case, e.g. REF_DIR=/data/ref/GRCh38.p14_ensembl2026_04_unmasked.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)/Proj3_cfMeDIP_data"
REF_DIR="${REF_DIR:-$DATA_ROOT/ref/GRCh38.p14_ensembl2026_04_unmasked}"
PIPELINE_DIR="${PIPELINE_DIR:-/opt/pipelines/chipseq}"   # set to a local path if not in the image
PROFILE="${PROFILE:-docker}"                               # docker | singularity | conda
MACS_GSIZE="${MACS_GSIZE:-2801262066}"                    # p14 total base count (versions.yml)
ALIGNER="bwa"

# Verified on the live Ensembl FTP on 2026-12-03 (see versions.yml reference.*):
FASTA_URL="${FASTA_URL:-https://ftp.ebi.ac.uk/pub/ensemblorganisms/GCA/000/001/405/29/ensembl/2026_04/genome/unmasked.fa.bgz}"
GTF_URL="${GTF_URL:-https://ftp.ebi.ac.uk/pub/ensemblorganisms/GCA/000/001/405/29/ensembl/2026_04/geneset/genes.gtf.gz}"
FASTA_NAME="unmasked.fa.bgz"
GTF_NAME="genes.gtf.gz"
# Per-directory md5 checksums Ensembl publishes (one per dir); used to verify.
FASTA_MD5_URL="${FASTA_URL%/*}/md5sum.txt"
GTF_MD5_URL="${GTF_URL%/*}/md5sum.txt"

log()  { printf '[prepare_genome] %s\n' "$*"; }
die()  { printf '[prepare_genome][ERROR] %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"; }

have curl; have tar; have gzip; have nextflow

mkdir -p "$REF_DIR"
cd "$REF_DIR"

# ---- 1. Download the unmasked genome + GTF (idempotent, checksum-verified) ----
fetch() {  # $1=url $2=outfile $3=md5_url $4=expected_basename
  local url="$1" out="$2" md5_url="$3" base="$4"
  if [[ -s "$out" ]]; then log "exists, skip: $out"; return; fi
  log "download $url -> $out"
  curl -fL --retry 3 --retry-delay 5 -o "$out.part" "$url"
  # Verify against Ensembl's per-directory md5sum.txt (best-effort: warn, not fail).
  if curl -fsSL --retry 2 "$md5_url" -o .md5sum.tmp 2>/dev/null; then
    local want; want=$(awk -v b="$base" '$2==b{print $1}' .md5sum.tmp || true)
    rm -f .md5sum.tmp
    if [[ -n "${want:-}" ]]; then
      local got; got=$(md5sum "$out.part" | awk '{print $1}')
      [[ "$got" == "$want" ]] || die "md5 mismatch for $out ($got != $want)"
      log "md5 ok: $out"
    else
      log "warn: $base not listed in md5sum.txt; skipping checksum for $out"
    fi
  else
    log "warn: could not fetch $md5_url; skipping checksum for $out"
  fi
  mv "$out.part" "$out"
}
fetch "$FASTA_URL" "$FASTA_NAME" "$FASTA_MD5_URL" "$FASTA_NAME"
fetch "$GTF_URL"   "$GTF_NAME"   "$GTF_MD5_URL"   "$GTF_NAME"
FA="$REF_DIR/$FASTA_NAME"
GT="$REF_DIR/$GTF_NAME"

# ---- 2. Minimal placeholder samplesheet (satisfies required --input) --------
# A reference-only build needs the schema's required `input`, but we skip all
# analysis, so a single placeholder row is enough; it is NOT sequenced data.
# NOTE: if chipseq's input schema enforces fastq *existence*, point --input at a
# real (even one-tiny-pair) samplesheet instead; the reference build itself does
# not need the reads.
SAMPLESHEET="$REF_DIR/placeholder_samples.csv"
printf 'sample,fastq_1,fastq_2,group\nplaceholder,,,\n' > "$SAMPLESHEET"

# ---- 3. Drive PREPARE_GENOME via chipseq: build + SAVE the BWA index --------
OUTDIR="$REF_DIR/run"
if [[ -e "$REF_DIR/.reference.done" ]]; then
  log "reference already built ($REF_DIR/.reference.done present); skipping"
  log "BWA index dir: $OUTDIR   gene bed + macs_gsize produced alongside"
else
  log "running nf-core/chipseq to build & save the reference (QC/analysis skipped)"
  nextflow run "$PIPELINE_DIR" \
    -profile "$PROFILE" \
    --outdir "$OUTDIR" \
    --input "$SAMPLESHEET" \
    --aligner "$ALIGNER" \
    --fasta "$FA" \
    --gtf "$GT" \
    --macs_gsize "$MACS_GSIZE" \
    --igenomes_ignore \
    --save_reference \
    --skip_fastqc --skip_trimming --skip_picard_metrics --skip_preseq \
    --skip_peak_qc --skip_peak_annotation --skip_consensus_peaks \
    --skip_plot_profile --skip_plot_fingerprint --skip_spp \
    --skip_deseq2_qc --skip_igv --skip_multiqc \
    -resume
  touch "$REF_DIR/.reference.done"
  log "reference built; saved BWA index under $OUTDIR (--save_reference)"
fi

log "done. On later chipseq runs, reuse this reference with:"
log "  --bwa_index $OUTDIR --fasta $FA --gtf $GT --macs_gsize $MACS_GSIZE --igenomes_ignore"
