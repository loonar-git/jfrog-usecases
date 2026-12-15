#!/usr/bin/env bash
# platform/check-trial.sh — tests on the trial what decides plan B (spec section 6).
# WRITES TO THE TRIAL: build pyapp-check and path check/ of the DEV and QA repositories of the
# project in JFROG_CLI_BUILD_PROJECT (default pyapp).
# Needs: jf configured (jf login) with an admin or project-admin token, Terraform of phase 2
# applied and the pyapp-rb signing key created in Keys Management.
# Result: reports/check-trial-<timestamp>.md (git-ignored); copy it to docs/progresso.md.
# Usage: platform/check-trial.sh          versions, known limitations, then the tests (asks first)
#        platform/check-trial.sh --info   versions and known limitations only (read-only)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
# shellcheck source=ci/lib.sh
source ci/lib.sh

B=pyapp-check
N="$(date +%Y%m%d%H%M%S)"
mkdir -p reports
OUT="reports/check-trial-$N.md"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

INFO_ONLY=false
case "${1:-}" in
  --info) INFO_ONLY=true ;;
  "") ;;
  *) die "unknown option: $1 (use --info for the read-only report)" ;;
esac

# --- 0. Platform found and known limitations (read-only) -----------------------------------
# Versions come from the platform; the subscription name is not exposed by the API of a SaaS
# instance (/api/system/licenses answers "Artifactory Online does not require license").
rt_version=$(jf rt curl -s /api/system/version 2>/dev/null | jq -r '.version // "unknown"' 2>/dev/null || echo unknown)
xr_version=$(jf xr curl -s /api/v1/system/version 2>/dev/null | jq -r '.xray_version // "unknown"' 2>/dev/null || echo unknown)
evd_version=$(jf api /evidence/api/v1/system/version 2>/dev/null || echo unknown)
cli_version=$(jf --version 2>/dev/null | awk '{print $NF}')
# Evidence already attached to the Release Bundles of the project (Xray creates a CycloneDX VEX
# for each scanned Release Bundle v2, even when jf evd create is refused)
q=$(jq -nc --arg r "$P-release-bundles-v2" '{query: "{ evidence { searchEvidence(where: {hasSubjectWith: {repositoryKey: \"\($r)\"}}, first: 100) { totalCount edges { node { predicateSlug createdBy } } } } }"}')
evd_rb=$(jf api /onemodel/api/v1/graphql -X POST -H 'Content-Type: application/json' -d "$q" 2>/dev/null \
  | jq -r '.data.evidence.searchEvidence | "\(.totalCount) (\([.edges[].node | "\(.predicateSlug) by \(.createdBy | split("@")[0])"] | unique | join(", ")))"' 2>/dev/null || echo unknown)

{
  printf '# check-trial %s\n\n## Platform found\n\n| Item | Value |\n| --- | --- |\n' "$N"
  printf '| JFrog project | %s |\n' "$P"
  printf '| Artifactory | %s |\n| Xray | %s |\n| Evidence service | %s |\n| JFrog CLI | %s |\n' \
    "$rt_version" "$xr_version" "$evd_version" "$cli_version"
  printf '| Subscription | Not exposed by the API: check Administration -> Subscription (expected: Enterprise X Trial) |\n'
  printf '| Evidence on %s-release-bundles-v2 | %s |\n' "$P" "$evd_rb"
  cat <<'MD'

## Known limitations of the Enterprise X trial (tested 11 to 15/12/2026)

| Feature | Behaviour in the trial | What the project does |
| --- | --- | --- |
| Evidence (`jf evd create`) | Refused: "evidence deployment requires an Enterprise+ license". The Evidence tab shows on packages and builds, but stays empty. Only Xray adds evidence by itself: a CycloneDX VEX on each scanned Release Bundle v2, the only evidence in the Content Graph | Plan B: reports as build info artifacts with properties; the signature comes from the Release Bundle |
| Release Bundle v2 promotion | Ended on 31/07/2026 (AppTrust replaces it, Enterprise+ only) | Promotion by copy plus build status (`ci/promote.sh`); the bundle is only the signed record |
| `jf rt build-promote --source-repo` | Refused: "Unable to find artifacts of build ..." | `jf rt copy --build` per repository, then the build status |
| Advanced Security (contextual analysis, SAST, secrets, IaC) | Blocked | Bandit, gitleaks and Hadolint in CI |
| Curation and Catalog | Blocked | Xray policies and watches; the Frogbot result upload answers 403 (needs Catalog Admin), so it only warns |
| AppTrust, Runtime, Distribution, Edge, Workers, Connect, JFrog ML, multi-site, Smart Archiving | Blocked or absent | Out of scope; shown as evolution |
| `TRIGGER_SECURITY` in a custom project role | Refused (admin action) | Not used by the CI roles |
| Cleanup Policies | Created inactive by the API | Second `terraform apply -var cleanup_enabled=true` |
| Build scan and build status with project roles only | 403 | Second OIDC exchange with the `<project>-ci-build-scan` group (`build_ops_token`) |
| Trial validity | Ends on the date shown in the Launcher; email verification needed for full access | Check before the demo |
MD
} > "$OUT"
tail -n +3 "$OUT"

