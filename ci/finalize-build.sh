#!/usr/bin/env bash
# ci/finalize-build.sh — fecha o build info, faz o scan do build e registra o Release Bundle
# Precisa de JFROG_CLI_BUILD_NAME, JFROG_CLI_BUILD_NUMBER, APP_VERSION e IMAGE_REV.
# Rode em um passo SEM variáveis de credencial: o build-collect-env grava o ambiente no build info.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
require_env JFROG_CLI_BUILD_NAME JFROG_CLI_BUILD_NUMBER APP_VERSION IMAGE_REV
for v in JF_TOKEN JF_USER JFROG_ACCESS_TOKEN JF_ACCESS_TOKEN; do
  [ -z "${!v:-}" ] || die "a variável $v está definida. Execute esta etapa sem variáveis de credenciais."
done
B="$JFROG_CLI_BUILD_NAME"; N="$JFROG_CLI_BUILD_NUMBER"

jf_require_flags "release-bundle-create" --spec --signing-key --project
jf rt build-collect-env "$B" "$N"
jf rt build-add-git "$B" "$N"
jf rt build-publish "$B" "$N" --project="$P"
jf_build_scan "$B" "$N"      # gate: para aqui se o watch reprovar o build

spec=$(mktemp); trap 'rm -f "$spec"' EXIT
printf '{"files":[{"build":"%s/%s","project":"%s"}]}\n' "$B" "$N" "$P" > "$spec"
jf release-bundle-create pyapp "${APP_VERSION}-${IMAGE_REV}" \
  --spec="$spec" --signing-key=pyapp-rb --project="$P"
gh_output "build_number=$N"
