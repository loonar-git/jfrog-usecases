#!/usr/bin/env bash
# ci/publish-image.sh <image:tag> — scans with the policies, pushes, sets properties and publishes
# the CycloneDX SBOM to <project>-generic-dev-local/pyapp/<app version>/<N>/sbom.cdx.json
# Needs APP_VERSION, IMAGE_REV and .base_digest; REBUILD_REASON and VCS_REF are optional.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 1 ] || die "Uso: $0 <imagem:tag>"
require_env APP_VERSION IMAGE_REV
[ -s .base_digest ] || die "arquivo .base_digest ausente ou vazio. Execute ci/build-image.sh primeiro."
IMG="$1"; TAG="${IMG##*:}"
[ "$TAG" = "${APP_VERSION}-${IMAGE_REV}" ] || die "a tag $TAG difere de ${APP_VERSION}-${IMAGE_REV}"
REPO_PATH="${IMG#*/}"; REPO="${REPO_PATH%%/*}"
GEN="${P}-generic-dev-local/pyapp/${APP_VERSION}/${IMAGE_REV}"

jf_require_flags "docker scan" --project --format --sbom --vuln --fail
jf docker scan --help 2>&1 | grep -qi cyclonedx || die "jf docker scan não oferece o formato cyclonedx"

# Gate: stops here if a policy blocks (Fail Build)
jf docker scan "$IMG" --project="$P"

# CycloneDX SBOM of the image (all components), published next to the lock of the same revision.
# --project is needed: without it the CLI asks Xray for the contextual analysis entitlement in the
# global scope, which the CI identity (project roles only) gets as 403. With a project, cyclonedx
# refuses violations ("Violations are not supported in CycloneDX format"); --vuln reports
# vulnerabilities instead, and --fail=false because the gate above already decided.
rm -f sbom.cdx.json
jf docker scan "$IMG" --project="$P" --vuln --format=cyclonedx --sbom --fail=false > sbom.cdx.json
jq -e '.bomFormat == "CycloneDX"' sbom.cdx.json > /dev/null || die "sbom.cdx.json não é um documento CycloneDX"

jf docker push "$IMG"

M="${REPO}/pyapp/${TAG}/manifest.json"
jf rt search "$M" | jq -e 'length == 1' > /dev/null || die "manifesto não encontrado: $M"
props="app.version=${APP_VERSION};image.rev=${IMAGE_REV};base.digest=$(cat .base_digest)"
props+=";lock.sha256=$(sha256sum requirements.lock | cut -d' ' -f1)"
props+=";vcs.commit=${VCS_REF:-$(git rev-parse HEAD)};rebuild.reason=${REBUILD_REASON:-lancamento}"
jf rt set-props "$M" "$props"

jf rt upload sbom.cdx.json "$GEN/" --target-props="app.version=${APP_VERSION};image.rev=${IMAGE_REV}"
