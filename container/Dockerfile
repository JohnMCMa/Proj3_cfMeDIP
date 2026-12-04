# =============================================================================
# Dockerfile — cfMeDIP Nextflow RUNTIME image
# -----------------------------------------------------------------------------
# Purpose: a small, deterministic image that can run nf-core/fetchngs and
# nf-core/chipseq REPEATEDLY. It bakes:
#   * the OS base            (ubuntu 22.04, pinned by CONTENT-ADDRESSED digest)
#   * the JDK + Nextflow     (each pinned by SHA-256, per versions.yml priority #2)
#   * the two pipeline repos  (cloned at their pinned versions so the module
#                              graph / module git_shas are locked & offline-ready)
#
# Per-process tool containers (bwa, macs3, samtools, picard, subread, ...) are
# NOT installed here. They are content-addressed via wave_freeze.yml and are
# PULLED by Nextflow at run time with `-profile docker` (versions.yml priority #1).
#
# Build (all ARGs default to the frozen values in versions.yml, FROZEN 2026-12-03):
#   docker build -f container/Dockerfile \
#     --build-arg FASTA_URL="<unmasked genome url>" \
#     --build-arg GTF_URL ="<geneset gtf url>" \
#     -t proj3_cfdip:1.0.0 .
#
# Reusable / repeatable run (one image, many runs) — mount your DATA dir at the
# same path each time; outputs land there, the image stays pristine:
#   docker run --rm -v /data/proj3:/data proj3_cfdip:1.0.0 \
#     /opt/pipelines/chipseq -profile docker \
#     --input /data/samples.csv --ref /data/ref --out /data/run_chipseq
# =============================================================================

# ---- Base OS, pinned by content-addressed digest (reproducible, tag-immune) --
ARG BASE_IMAGE=docker.io/library/ubuntu:22.04@sha256:b000e69a50ff940390233025e7a337fb8469b509e2334fa4d018ac30f3e18cdb
FROM ${BASE_IMAGE}

# ---- Runtime version pins (defaults mirror versions.yml; override at build) ---
ARG JDK_VERSION="21.0.13.1+2"
ARG JDK_TARBALL="OpenJDK21U-jdk_x64_linux_hotspot_21.0.13.1_2.tar.gz"
ARG JDK_TARBALL_SHA256="bb8a93f9ae6e7a693b2b721e85dbeff26ae1a77447985a8d7afcdd9c7cf6222e"
ARG JDK_URL="https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jdk_x64_linux_hotspot_21.0.13.1_2.tar.gz"

ARG NF_VERSION="26.10.7"
ARG NF_TARBALL_SHA256="f2fadde7c443d5e45d6a8433bc39d9e8d2e7861e67ba5c4badd1c17001292af3"
ARG NF_URL="https://github.com/nextflow-io/nextflow/releases/download/v26.10.7/nextflow"

# Pipeline versions (cloned so the nf-core module graph is locked & offline-ready)
ARG FETCHNGS_VERSION="1.13.0"
ARG CHIPSEQ_VERSION="2.1.0"

# Reference (unmasked) — defaults are the VERIFIED 2026_04 Ensembl URLs.
# These are exposed as ENV so prepare_genome / fetchngs can read them; the
# UNMASKED genome must be used consistently (see versions.yml note).
ARG FASTA_URL="https://ftp.ebi.ac.uk/pub/ensemblorganisms/GCA/000/001/405/29/ensembl/2026_04/genome/unmasked.fa.bgz"
ARG GTF_URL="https://ftp.ebi.ac.uk/pub/ensemblorganisms/GCA/000/001/405/29/ensembl/2026_04/geneset/genes.gtf.gz"
ARG ASSEMBLY="GRCh38.p14"
ARG GENEBUILD="2026_04"

