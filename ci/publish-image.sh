#!/usr/bin/env bash
# ci/publish-image.sh <image:tag> — scans with the policies, pushes, sets properties and stores the SBOM
# Needs APP_VERSION, IMAGE_REV and .base_digest; REBUILD_REASON and VCS_REF are optional.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 1 ] || die "usage: $0 <image:tag>"
require_env APP_VERSION IMAGE_REV
[ -s .base_digest ] || die ".base_digest missing: run ci/build-image.sh first"
IMG="$1"; TAG="${IMG##*:}"
[ "$TAG" = "${APP_VERSION}-${IMAGE_REV}" ] || die "tag $TAG differs from ${APP_VERSION}-${IMAGE_REV}"
REPO_PATH="${IMG#*/}"; REPO="${REPO_PATH%%/*}"
GEN="pyapp-generic-dev-local/pyapp/${APP_VERSION}/${IMAGE_REV}"

# Gate: stops here if a policy blocks (Fail Build)
jf docker scan "$IMG" --project=pyapp

# SBOM CycloneDX of the image, if this JFrog CLI version offers the format
mkdir -p reports
if jf docker scan --help 2>&1 | grep -qi cyclonedx; then
  jf docker scan "$IMG" --project=pyapp --fail=false --format=cyclonedx > "reports/sbom-${TAG}.cdx.json"
else
  echo "warning: jf docker scan has no cyclonedx format; SBOM skipped (export it from Xray)" >&2
fi

jf docker push "$IMG"

M="${REPO}/pyapp/${TAG}/manifest.json"
jf rt search "$M" | jq -e 'length == 1' > /dev/null || die "manifest not found: $M"
props="app.version=${APP_VERSION};image.rev=${IMAGE_REV};base.digest=$(cat .base_digest)"
props+=";lock.sha256=$(sha256sum requirements.lock | cut -d' ' -f1)"
props+=";vcs.commit=${VCS_REF:-$(git rev-parse HEAD)};rebuild.reason=${REBUILD_REASON:-lancamento}"
jf rt set-props "$M" "$props"

if [ -s "reports/sbom-${TAG}.cdx.json" ]; then
  jf rt upload "reports/sbom-${TAG}.cdx.json" "$GEN/" --target-props="app.version=${APP_VERSION};image.rev=${IMAGE_REV}"
fi
