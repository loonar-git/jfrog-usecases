#!/usr/bin/env bash
# ci/rebuild.sh <app version> — builds the next image of the version if any package changed
# Runs with the code and locks of tag v<version> in the working tree and the scripts of main.
# Needs JF_HOST, JF_USER and JF_TOKEN and docker login to JF_HOST.
# UPGRADE_PACKAGE is optional (package named by the trigger).
# Outputs (GITHUB_OUTPUT): published=true|false, lock_changed=true|false.
# Note: with set -e, a failure inside "a && b" does not stop the script; steps use if or separate lines.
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

# 1. Latest image of this app version in any stage; the new one gets N+1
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

# 2. Same wheel as the release, from the release repository (no republication)
rm -rf dist && mkdir dist
jf rt download "${P}-pypi-release-local/pyapp/${APP_VERSION}/*.whl" dist/ --flat
compgen -G "dist/pyapp-${APP_VERSION}-py3-none-any.whl" > /dev/null \
  || die "wheel pyapp-${APP_VERSION} não encontrado em ${P}-pypi-release-local"

# 3. Lock rebuilt through Artifactory, within the ranges of pyproject.toml
before=$(sha256sum requirements.lock requirements-dev.lock)
upg=(--upgrade)
if [ -n "${UPGRADE_PACKAGE:-}" ]; then upg=(--upgrade-package "$UPGRADE_PACKAGE"); fi
PIP_INDEX_URL=$(pypi_index_url); export PIP_INDEX_URL
compile_runtime_lock requirements.lock "${upg[@]}"
compile_dev_lock requirements-dev.lock "${upg[@]}"
lock_changed=false
if [ "$(sha256sum requirements.lock requirements-dev.lock)" != "$before" ]; then
  lock_changed=true
  # The lock changed: the app tests run against the new versions before the image
  pip install -q --require-hashes -r requirements-dev.lock
  pip install -q --no-deps --force-reinstall dist/*.whl
  pytest -q
fi
unset PIP_INDEX_URL
gh_output "lock_changed=$lock_changed"

# 4. Candidate with the current base and apt upgrade through the Debian remote
./ci/build-image.sh "$CAND"

# 5. Did any package change? Compares Debian, Python and libraries inside both images
# The image has no pip: the Python list comes from importlib.metadata
PY_LIST='import importlib.metadata as m, platform
print("Python", platform.python_version())
for d in m.distributions(): print(f"{d.name}=={d.version}")'
pacotes() {
  {
    docker run --rm --entrypoint dpkg-query "$1" -W -f='${Package}=${Version}\n'
    docker run --rm --entrypoint python "$1" -c "$PY_LIST"
  } | sort
}
# Lists and diff in the working tree (git-ignored), with the names of the spec (annex D)
docker pull -q "$REF" > /dev/null
pacotes "$REF" > pacotes-ref.txt
pacotes "$CAND" > pacotes-cand.txt
if diff pacotes-ref.txt pacotes-cand.txt > mudancas.txt; then
  echo "Nenhum pacote mudou em relação a ${APP_VERSION}-${N}. Não será gerada uma nova versão."
  exit 0
fi
cat mudancas.txt

# 6. Smoke test: health and image version
docker run -d --name pyapp-smoke -p 8080:8080 "$CAND" > /dev/null
trap 'docker rm -f pyapp-smoke > /dev/null 2>&1 || true' EXIT
for _ in $(seq 30); do
  if curl -fsS -o /dev/null http://127.0.0.1:8080/health; then break; fi
  sleep 1
done
versao=$(curl -fsS http://127.0.0.1:8080/version)
[[ "$versao" == *"\"image\":\"${APP_VERSION}-${IMAGE_REV}\""* ]] || die "versão inesperada: $versao"

# 7. Policies, push and properties, as in the release; lock and changes to Generic
./ci/publish-image.sh "$CAND"
D="${P}-generic-dev-local/pyapp/${APP_VERSION}/${IMAGE_REV}"
jf rt upload requirements.lock "$D/"
jf rt upload mudancas.txt "$D/"

# Passes the published version to the next workflow steps (finalize-build and promotion)
gh_env "APP_VERSION=$APP_VERSION"
gh_env "IMAGE_REV=$IMAGE_REV"
gh_output "published=true"
