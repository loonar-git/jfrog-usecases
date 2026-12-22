#!/usr/bin/env bash
# ci/lib.sh — funções comuns aos scripts de CI. Uso: source "$(dirname "$0")/lib.sh"
# Nunca imprima credenciais. Funções que montam URLs com token as devolvem no stdout
# só para serem capturadas em variáveis ou arquivos de secret.

die() { echo "erro: $*" >&2; exit 1; }

# Projeto JFrog deste fork. Toda chave de repositório começa com ele (<project>-docker-dev-local).
# Vem de JFROG_CLI_BUILD_PROJECT: a variável PYAPP_PROJECT do GitHub no CI, o .env localmente.
# Um projeto por participante isola repositórios, builds e policies numa instância compartilhada.
P="${JFROG_CLI_BUILD_PROJECT:-pyapp}"
[[ "$P" =~ ^[a-z][a-z0-9]{1,31}$ ]] || die "chave de projeto JFrog inválida: $P (use de 2 a 32 letras minúsculas ou dígitos, começando por uma letra)"
export JFROG_CLI_BUILD_PROJECT="$P"

require_env() {
  local v
  for v in "$@"; do
    [ -n "${!v:-}" ] || die "variável de ambiente não definida: $v"
  done
}

# URL do <project>-pypi com usuário e token em percent-encoding (o usuário OIDC pode conter "@").
# Lê JF_USER, JF_TOKEN e JF_HOST. Nunca imprima o resultado em log nem o grave em arquivo versionado.
pypi_index_url() {
  python3 -c 'import os
from urllib.parse import quote
q = lambda k: quote(os.environ[k], safe="")
print("https://%s:%s@%s/artifactory/api/pypi/%s-pypi/simple" % (q("JF_USER"), q("JF_TOKEN"), os.environ["JF_HOST"], os.environ["JFROG_CLI_BUILD_PROJECT"]))'
}

# Comandos de lock: fonte única das flags usadas por desenvolvedores, CI e rebuild.
# --no-emit-index-url mantém a URL do índice (e o token dela) fora do lock.
# --allow-unsafe fixa pip/setuptools, exigência do pip-tools ao instalar com --require-hashes.
LOCK_FLAGS=(--quiet --strip-extras --allow-unsafe --generate-hashes --no-emit-index-url)

compile_runtime_lock() {  # compile_runtime_lock <saída> [argumentos extras do pip-compile]
  local out="$1"; shift
  pip-compile "${LOCK_FLAGS[@]}" "$@" -o "$out" pyproject.toml
}

compile_dev_lock() {      # compile_dev_lock <saída> [argumentos extras do pip-compile]
  local out="$1"; shift
  pip-compile "${LOCK_FLAGS[@]}" --extra dev "$@" -o "$out" pyproject.toml
}

# Linhas "nome==versão" de um lock, em minúsculas e ordenadas.
lock_pins() {
  grep -E '^[A-Za-z0-9][A-Za-z0-9._-]*==' "$1" | sed -E 's/ .*$//' | tr '[:upper:]' '[:lower:]' | sort -u
}

# Falha se "jf <comando> --help" não listar todas as flags. Protege contra mudança de flags
# entre versões da JFrog CLI: jf_require_flags "rt build-promote" --source-repo --status
jf_require_flags() {
  local cmd="$1" help f; shift
  # shellcheck disable=SC2086
  help=$(jf $cmd --help 2>&1) || die "falha ao executar jf $cmd --help"
  for f in "$@"; do
    grep -q -- "$f" <<<"$help" || die "jf $cmd não aceita a opção $f (consulte jf $cmd --help)"
  done
}

# Grava em GITHUB_OUTPUT / GITHUB_ENV só dentro do GitHub Actions.
# Operações de build que um token só com papéis de projeto não consegue fazer: jf build-scan e o
# status do build (403 nos dois, testado em 15/12/2026). No GitHub Actions, uma segunda troca OIDC pede
# o mapeamento global <project>-build-scan, cujo token traz o grupo <project>-ci-build-scan (READ,
# ANNOTATE, WRITE e SCAN nos builds do projeto; platform/terraform/oidc.tf). Fora do Actions, os
# helpers usam o servidor configurado.

# Define BUILD_OPS_TOKEN (sem export) e o mascara. Chame direto, não dentro de $( ).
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

# jf_build_scan <build> <número> [flags extras]
jf_build_scan() {
  local b="$1" n="$2"; shift 2
  if [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
    jf build-scan "$b" "$n" --project="$P" "$@"
    return
  fi
  build_ops_token
  jf build-scan "$b" "$n" --project="$P" --url="${JF_URL%/}" --access-token="$BUILD_OPS_TOKEN" "$@"
}

# jf_build_status <build> <número> <status> <comentário>: registra o status no histórico de
# promoção, sem repositório de destino (nada é copiado nem movido).
jf_build_status() {
  local path body
  path="/api/build/promote/$1/$2?project=$P"
  body=$(jq -nc --arg s "$3" --arg c "$4" '{status: $s, comment: $c}')
  if [ -z "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]; then
    # (jf rt curl não repassa o stdin ao curl: o corpo vai na linha)
    jf rt curl -sS --fail -XPOST -H "Content-Type: application/json" "$path" -d "$body" > /dev/null
    return
  fi
  build_ops_token
  curl -fsS -XPOST -H "Authorization: Bearer $BUILD_OPS_TOKEN" -H "Content-Type: application/json" \
    "${JF_URL%/}/artifactory$path" -d "$body" > /dev/null
}

gh_output() { if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$1" >> "$GITHUB_OUTPUT"; fi; }
gh_env()    { if [ -n "${GITHUB_ENV:-}" ]; then echo "$1" >> "$GITHUB_ENV"; fi; }
