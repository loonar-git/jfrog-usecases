#!/usr/bin/env bash
# ci/publish-chart.sh — packages deploy/helm/pyapp and pushes it to <project>-helm-local.
# Run by hand during preparation (docs/preparacao.md, section 5); the CI does not publish the chart.
# The chart version is the "version" of Chart.yaml and does not follow the app version.
# After publishing, set the GitHub variable PYAPP_CHART_VERSION to that version.
# Needs JF_HOST, JF_USER and JF_TOKEN (token of whoever publishes, only in the shell).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
require_env JF_HOST JF_USER JF_TOKEN
CHART=deploy/helm/pyapp
VERSION=$(helm show chart "$CHART" | awk '/^version:/ && !f {print $2; f=1}')
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "versão inválida do chart em $CHART/Chart.yaml: $VERSION"
REF="oci://${JF_HOST}/${P}-helm-local/pyapp"

tmp=$(mktemp -d); trap 'rm -rf "$tmp"; helm registry logout "$JF_HOST" > /dev/null 2>&1 || true' EXIT
printf '%s' "$JF_TOKEN" | helm registry login "$JF_HOST" --username "$JF_USER" --password-stdin

# A published version is never overwritten: bump version in Chart.yaml for any change
if helm show chart "$REF" --version "$VERSION" > /dev/null 2>&1; then
  die "o chart pyapp $VERSION já está em ${P}-helm-local. Incremente a versão em $CHART/Chart.yaml."
fi

helm lint --strict "$CHART" --set image.repository=example.invalid/pyapp \
  --set image.digest=sha256:0000000000000000000000000000000000000000000000000000000000000000
helm package "$CHART" -d "$tmp"
helm push "$tmp/pyapp-${VERSION}.tgz" "oci://${JF_HOST}/${P}-helm-local"
echo "Chart pyapp $VERSION publicado. Defina a variável no GitHub: gh variable set PYAPP_CHART_VERSION --body $VERSION"
