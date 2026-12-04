#!/usr/bin/env bash
# Build the cfMeDIP Nextflow runtime image from the lock values in versions.yml.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOCKERFILE="$ROOT/container/Dockerfile"
IMAGE="${IMAGE:-proj3_cfdip:1.0.0}"

command -v docker >/dev/null 2>&1 || { echo "ERROR: docker is required" >&2; exit 1; }
[[ -f "$DOCKERFILE" ]] || { echo "ERROR: missing $DOCKERFILE" >&2; exit 1; }

exec docker build \
  --platform linux/amd64 \
  --file "$DOCKERFILE" \
  --tag "$IMAGE" \
  --label "org.opencontainers.image.source=https://github.com/JohnMCMa/Proj3_cfMeDIP" \
  --label "proj3.lock_date=2026-12-03" \
  "$ROOT"
