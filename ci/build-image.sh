#!/usr/bin/env bash
# ci/build-image.sh <image:tag> — gera a imagem e carrega no Docker local
# Precisa de JF_HOST, JF_USER, JF_TOKEN, APP_VERSION e IMAGE_REV, além de dist/*.whl e requirements.lock.
# Opcionais: BASE_DIGEST (padrão: digest atual da base), VCS_REF (padrão: HEAD), BUILD_DATE (padrão: agora, em UTC) e
# CACHE_EXPORT (padrão 1; o PR usa 0 porque só lê o cache).
# Localmente: docker buildx create --use (o cache no registry exige o driver docker-container).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 1 ] || die "Uso: $0 <imagem:tag>"
require_env JF_HOST JF_USER JF_TOKEN APP_VERSION IMAGE_REV
[[ "${CACHE_EXPORT:-1}" =~ ^[01]$ ]] || die "CACHE_EXPORT deve ser 0 ou 1: ${CACHE_EXPORT}"
IMG="$1"; REG="$JF_HOST"
compgen -G "dist/*.whl" > /dev/null || die "nenhum wheel encontrado em dist/"

# Digest da base, salvo para virar propriedade da imagem
if [ -z "${BASE_DIGEST:-}" ]; then
  BASE_DIGEST=$(docker buildx imagetools inspect "$REG/${P}-docker/python:3.13-slim" \
    | awk '/^Digest:/ && !f {print $2; f=1}')
fi
[[ "${BASE_DIGEST:-}" =~ ^sha256:[0-9a-f]{64}$ ]] || die "digest da imagem base ausente ou inválido: ${BASE_DIGEST:-}"
echo "$BASE_DIGEST" > .base_digest

# Credenciais só como secrets do BuildKit, em arquivos temporários apagados na saída
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
(
  umask 077
  printf '[global]\nindex-url = %s\n' "$(pypi_index_url)" > "$tmp/pip.conf"
  printf 'machine %s\nlogin %s\npassword %s\n' "$REG" "$JF_USER" "$JF_TOKEN" > "$tmp/apt.conf"
)

# Cache do BuildKit no Artifactory: sempre lido; gravado só com CACHE_EXPORT=1
CACHE_REF="$REG/${P}-docker-cache-local/pyapp:buildcache"
cache_to=()
if [ "${CACHE_EXPORT:-1}" = 1 ]; then
  cache_to=(--cache-to "type=registry,ref=$CACHE_REF,mode=max,image-manifest=true,oci-mediatypes=true")
fi

# --provenance=false: a imagem sobe como manifest simples (manifest.json), que recebe as propriedades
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
