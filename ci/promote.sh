#!/usr/bin/env bash
# ci/promote.sh <build> <number> <qa|prod> — Xray gate and promotion repository by repository
# Returns the promoted image tag (X.Y.Z-N): output "tag" in GitHub Actions, for ci/deploy.sh.
#
# The trial refuses build promotion with a source repository ("Unable to find artifacts of build
# ... from <project>-build-info repo", platform/check-trial.sh step 2), and a promotion without it would
# copy every artifact of the build into a single target repository. So the promotion is split:
#   1. image: jf rt docker-promote of the tag, from the stage repository to the next one (copy);
#   2. lock, reports, SBOM and wheel: jf rt cp filtered by the build, one repository pair at a time;
#   3. build status (QA or PROD): build promotion without a target repository, which only records
#      the status in the promotion history.
# Copy keeps the properties (build.name, build.number), so the next promotion finds the same files.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 3 ] || die "Uso: $0 <build> <número> <qa|prod>"
B="$1"; N="$2"; ALVO="$3"
[[ "$B" =~ ^(pyapp|pyapp-image-rebuild)$ ]] || die "build inválido: $B"
[[ "$N" =~ ^[0-9]+(-[0-9]+\.[0-9]+\.[0-9]+)?$ ]] || die "número de build inválido: $N"
case "$ALVO" in
  qa)   DE=dev; PARA=qa;   PYPI_DE=${P}-pypi-dev-local; PYPI_PARA=${P}-pypi-qa-local;      STATUS=QA ;;
  prod) DE=qa;  PARA=prod; PYPI_DE=${P}-pypi-qa-local;  PYPI_PARA=${P}-pypi-release-local; STATUS=PROD ;;
  *) die "destino inválido: $ALVO (use qa ou prod)" ;;
esac
jf_require_flags "rt docker-promote" --source-tag --target-tag --copy
jf_require_flags "rt copy" --build --project --fail-no-op
jf_require_flags "rt search" --build --project

jf_build_scan "$B" "$N"      # gate: stops here if the watch fails the build

# Image tag of the build: the DEV copy is never moved, so it always carries the build properties
TAG=$(jf rt search --build="$B/$N" --project="$P" "${P}-docker-dev-local/pyapp/*/manifest.json" \
  | jq -r '.[].path' | sed -E 's|^[^/]+/pyapp/([^/]+)/manifest\.json$|\1|' | sort -u)
[ "$(wc -l <<<"$TAG")" -eq 1 ] && [[ "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] \
  || die "esperava uma única imagem em ${P}-docker-dev-local para $B/$N, mas encontrei: $TAG"

# 1. Image: the same digest, copied tag by tag (the tag is never reused, so nothing is overwritten)
# Already there (a rerun after a later step failed): Strict Tag Overwrite would refuse the copy
if [ "$(jf rt search "${P}-docker-${PARA}-local/pyapp/${TAG}/manifest.json" | jq length)" -eq 1 ]; then
  echo "pyapp:$TAG já está em ${P}-docker-${PARA}-local"
else
  jf rt docker-promote pyapp "${P}-docker-${DE}-local" "${P}-docker-${PARA}-local" \
    --source-tag="$TAG" --target-tag="$TAG" --copy
fi

# 2. Files of the build, each repository pair on its own (placeholders keep the full path).
# The rebuild build has no wheel: PyPI is copied only if the build has an artifact there.
pares=("${P}-generic-${DE}-local:${P}-generic-${PARA}-local")
if [ "$(jf rt search --build="$B/$N" --project="$P" "${PYPI_DE}/" | jq length)" -gt 0 ]; then
  pares+=("${PYPI_DE}:${PYPI_PARA}")
fi
# A rerun skips a pair already copied: overwriting needs DELETE_OVERWRITE, which ci-promote lacks.
for par in "${pares[@]}"; do
  de=$(jf rt search --build="$B/$N" --project="$P" "${par%%:*}/" | jq length)
  para=$(jf rt search --build="$B/$N" --project="$P" "${par#*:}/" | jq length)
  if [ "$para" -gt 0 ] && [ "$para" -eq "$de" ]; then
    echo "${par#*:} já contém todos os arquivos de $B/$N (total: $de)"
    continue
  fi
  jf rt copy "${par%%:*}/(*)" "${par#*:}/{1}" --build="$B/$N" --project="$P" --fail-no-op
done

# 3. Build status (QA or PROD) in the promotion history
jf_build_status "$B" "$N" "$STATUS" "pyapp:$TAG para $PARA" \
  || die "não foi possível registrar o status $STATUS no build $B/$N"

# The image must now be in the target stage
[ "$(jf rt search "${P}-docker-${PARA}-local/pyapp/${TAG}/manifest.json" | jq length)" -eq 1 ] \
  || die "imagem pyapp:$TAG não encontrada em ${P}-docker-${PARA}-local após a promoção"
gh_output "tag=$TAG"
echo "Imagem promovida para ${PARA}: pyapp:$TAG"