if $INFO_ONLY; then echo; echo "Results: $OUT"; exit 0; fi

echo
echo "This script writes to the JFrog trial (build $B/$N, path check/ in DEV and QA)."
read -r -p "Continue? [y/N] " ok
[ "$ok" = "y" ] || { echo "Aborted."; exit 1; }

printf '\n## Tests\n\n| Step | Result | Detail |\n| --- | --- | --- |\n' >> "$OUT"
record() { printf '| %s | %s | %s |\n' "$1" "$2" "${3//|/\/}" >> "$OUT"; echo "[$2] $1: $3"; }
# Useful error line: the API "message" when the output ends in a JSON error, else the last line
why() {
  local m
  m=$(grep -o '"message"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$1" | tail -1 | sed -E 's/^"message"[[:space:]]*:[[:space:]]*"//; s/"$//')
  if [ -n "$m" ]; then printf '%s' "$m"; else tail -1 <<<"$1"; fi
}

# --- 1. Evidence: create and verify ---------------------------------------------------------
step1() {
  jf_require_flags "evd create" --predicate --predicate-type --subject-repo-path --key || return 1
  jf_require_flags "evd verify" --subject-repo-path --public-keys || return 1
  openssl ecparam -name prime256v1 -genkey -noout -out "$tmp/evd.key" 2>/dev/null
  openssl ec -in "$tmp/evd.key" -pubout -out "$tmp/evd.pub" 2>/dev/null
  echo "check $N" > "$tmp/evidence-subject.txt"
  jf rt upload "$tmp/evidence-subject.txt" "$P-generic-dev-local/check/$N/" --flat --project="$P" || return 1
  printf '{"check":"%s","result":"passed"}\n' "$N" > "$tmp/predicate.json"
  jf evd create --predicate "$tmp/predicate.json" \
    --predicate-type "https://in-toto.io/attestation/test-result/v0.1" \
    --subject-repo-path "$P-generic-dev-local/check/$N/evidence-subject.txt" \
    --key "$tmp/evd.key" --project="$P" || return 1
  jf evd verify --subject-repo-path "$P-generic-dev-local/check/$N/evidence-subject.txt" \
    --public-keys "$tmp/evd.pub" --project="$P"
}
if out=$(step1 2>&1); then record "1. jf evd create + verify" PASS "evidence created and verified"
else record "1. jf evd create + verify" FAIL "$(why "$out") -> adopt plan B (evidence is Enterprise+; only the Xray VEX on Release Bundles appears)"; fi

# --- 2. Promotion as ci/promote.sh does it: copy by build, then status -------------------
# (build-promote --source-repo is refused by the trial: "Unable to find artifacts of build ...")
step2() {
  jf_require_flags "rt copy" --build --project --fail-no-op || return 1
  echo "generic $N" > "$tmp/check.txt"
  python3 - "$tmp" <<'PY' || return 1
import sys, zipfile, pathlib
d = pathlib.Path(sys.argv[1])
name = "pyapp_check-0.0.1"
with zipfile.ZipFile(d / f"{name}-py3-none-any.whl", "w") as z:
    z.writestr("pyapp_check/__init__.py", "")
    z.writestr(f"{name}.dist-info/METADATA", "Metadata-Version: 2.1\nName: pyapp-check\nVersion: 0.0.1\n")
    z.writestr(f"{name}.dist-info/WHEEL", "Wheel-Version: 1.0\nGenerator: check\nRoot-Is-Purelib: true\nTag: py3-none-any\n")
    z.writestr(f"{name}.dist-info/RECORD", "")
PY
  jf rt upload "$tmp/check.txt" "$P-generic-dev-local/check/$N/" --flat --build-name=$B --build-number="$N" --project="$P" || return 1
  jf rt upload "$tmp/pyapp_check-0.0.1-py3-none-any.whl" "$P-pypi-dev-local/check/$N/" --flat \
    --build-name=$B --build-number="$N" --project="$P" || return 1
  jf rt build-publish $B "$N" --project="$P" || return 1
  for t in generic pypi; do
    jf rt copy "$P-$t-dev-local/(*)" "$P-$t-qa-local/{1}" --build="$B/$N" --project="$P" --fail-no-op || return 1
  done
  jf rt curl -sS --fail -XPOST -H "Content-Type: application/json" \
    "/api/build/promote/$B/$N?project=$P" -d '{"status":"QA","comment":"check-trial"}' > /dev/null || return 1
  g=$(jf rt search "$P-generic-qa-local/check/$N/*" | jq -r '.[].path')
  w=$(jf rt search "$P-pypi-qa-local/check/$N/*" | jq -r '.[].path')
  [ "$g" = "$P-generic-qa-local/check/$N/check.txt" ] || { echo "generic QA has: $g"; return 1; }
  [ "$w" = "$P-pypi-qa-local/check/$N/pyapp_check-0.0.1-py3-none-any.whl" ] || { echo "pypi QA has: $w"; return 1; }
  st=$(jf rt curl -sS "/api/build/$B/$N?project=$P" | jq -r '[.buildInfo.statuses[]?.status] | join(",")')
  [[ ",$st," == *",QA,"* ]] || { echo "build status: '$st', expected QA"; return 1; }
}
if out=$(step2 2>&1); then record "2. promotion (copy by build + status)" PASS "each copy took only its repository; build status QA"
else record "2. promotion (copy by build + status)" FAIL "$(why "$out") -> adjust ci/promote.sh"; fi

# --- 3. Release Bundle v2 signed with pyapp-rb ---------------------------------------------
step3() {
  jf_require_flags "release-bundle-create" --spec --signing-key --project || return 1
  printf '{"files":[{"build":"%s/%s","project":"%s"}]}\n' "$B" "$N" "$P" > "$tmp/rb-spec.json"
  jf release-bundle-create $B "0.0.1-$N" --spec="$tmp/rb-spec.json" --signing-key=pyapp-rb --project="$P"
}
if out=$(step3 2>&1); then record "3. release-bundle-create" PASS "bundle $B 0.0.1-$N signed with pyapp-rb"
else record "3. release-bundle-create" FAIL "$(why "$out")"; fi

# --- 4. Build scan -------------------------------------------------------------------------
step4() {
  jf_require_flags "build-scan" --project --fail || return 1
  jf build-scan $B "$N" --project="$P" --fail=false
}
if out=$(step4 2>&1); then record "4. build-scan" PASS "scan finished"
else record "4. build-scan" FAIL "$(why "$out")"; fi

echo; echo "Results: $OUT"

# --- Cleanup, only with confirmation -------------------------------------------------------
cat <<MSG

Test data created:
  - build $B/$N (project $P)
  - $P-generic-dev-local/check/$N/, $P-generic-qa-local/check/$N/
  - $P-pypi-dev-local/check/$N/,    $P-pypi-qa-local/check/$N/
  - Release Bundle $B 0.0.1-$N (if step 3 passed)
MSG
read -r -p "Delete this test data now? [y/N] " del
if [ "$del" = "y" ]; then
  jf_require_flags "rt delete" --quiet
  jf_require_flags "rt build-discard" --max-builds --delete-artifacts --project
  for r in generic-dev generic-qa pypi-dev pypi-qa; do
    jf rt delete "$P-$r-local/check/$N/" --quiet || true
  done
  jf rt build-discard $B --max-builds=0 --delete-artifacts=false --project="$P" || true
  jf release-bundle-delete-local $B "0.0.1-$N" --quiet --project="$P" || true
  echo "Cleanup requested; check the platform UI."
fi
