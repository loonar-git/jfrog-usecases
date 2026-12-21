#!/usr/bin/env bash
# ci/lib.sh — shared functions for the CI scripts. Usage: source "$(dirname "$0")/lib.sh"
# Never print credentials. Functions that build URLs with tokens return them on stdout
# only to be captured into variables or secret files.

die() { echo "erro: $*" >&2; exit 1; }

# JFrog project of this fork. Every repository key starts with it (<project>-docker-dev-local).
# Set by JFROG_CLI_BUILD_PROJECT: the GitHub variable PYAPP_PROJECT in CI, the .env locally.
# One project per participant isolates repositories, builds and policies in a shared instance.
P="${JFROG_CLI_BUILD_PROJECT:-pyapp}"
[[ "$P" =~ ^[a-z][a-z0-9]{1,31}$ ]] || die "chave de projeto JFrog inválida: $P (use de 2 a 32 letras minúsculas ou dígitos, começando por uma letra)"
export JFROG_CLI_BUILD_PROJECT="$P"

require_env() {
  local v
  for v in "$@"; do
    [ -n "${!v:-}" ] || die "variável de ambiente não definida: $v"
  done
}

# <project>-pypi URL with user and token percent-encoded (the OIDC user may contain "@").
# Reads JF_USER, JF_TOKEN and JF_HOST. Never print the result to a log or save it in a versioned file.
pypi_index_url() {
  python3 -c 'import os
from urllib.parse import quote
q = lambda k: quote(os.environ[k], safe="")
print("https://%s:%s@%s/artifactory/api/pypi/%s-pypi/simple" % (q("JF_USER"), q("JF_TOKEN"), os.environ["JF_HOST"], os.environ["JFROG_CLI_BUILD_PROJECT"]))'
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
  help=$(jf $cmd --help 2>&1) || die "falha ao executar jf $cmd --help"
  for f in "$@"; do
    grep -q -- "$f" <<<"$help" || die "jf $cmd não aceita a opção $f (consulte jf $cmd --help)"
  done
}

# Writes to GITHUB_OUTPUT / GITHUB_ENV only inside GitHub Actions.
# Build operations that a token with only project roles cannot do: jf build-scan and the build
# status (403 on both, tested on 2026-12-15). In GitHub Actions a second OIDC exchange asks for
# the global mapping <project>-build-scan, whose token carries the group <project>-ci-build-scan (READ,
# ANNOTATE, WRITE and SCAN on the project builds; platform/terraform/oidc.tf). Outside Actions the
# helpers use the configured server.

# Sets BUILD_OPS_TOKEN (not exported) and masks it. Call it directly, not inside $( ).
build_ops_token() {
  require_env ACTIONS_ID_TOKEN_REQUEST_URL ACTIONS_ID_TOKEN_REQUEST_TOKEN JF_URL JF_OIDC_PROVIDER
  local id body
  id=$(curl -fsS -H "Authorization: bearer ${ACTIONS_ID_TOKEN_REQUEST_TOKEN}" "${ACTIONS_ID_TOKEN_REQUEST_URL}" \
    | jq -r '.value // empty') || die "não foi possível obter o token OIDC do GitHub"
  [ -n "$id" ] || die "o GitHub retornou um token OIDC vazio"
  echo "::add-mask::$id"
  body=$(jq -n --arg t "$id" --arg p "$JF_OIDC_PROVIDER" --arg m "${P}-build-scan" '{
    grant_type: "urn:ietf:params:oauth:grant-type:token-exchange",
    subject_token_type: "urn:ietf:params:oauth:token-type:id_token",
    subject_token: $t, provider_name: $p, identity_mapping_name: $m}')
  BUILD_OPS_TOKEN=$(curl -fsS -XPOST -H "Content-Type: application/json" \
    "${JF_URL%/}/access/api/v1/oidc/token" -d "$body" | jq -r '.access_token // empty') \
    || die "falha na troca do token OIDC para as operações de build"
  [ -n "$BUILD_OPS_TOKEN" ] || die "a troca do token OIDC para as operações de build retornou um token vazio"
  echo "::add-mask::$BUILD_OPS_TOKEN"
}

# jf_build_scan <build> <number> [extra flags]
jf_build_scan() {
  local b="$1" n="$2"; shift 2
  if [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
    jf build-scan "$b" "$n" --project="$P" "$@"
    return
  fi
  build_ops_token
  jf build-scan "$b" "$n" --project="$P" --url="${JF_URL%/}" --access-token="$BUILD_OPS_TOKEN" "$@"
}

# jf_build_status <build> <number> <status> <comment>: records the status in the promotion
# history, with no target repository (nothing is copied or moved).
jf_build_status() {
  local path body
  path="/api/build/promote/$1/$2?project=$P"
  body=$(jq -nc --arg s "$3" --arg c "$4" '{status: $s, comment: $c}')
  if [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
    # (jf rt curl does not pass stdin to curl: the body goes inline)
    jf rt curl -sS --fail -XPOST -H "Content-Type: application/json" "$path" -d "$body" > /dev/null
    return
  fi
  build_ops_token
  curl -fsS -XPOST -H "Authorization: Bearer $BUILD_OPS_TOKEN" -H "Content-Type: application/json" \
    "${JF_URL%/}/artifactory$path" -d "$body" > /dev/null
}

gh_output() { if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >> "$GITHUB_OUTPUT"; fi; }
gh_env()    { if [ -n "${GITHUB_ENV:-}" ]; then echo "$1" >> "$GITHUB_ENV"; fi; }
