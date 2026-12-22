#!/usr/bin/env bash
# ci/promote.sh <build> <number> <qa|prod> — gate do Xray e promoção repositório a repositório
# Devolve a tag da imagem promovida (X.Y.Z-N): saída "tag" no GitHub Actions, para o ci/deploy.sh.
#
# O trial recusa a promoção de build com repositório de origem ("Unable to find artifacts of build
# ... from <project>-build-info repo", platform/check-trial.sh etapa 2), e uma promoção sem ele
# copiaria todos os artefatos do build para um único repositório de destino. Por isso a promoção é dividida:
#   1. imagem: jf rt docker-promote da tag, do repositório do estágio para o seguinte (cópia);
#   2. lock, relatórios, SBOM e wheel: jf rt cp filtrado pelo build, um par de repositórios por vez;
#   3. status do build (QA ou PROD): promoção de build sem repositório de destino, que só registra
#      o status no histórico de promoção.
# A cópia mantém as propriedades (build.name, build.number), então a próxima promoção acha os mesmos arquivos.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 3 ] || die "Uso: $0 <build> <número> <qa|prod>"
B="$1"; N="$2"; ALVO="$3"
[[ "$B" =~ ^(pyapp|pyapp-image-rebuild)$ ]] || die "build inválido: $B"
[[ "$N" =~ ^[0-9]+(-[0-9]+\.[0-9]+\.[0-9]+)?$ ]] || die "número de build inválido: $N"
case "$ALVO" in
  qa)   DE=dev; PARA=qa;   PYPI_DE=${P}-pypi-dev-local; PYPI_PARA=${P}-pypi-qa-local;      STATUS=QA ;;
  prod) DE=qa;  PARA=prod; PYPI_DE=${P}-pypi-qa-local;  PYPI_PARA=${P}-pypi-release-local; STATUS=PROD ;;
  *) die "destino inválido: $ALVO (use qa ou prod)" ;;
esac
jf_require_flags "rt docker-promote" --source-tag --target-tag --copy
jf_require_flags "rt copy" --build --project --fail-no-op
jf_require_flags "rt search" --build --project

jf_build_scan "$B" "$N"      # gate: para aqui se o watch reprovar o build

# Tag da imagem do build: a cópia em DEV nunca é movida, então sempre traz as propriedades do build
TAG=$(jf rt search --build="$B/$N" --project="$P" "${P}-docker-dev-local/pyapp/*/manifest.json" \
  | jq -r '.[].path' | sed -E 's|^[^/]+/pyapp/([^/]+)/manifest\.json$|\1|' | sort -u)
[ "$(wc -l <<<"$TAG")" -eq 1 ] && [[ "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] \
  || die "esperava uma única imagem em ${P}-docker-dev-local para $B/$N, mas encontrei: $TAG"

# 1. Imagem: o mesmo digest, copiado tag a tag (a tag nunca é reaproveitada, então nada é sobrescrito)
# Já está lá (nova execução após falha num passo seguinte): o Strict Tag Overwrite recusaria a cópia
if [ "$(jf rt search "${P}-docker-${PARA}-local/pyapp/${TAG}/manifest.json" | jq length)" -eq 1 ]; then
  echo "pyapp:$TAG já está em ${P}-docker-${PARA}-local"
else
  jf rt docker-promote pyapp "${P}-docker-${DE}-local" "${P}-docker-${PARA}-local" \
    --source-tag="$TAG" --target-tag="$TAG" --copy
fi

# 2. Arquivos do build, cada par de repositórios por vez (os placeholders mantêm o caminho completo).
# O build de rebuild não tem wheel: o PyPI só é copiado se o build tiver artefato lá.
pares=("${P}-generic-${DE}-local:${P}-generic-${PARA}-local")
if [ "$(jf rt search --build="$B/$N" --project="$P" "${PYPI_DE}/" | jq length)" -gt 0 ]; then
  pares+=("${PYPI_DE}:${PYPI_PARA}")
fi
# Uma nova execução pula o par já copiado: sobrescrever exige DELETE_OVERWRITE, que o ci-promote não tem.
for par in "${pares[@]}"; do
  de=$(jf rt search --build="$B/$N" --project="$P" "${par%%:*}/" | jq length)
  para=$(jf rt search --build="$B/$N" --project="$P" "${par#*:}/" | jq length)
  if [ "$para" -gt 0 ] && [ "$para" -eq "$de" ]; then
    echo "${par#*:} já contém todos os arquivos de $B/$N (total: $de)"
    continue
  fi
  jf rt copy "${par%%:*}/(*)" "${par#*:}/{1}" --build="$B/$N" --project="$P" --fail-no-op
done

# 3. Status do build (QA ou PROD) no histórico de promoção
jf_build_status "$B" "$N" "$STATUS" "pyapp:$TAG para $PARA" \
  || die "não foi possível registrar o status $STATUS no build $B/$N"

# Agora a imagem precisa estar no estágio de destino
[ "$(jf rt search "${P}-docker-${PARA}-local/pyapp/${TAG}/manifest.json" | jq length)" -eq 1 ] \
  || die "imagem pyapp:$TAG não encontrada em ${P}-docker-${PARA}-local após a promoção"
gh_output "tag=$TAG"
echo "Imagem promovida para ${PARA}: pyapp:$TAG"
