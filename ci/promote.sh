#!/usr/bin/env bash
# ci/promote.sh <build> <number> <qa|prod> — Xray gate and promotion repository by repository
# Returns the promoted image tag (X.Y.Z-N): output "tag" in GitHub Actions, for ci/deploy.sh.
#
# The trial refuses build promotion with a source repository ("Unable to find artifacts of build
# ... from pyapp-build-info repo", platform/check-trial.sh step 2), and a promotion without it would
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
[ $# -eq 3 ] || die "usage: $0 <build> <number> <qa|prod>"
B="$1"; N="$2"; ALVO="$3"
[[ "$B" =~ ^(pyapp|pyapp-image-rebuild)$ ]] || die "invalid build: $B"
[[ "$N" =~ ^[0-9]+(-[0-9]+\.[0-9]+\.[0-9]+)?$ ]] || die "invalid build number: $N"
case "$ALVO" in
  qa)   DE=dev; PARA=qa;   PYPI_DE=pyapp-pypi-dev-local; PYPI_PARA=pyapp-pypi-qa-local;      STATUS=QA ;;
  prod) DE=qa;  PARA=prod; PYPI_DE=pyapp-pypi-qa-local;  PYPI_PARA=pyapp-pypi-release-local; STATUS=PROD ;;
  *) die "invalid target: $ALVO (use qa or prod)" ;;
esac
jf_require_flags "rt docker-promote" --source-tag --target-tag --copy
jf_require_flags "rt copy" --build --project --fail-no-op
jf_require_flags "rt search" --build --project

jf_build_scan "$B" "$N"      # gate: stops here if the watch fails the build

# Image tag of the build: the DEV copy is never moved, so it always carries the build properties
TAG=$(jf rt search --build="$B/$N" --project=pyapp "pyapp-docker-dev-local/pyapp/*/manifest.json" \
  | jq -r '.[].path' | sed -E 's|^[^/]+/pyapp/([^/]+)/manifest\.json$|\1|' | sort -u)
[ "$(wc -l <<<"$TAG")" -eq 1 ] && [[ "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] \
  || die "expected one image in pyapp-docker-dev-local for $B/$N, got: $TAG"

# 1. Image: the same digest, copied tag by tag (the tag is never reused, so nothing is overwritten)
# Already there (a rerun after a later step failed): Strict Tag Overwrite would refuse the copy
if [ "$(jf rt search "pyapp-docker-${PARA}-local/pyapp/${TAG}/manifest.json" | jq length)" -eq 1 ]; then
  echo "pyapp:$TAG already in pyapp-docker-${PARA}-local"
else
  jf rt docker-promote pyapp "pyapp-docker-${DE}-local" "pyapp-docker-${PARA}-local" \
    --source-tag="$TAG" --target-tag="$TAG" --copy
fi

# 2. Files of the build, each repository pair on its own (placeholders keep the full path).
# The rebuild build has no wheel: PyPI is copied only if the build has an artifact there.
pares=("pyapp-generic-${DE}-local:pyapp-generic-${PARA}-local")
if [ "$(jf rt search --build="$B/$N" --project=pyapp "${PYPI_DE}/" | jq length)" -gt 0 ]; then
  pares+=("${PYPI_DE}:${PYPI_PARA}")
fi
# A rerun skips a pair already copied: overwriting needs DELETE_OVERWRITE, which ci-promote lacks.
for par in "${pares[@]}"; do
  de=$(jf rt search --build="$B/$N" --project=pyapp "${par%%:*}/" | jq length)
  para=$(jf rt search --build="$B/$N" --project=pyapp "${par#*:}/" | jq length)
  if [ "$para" -gt 0 ] && [ "$para" -eq "$de" ]; then
    echo "${par#*:} already has the $de files of $B/$N"
    continue
  fi
  jf rt copy "${par%%:*}/(*)" "${par#*:}/{1}" --build="$B/$N" --project=pyapp --fail-no-op
done

# 3. Build status (QA or PROD) in the promotion history
jf_build_status "$B" "$N" "$STATUS" "pyapp:$TAG to $PARA" \
  || die "could not record status $STATUS on build $B/$N"

# The image must now be in the target stage
[ "$(jf rt search "pyapp-docker-${PARA}-local/pyapp/${TAG}/manifest.json" | jq length)" -eq 1 ] \
  || die "pyapp:$TAG not found in pyapp-docker-${PARA}-local after the promotion"
gh_output "tag=$TAG"
echo "Promoted to ${PARA}: pyapp:$TAG"
