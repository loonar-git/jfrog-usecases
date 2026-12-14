#!/usr/bin/env bash
# ci/lib.sh — shared functions for the CI scripts. Usage: source "$(dirname "$0")/lib.sh"
# Never print credentials. Functions that build URLs with tokens return them on stdout
# only to be captured into variables or secret files.

die() { echo "error: $*" >&2; exit 1; }

require_env() {
  local v
  for v in "$@"; do
    [ -n "${!v:-}" ] || die "missing environment variable: $v"
  done
}

# pyapp-pypi URL with user and token percent-encoded (the OIDC user may contain "@").
# Reads JF_USER, JF_TOKEN and JF_HOST. Never print the result to a log or save it in a versioned file.
pypi_index_url() {
  python3 -c 'import os
from urllib.parse import quote
q = lambda k: quote(os.environ[k], safe="")
print("https://%s:%s@%s/artifactory/api/pypi/pyapp-pypi/simple" % (q("JF_USER"), q("JF_TOKEN"), os.environ["JF_HOST"]))'
}

# Lock commands: the single source of truth for flags used by developers, CI and rebuild.
# --no-emit-index-url keeps the index URL (and its token) out of the lock.
# --allow-unsafe pins pip/setuptools, required by pip-tools when installing with --require-hashes.
LOCK_FLAGS=(--quiet --strip-extras --allow-unsafe --generate-hashes --no-emit-index-url)

compile_runtime_lock() {  # compile_runtime_lock <output> [extra pip-compile args]
  local out="$1"; shift
  pip-compile "${LOCK_FLAGS[@]}" "$@" -o "$out" pyproject.toml
}

compile_dev_lock() {      # compile_dev_lock <output> [extra pip-compile args]
  local out="$1"; shift
  pip-compile "${LOCK_FLAGS[@]}" --extra dev "$@" -o "$out" pyproject.toml
}

# "name==version" lines of a lock, lowercased, sorted.
lock_pins() {
  grep -E '^[A-Za-z0-9][A-Za-z0-9._-]*==' "$1" | sed -E 's/ .*$//' | tr '[:upper:]' '[:lower:]' | sort -u
}

# Fails if "jf <command> --help" does not list every flag. Guards against flag drift
# between JFrog CLI versions: jf_require_flags "rt build-promote" --source-repo --status
jf_require_flags() {
  local cmd="$1" help f; shift
  # shellcheck disable=SC2086
  help=$(jf $cmd --help 2>&1) || die "jf $cmd --help failed"
  for f in "$@"; do
    grep -q -- "$f" <<<"$help" || die "jf $cmd has no flag $f (check jf $cmd --help)"
  done
}

# Writes to GITHUB_OUTPUT / GITHUB_ENV only inside GitHub Actions.
gh_output() { if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >> "$GITHUB_OUTPUT"; fi; }
gh_env()    { if [ -n "${GITHUB_ENV:-}" ]; then echo "$1" >> "$GITHUB_ENV"; fi; }
