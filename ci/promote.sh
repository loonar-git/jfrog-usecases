#!/usr/bin/env bash
# ci/promote.sh <build> <number> <qa|prod> — Xray gate and promotion repository by repository
# Returns the promoted image tag (X.Y.Z-N): output "tag" in GitHub Actions, for ci/deploy.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 3 ] || die "usage: $0 <build> <number> <qa|prod>"
B="$1"; N="$2"; ALVO="$3"
[[ "$B" =~ ^(pyapp|pyapp-image-rebuild)$ ]] || die "invalid build: $B"
[[ "$N" =~ ^[0-9]+(-[0-9]+\.[0-9]+\.[0-9]+)?$ ]] || die "invalid build number: $N"
case "$ALVO" in
  qa)   DE=dev; PARA=qa;   PYPI_DE=pyapp-pypi-dev-local; PYPI_PARA=pyapp-pypi-qa-local;      STATUS=QA ;;
  prod) DE=qa;  PARA=prod; PYPI_DE=pyapp-pypi-qa-local;  PYPI_PARA=pyapp-pypi-release-local; STATUS=PROD ;;
  *) die "invalid target: $ALVO (use qa or prod)" ;;
esac
jf_require_flags "rt build-promote" --source-repo --status --copy --project

jf build-scan "$B" "$N" --project=pyapp      # gate: stops here if the watch fails the build

pares=("pyapp-docker-${DE}-local:pyapp-docker-${PARA}-local"
       "pyapp-generic-${DE}-local:pyapp-generic-${PARA}-local")
# The rebuild build has no wheel: PyPI is promoted only if the build has an artifact there
if [ "$(jf rt search --build="$B/$N" "${PYPI_DE}/" | jq length)" -gt 0 ]; then
  pares+=("${PYPI_DE}:${PYPI_PARA}")
fi
for par in "${pares[@]}"; do
  jf rt build-promote "$B" "$N" "${par#*:}" --source-repo="${par%%:*}" \
    --status="$STATUS" --copy --project=pyapp
done

# Promoted image tag, for the deploy step
TAG=$(jf rt search --build="$B/$N" "pyapp-docker-${PARA}-local/pyapp/*/manifest.json" \
  | jq -r '.[].path' | sed -E 's|^[^/]+/pyapp/([^/]+)/manifest\.json$|\1|' | sort -u)
[ "$(wc -l <<<"$TAG")" -eq 1 ] && [[ "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] \
  || die "expected one image in pyapp-docker-${PARA}-local for $B/$N, got: $TAG"
gh_output "tag=$TAG"
echo "Promoted to ${PARA}: pyapp:$TAG"
