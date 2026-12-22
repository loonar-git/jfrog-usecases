#!/usr/bin/env bash
# ci/publish-image.sh <image:tag> — faz o scan com as policies, o push, grava as propriedades e publica
# o SBOM CycloneDX em <project>-generic-dev-local/pyapp/<versão do app>/<N>/sbom.cdx.json
# Precisa de APP_VERSION, IMAGE_REV e .base_digest; REBUILD_REASON e VCS_REF são opcionais.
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

# Gate: para aqui se uma policy bloquear (Fail Build)
jf docker scan "$IMG" --project="$P"

# SBOM CycloneDX da imagem (todos os componentes), publicado ao lado do lock da mesma revisão.
# O --project é necessário: sem ele, a CLI pede ao Xray o direito de contextual analysis no
# escopo global, e a identidade do CI (só papéis de projeto) recebe 403. Com projeto, o cyclonedx
# recusa violações ("Violations are not supported in CycloneDX format"); o --vuln informa
# as vulnerabilidades no lugar delas, e --fail=false porque o gate acima já decidiu.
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
