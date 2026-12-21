#!/usr/bin/env bash
# ci/build-image.sh <image:tag> — builds the image and loads it into the local Docker
# Needs JF_HOST, JF_USER, JF_TOKEN, APP_VERSION and IMAGE_REV, plus dist/*.whl and requirements.lock.
# Optional: BASE_DIGEST (default: current digest of the base), VCS_REF (default: HEAD), BUILD_DATE (default: now, UTC) and
# CACHE_EXPORT (default 1; the PR uses 0 because it only reads the cache).
# Locally: docker buildx create --use (the registry cache needs the docker-container driver).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 1 ] || die "Uso: $0 <imagem:tag>"
require_env JF_HOST JF_USER JF_TOKEN APP_VERSION IMAGE_REV
[[ "${CACHE_EXPORT:-1}" =~ ^[01]$ ]] || die "CACHE_EXPORT deve ser 0 ou 1: ${CACHE_EXPORT}"
IMG="$1"; REG="$JF_HOST"
compgen -G "dist/*.whl" > /dev/null || die "nenhum wheel encontrado em dist/"

# Base digest, saved to become an image property
if [ -z "${BASE_DIGEST:-}" ]; then
  BASE_DIGEST=$(docker buildx imagetools inspect "$REG/${P}-docker/python:3.13-slim" \
    | awk '/^Digest:/ && !f {print $2; f=1}')
fi
[[ "${BASE_DIGEST:-}" =~ ^sha256:[0-9a-f]{64}$ ]] || die "digest da imagem base ausente ou inválido: ${BASE_DIGEST:-}"
echo "$BASE_DIGEST" > .base_digest

# Credentials only as BuildKit secrets, in temporary files removed on exit
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
(
  umask 077
  printf '[global]\nindex-url = %s\n' "$(pypi_index_url)" > "$tmp/pip.conf"
  printf 'machine %s\nlogin %s\npassword %s\n' "$REG" "$JF_USER" "$JF_TOKEN" > "$tmp/apt.conf"
)

# BuildKit cache in Artifactory: always read; written only with CACHE_EXPORT=1
CACHE_REF="$REG/${P}-docker-cache-local/pyapp:buildcache"
cache_to=()
if [ "${CACHE_EXPORT:-1}" = 1 ]; then
  cache_to=(--cache-to "type=registry,ref=$CACHE_REF,mode=max,image-manifest=true,oci-mediatypes=true")
fi

# --provenance=false: the image is pushed as a plain manifest (manifest.json) that gets the properties
jf docker buildx build --load --provenance=false --platform linux/amd64 -t "$IMG" \
  --build-arg REGISTRY="$REG" --build-arg BASE_DIGEST="$BASE_DIGEST" \
  --build-arg APP_VERSION --build-arg IMAGE_REV \
  --build-arg VCS_REF="${VCS_REF:-$(git rev-parse HEAD)}" \
  --build-arg BUILD_DATE="${BUILD_DATE:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}" \
  --secret id=pipconf,src="$tmp/pip.conf" \
  --secret id=aptauth,src="$tmp/apt.conf" \
  --cache-from "type=registry,ref=$CACHE_REF" \
  ${cache_to[@]+"${cache_to[@]}"} \
  .
