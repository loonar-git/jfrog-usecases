#!/usr/bin/env bash
# ci/finalize-build.sh — closes the build info, scans the build and records the Release Bundle
# Needs JFROG_CLI_BUILD_NAME, JFROG_CLI_BUILD_NUMBER, APP_VERSION and IMAGE_REV.
# Run in a step WITHOUT credential variables: build-collect-env stores the environment in the build info.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
require_env JFROG_CLI_BUILD_NAME JFROG_CLI_BUILD_NUMBER APP_VERSION IMAGE_REV
for v in JF_TOKEN JF_USER JFROG_ACCESS_TOKEN JF_ACCESS_TOKEN; do
  [ -z "${!v:-}" ] || die "$v is set: run this step without credential variables"
done
B="$JFROG_CLI_BUILD_NAME"; N="$JFROG_CLI_BUILD_NUMBER"

jf_require_flags "release-bundle-create" --spec --signing-key --project
jf rt build-collect-env "$B" "$N"
jf rt build-add-git "$B" "$N"
jf rt build-publish "$B" "$N" --project=pyapp
jf build-scan "$B" "$N" --project=pyapp      # gate: stops here if the watch fails the build

spec=$(mktemp); trap 'rm -f "$spec"' EXIT
printf '{"files":[{"build":"%s/%s","project":"pyapp"}]}\n' "$B" "$N" > "$spec"
jf release-bundle-create pyapp "${APP_VERSION}-${IMAGE_REV}" \
  --spec="$spec" --signing-key=pyapp-rb --project=pyapp
gh_output "build_number=$N"