# ---- System deps: minimal, explicitly version-pinned ----------------------
# Pinned to the versions published in the jammy-updates pool (verified against
# packages.ubuntu.com, FROZEN 2026-12-03):
#   git=1:2.34.1-1ubuntu1.18  curl=7.81.0-1ubuntu1.30
#   coreutils=8.32-4.1ubuntu1.4  gawk=1:5.1.0-1ubuntu0.2
#   ca-certificates=20260816ubuntu0.22.04.2
# CAVEAT: an exact version must exist in the FROZEN base-image snapshot
# (ubuntu:22.04@sha256:b000e69a...). If that digest predates a pin, apt-get will
# fail with "no installation candidate" — re-freeze the base digest or relax the
# pin to a lower-bound (e.g. "git (>= 1:2.34.1)"). Overridable per build.
# ca-certificates/curl -> downloads; git -> clone pipelines; coreutils -> sha256sum
ARG PKG_CA_CERT="ca-certificates=20260816ubuntu0.22.04.2"
ARG PKG_CURL="curl=7.81.0-1ubuntu1.30"
ARG PKG_GIT="git=1:2.34.1-1ubuntu1.18"
ARG PKG_COREUTILS="coreutils=8.32-4.1ubuntu1.4"
ARG PKG_GAWK="gawk=1:5.1.0-1ubuntu0.2"
RUN apt-get update && apt-get install -y --no-install-recommends \
        "${PKG_CA_CERT}" \
        "${PKG_CURL}" \
        "${PKG_GIT}" \
        "${PKG_COREUTILS}" \
        "${PKG_GAWK}" \
    && rm -rf /var/lib/apt/lists/*

# ---- JDK (Temurin), pinned by SHA-256 --------------------------------------
# Download -> verify checksum -> install -> set JAVA_HOME. Fails the build if the
# downloaded bytes do not match versions.yml, so the runtime cannot drift.
ARG JDK_VERSION JDK_TARBALL JDK_TARBALL_SHA256 JDK_URL
RUN set -eux; \
    curl -fsSL -o /tmp/${JDK_TARBALL} "${JDK_URL}"; \
    echo "${JDK_TARBALL_SHA256}  /tmp/${JDK_TARBALL}" | sha256sum -c -; \
    mkdir -p /usr/lib/jvm; \
    tar --strip-components=1 -xzf /tmp/${JDK_TARBALL} -C /usr/lib/jvm/temurin-21; \
    rm -f /tmp/${JDK_TARBALL}; \
    /usr/lib/jvm/temurin-21/bin/java -version
ENV JAVA_HOME=/usr/lib/jvm/temurin-21

# ---- Nextflow, pinned by SHA-256 -------------------------------------------
ARG NF_VERSION NF_TARBALL_SHA256 NF_URL
RUN set -eux; \
    curl -fsSL -o /usr/local/bin/nextflow "${NF_URL}"; \
    echo "${NF_TARBALL_SHA256}  /usr/local/bin/nextflow" | sha256sum -c -; \
    chmod +x /usr/local/bin/nextflow; \
    nextflow -version
ENV NEXTPFLOAW_HOME=/usr/local/nextflow

# ---- Pipelines: clone at pinned versions (module graph locked) -------------
# Each nf-core pipeline's modules.json carries the module git_shas from
# versions.yml, so cloning the repo pins the whole module graph. Per-process
# containers are still pulled by Nextflow via `-profile docker` at run time.
ARG FETCHNGS_VERSION CHIPSEQ_VERSION
RUN set -eux; \
    git clone --depth 1 --branch "${FETCHNGS_VERSION}" \
        https://github.com/nf-core/fetchngs /opt/pipelines/fetchngs; \
    git clone --depth 1 --branch "${CHIPSEQ_VERSION}" \
        https://github.com/nf-core/chipseq /opt/pipelines/chipseq; \
    ls -l /opt/pipelines

# ---- Expose the verified reference + unmasked policy as ENV ----------------
# NOTE: ENV does not chain across build layers, so the combined PATH is set
# here in one statement (base PATH + JDK bin). Nextflow lives in /usr/local/bin
# (already on the base PATH), so no extra entry is needed for it.
ENV FASTA_URL=${FASTA_URL} \
    GTF_URL=${GTF_URL} \
    ASSEMBLY=${ASSEMBLY} \
    GENEBUILD=${GENEBUILD} \
    REF_DIR=/data/ref \
    WORK_DIR=/data \
    PATH=/usr/lib/jvm/temurin-21/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# ---- Reusable entrypoint: `docker run <img> <pipeline> [args...]` ---------
# `nextflow` is the entrypoint so the same image runs both pipelines:
#   docker run --rm -v /data/proj3:/data proj3_cfdip:1.0.0 \
#     /opt/pipelines/chipseq -profile docker --input /data/samples.csv
ENTRYPOINT ["nextflow", "run"]
