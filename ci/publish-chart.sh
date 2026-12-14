#!/usr/bin/env bash
# ci/publish-chart.sh — packages deploy/helm/pyapp with the app version and pushes it to pyapp-helm-local.
# Needs JF_HOST, JF_USER, JF_TOKEN and APP_VERSION. The chart version follows the app version.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
require_env JF_HOST JF_USER JF_TOKEN APP_VERSION

tmp=$(mktemp -d); trap 'rm -rf "$tmp"; helm registry logout "$JF_HOST" > /dev/null 2>&1 || true' EXIT
printf '%s' "$JF_TOKEN" | helm registry login "$JF_HOST" --username "$JF_USER" --password-stdin
helm lint --strict deploy/helm/pyapp --set image.repository=example.invalid/pyapp \
  --set image.digest=sha256:0000000000000000000000000000000000000000000000000000000000000000
helm package deploy/helm/pyapp --version "$APP_VERSION" --app-version "$APP_VERSION" -d "$tmp"
helm push "$tmp/pyapp-${APP_VERSION}.tgz" "oci://${JF_HOST}/pyapp-helm-local"
