#!/usr/bin/env bash
# Build and publish the cfMeDIP runtime image to GHCR.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OWNER="${GHCR_OWNER:-johnmcma}"
IMAGE="${IMAGE:-proj3_cfdip:1.0.0}"
PACKAGE="${GHCR_PACKAGE:-proj3-cfdip}"
VERSION="${VERSION:-1.0.0}"
GHCR_IMAGE="ghcr.io/${OWNER}/${PACKAGE}:${VERSION}"

command -v docker >/dev/null 2>&1 || { echo "ERROR: docker is required" >&2; exit 1; }
docker info >/dev/null 2>&1 || {
  echo "ERROR: Docker daemon is not running. Start Docker Desktop and retry." >&2
  exit 1
}

if [[ ! -f "$HOME/.docker/config.json" ]] || ! grep -q 'ghcr.io' "$HOME/.docker/config.json"; then
  cat >&2 <<EOF
WARNING: No ghcr.io entry is present in ~/.docker/config.json.
Authenticate once with a GitHub PAT that has 'write:packages':
  echo 'YOUR_PAT' | docker login ghcr.io -u ${OWNER} --password-stdin
EOF
fi

"$ROOT/scripts/build-image.sh"
docker tag "$IMAGE" "$GHCR_IMAGE"
docker push "$GHCR_IMAGE"

DIGEST="$(docker inspect --format='{{index .RepoDigests 0}}' "$GHCR_IMAGE" 2>/dev/null || true)"
if [[ -z "$DIGEST" ]]; then
  DIGEST="$(docker buildx imagetools inspect "$GHCR_IMAGE" --format '{{json .Manifest.Digest}}' 2>/dev/null | tr -d '"' || true)"
fi

printf '\nPushed: %s\n' "$GHCR_IMAGE"
[[ -n "$DIGEST" ]] && printf 'Digest: %s\n' "$DIGEST"
