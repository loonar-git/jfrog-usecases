#!/usr/bin/env bash
# ci/rebuild.sh <app version> — gera a próxima imagem da versão se algum pacote mudou
# Roda com o código e os locks da tag v<versão> na working tree e os scripts da main.
# Precisa de JF_HOST, JF_USER, JF_TOKEN e docker login no JF_HOST.
# UPGRADE_PACKAGE é opcional (pacote indicado pelo gatilho).
# Saídas (GITHUB_OUTPUT): published=true|false, lock_changed=true|false.
# Atenção: com set -e, uma falha dentro de "a && b" não para o script; os passos usam if ou linhas separadas.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 1 ] || die "Uso: $0 <versão do app>"
[[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "versão inválida do app: $1"
require_env JF_HOST JF_USER JF_TOKEN
export APP_VERSION="$1" REBUILD_REASON=dependencias
REG="$JF_HOST"
if [ -n "${UPGRADE_PACKAGE:-}" ] && [[ ! "$UPGRADE_PACKAGE" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$ ]]; then
  die "nome de pacote inválido: $UPGRADE_PACKAGE"
fi
gh_output "published=false"
gh_output "lock_changed=false"

# 1. Imagem mais recente desta versão do app em qualquer estágio; a nova recebe N+1
revs() {
  local r
  for r in dev qa prod; do
    jf rt search "${P}-docker-$r-local/pyapp/${APP_VERSION}-*/manifest.json" | jq -r '.[].path'
  done | sed -E 's|^([^/]+)/pyapp/[^/]+-([0-9]+)/manifest\.json$|\2 \1|' | sort -n
}
N=""; REPO=""
read -r N REPO < <(revs | tail -1) || true
[ -n "$N" ] || die "nenhuma imagem publicada para a versão ${APP_VERSION}"
REF="$REG/$REPO/pyapp:${APP_VERSION}-${N}"
export IMAGE_REV=$((N + 1))
CAND="$REG/${P}-docker-dev-local/pyapp:${APP_VERSION}-${IMAGE_REV}"
echo "Imagem de referência: $REF  Imagem candidata: $CAND"

# 2. O mesmo wheel do lançamento, vindo do repositório de release (sem publicar de novo)
rm -rf dist && mkdir dist
jf rt download "${P}-pypi-release-local/pyapp/${APP_VERSION}/*.whl" dist/ --flat
compgen -G "dist/pyapp-${APP_VERSION}-py3-none-any.whl" > /dev/null \
  || die "wheel pyapp-${APP_VERSION} não encontrado em ${P}-pypi-release-local"

# 3. Lock refeito pelo Artifactory, dentro das faixas do pyproject.toml
before=$(sha256sum requirements.lock requirements-dev.lock)
upg=(--upgrade)
if [ -n "${UPGRADE_PACKAGE:-}" ]; then upg=(--upgrade-package "$UPGRADE_PACKAGE"); fi
PIP_INDEX_URL=$(pypi_index_url); export PIP_INDEX_URL
compile_runtime_lock requirements.lock "${upg[@]}"
compile_dev_lock requirements-dev.lock "${upg[@]}"
lock_changed=false
if [ "$(sha256sum requirements.lock requirements-dev.lock)" != "$before" ]; then
  lock_changed=true
  # O lock mudou: os testes do app rodam com as versões novas antes da imagem
  pip install -q --require-hashes -r requirements-dev.lock
  pip install -q --no-deps --force-reinstall dist/*.whl
  pytest -q
fi
unset PIP_INDEX_URL
gh_output "lock_changed=$lock_changed"

# 4. Candidata com a base atual e apt upgrade pelo remote do Debian
./ci/build-image.sh "$CAND"

# 5. Algum pacote mudou? Compara Debian, Python e bibliotecas dentro das duas imagens
# A imagem não tem pip: a lista do Python vem do importlib.metadata
PY_LIST='import importlib.metadata as m, platform
print("Python", platform.python_version())
for d in m.distributions(): print(f"{d.name}=={d.version}")'
pacotes() {
  {
    docker run --rm --entrypoint dpkg-query "$1" -W -f='${Package}=${Version}\n'
    docker run --rm --entrypoint python "$1" -c "$PY_LIST"
  } | sort
}
# Listas e diff na working tree (ignorados pelo Git), com os nomes da especificação (anexo D)
docker pull -q "$REF" > /dev/null
pacotes "$REF" > pacotes-ref.txt
pacotes "$CAND" > pacotes-cand.txt
if diff pacotes-ref.txt pacotes-cand.txt > mudancas.txt; then
  echo "Nenhum pacote mudou em relação a ${APP_VERSION}-${N}. Não será gerada uma nova versão."
  exit 0
fi
cat mudancas.txt

# 6. Teste de fumaça: health e versão da imagem
docker run -d --name pyapp-smoke -p 8080:8080 "$CAND" > /dev/null
trap 'docker rm -f pyapp-smoke > /dev/null 2>&1 || true' EXIT
for _ in $(seq 30); do
  if curl -fsS -o /dev/null http://127.0.0.1:8080/health; then break; fi
  sleep 1
done
versao=$(curl -fsS http://127.0.0.1:8080/version)
[[ "$versao" == *"\"image\":\"${APP_VERSION}-${IMAGE_REV}\""* ]] || die "versão inesperada: $versao"

# 7. Policies, push e propriedades, como no lançamento; lock e mudanças para o Generic
./ci/publish-image.sh "$CAND"
D="${P}-generic-dev-local/pyapp/${APP_VERSION}/${IMAGE_REV}"
jf rt upload requirements.lock "$D/"
jf rt upload mudancas.txt "$D/"

# Passa a versão publicada aos próximos passos do workflow (finalize-build e promoção)
gh_env "APP_VERSION=$APP_VERSION"
gh_env "IMAGE_REV=$IMAGE_REV"
gh_output "published=true"
