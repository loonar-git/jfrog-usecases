#!/usr/bin/env bash
# ci/check-lock.sh — fails if a lock is out of date with pyproject.toml or the two locks disagree.
# Resolves through <project>-pypi when JF_HOST, JF_USER and JF_TOKEN are set.
# Without them, set ALLOW_PUBLIC_INDEX=1 to resolve from pypi.org (local use before phase 2).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# 1. Packages shared by both locks must have the same version
awk -F'==' 'NR == FNR { run[$1] = $2; next } ($1 in run) && run[$1] != $2 {
  printf "%s: %s (requirements.lock) != %s (requirements-dev.lock)\n", $1, run[$1], $2; bad = 1
} END { exit bad }' <(lock_pins requirements.lock) <(lock_pins requirements-dev.lock) >&2 \
  || die "requirements.lock e requirements-dev.lock fixam versões diferentes"

# 2. Recompile copies without --upgrade: they only change if pyproject.toml changed
if [ -n "${JF_HOST:-}" ] && [ -n "${JF_USER:-}" ] && [ -n "${JF_TOKEN:-}" ]; then
  PIP_INDEX_URL=$(pypi_index_url); export PIP_INDEX_URL
elif [ "${ALLOW_PUBLIC_INDEX:-}" = "1" ]; then
  echo "AVISO: resolvendo dependências pelo pypi.org (ALLOW_PUBLIC_INDEX=1)" >&2
else
  die "defina JF_HOST, JF_USER e JF_TOKEN (${P}-pypi) ou ALLOW_PUBLIC_INDEX=1"
fi

status=0
check() {  # check <lock> <compile function>
  local lock="$1" fn="$2"
  cp "$lock" "$tmp/$lock"
  "$fn" "$tmp/$lock"
  if ! diff <(grep -v '^#' "$lock") <(grep -v '^#' "$tmp/$lock") > "$tmp/$lock.diff"; then
    echo "$lock está desatualizado em relação ao pyproject.toml:" >&2
    cat "$tmp/$lock.diff" >&2
    status=1
  else
    echo "$lock: atualizado"
  fi
}
check requirements.lock compile_runtime_lock
check requirements-dev.lock compile_dev_lock
unset PIP_INDEX_URL
exit "$status"
