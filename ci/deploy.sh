#!/usr/bin/env bash
# ci/deploy.sh <qa|prod> <X.Y.Z-N> — faz o deploy da imagem pelo digest e roda os testes do ambiente.
# Com a tag anterior, volta a versão: a imagem continua no repositório do estágio e nada é refeito
# nem promovido de novo. Chamado pelo promote.yml (após a promoção) e pelo deploy.yml (manual e rollback).
# Precisa de JF_HOST, JF_USER, JF_TOKEN, CHART_VERSION (variável PYAPP_CHART_VERSION do GitHub),
# docker login no JF_HOST e kubectl apontando para o cluster.
# Destino da demo: kind criado dentro do job; o cluster só existe enquanto o job roda.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 2 ] || die "Uso: $0 <qa|prod> <X.Y.Z-N>"
ALVO="$1"; TAG="$2"
[[ "$ALVO" =~ ^(qa|prod)$ ]] || die "destino inválido: $ALVO (use qa ou prod)"
[[ "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] || die "tag de imagem inválida: $TAG (exemplo: 1.5.0-1)"
require_env JF_HOST JF_USER JF_TOKEN CHART_VERSION
[[ "$CHART_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "valor inválido para CHART_VERSION: $CHART_VERSION"
NS="pyapp-$ALVO"
REPO="$JF_HOST/${P}-docker-${ALVO}-local/pyapp"

# Só o que está no repositório do estágio, e sempre pelo digest; o deploy nunca usa a tag
DIGEST=$(docker buildx imagetools inspect "$REPO:$TAG" | awk '/^Digest:/ && !f {print $2; f=1}')
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || die "digest não encontrado para $REPO:$TAG"
echo "Implantando $REPO@$DIGEST ($TAG)"

tmp=$(mktemp -d)
cleanup() { rm -rf "$tmp"; [ -z "${PF:-}" ] || kill "$PF" 2>/dev/null || true; helm registry logout "$JF_HOST" > /dev/null 2>&1 || true; }
trap cleanup EXIT

# Pull secret montado em arquivo temporário, nunca na linha de comando
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
(
  umask 077
  auth=$(printf '%s:%s' "$JF_USER" "$JF_TOKEN" | base64 -w0)
  printf '{"auths":{"%s":{"auth":"%s"}}}' "$JF_HOST" "$auth" > "$tmp/config.json"
)
kubectl -n "$NS" create secret generic jfrog-pull --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson="$tmp/config.json" --dry-run=client -o yaml | kubectl apply -f -

printf '%s' "$JF_TOKEN" | helm registry login "$JF_HOST" --username "$JF_USER" --password-stdin
helm upgrade --install pyapp "oci://${JF_HOST}/${P}-helm-local/pyapp" --version "$CHART_VERSION" \
  --namespace "$NS" --wait --timeout 5m \
  --set image.repository="$REPO" --set image.digest="$DIGEST" \
  --set "imagePullSecrets[0].name=jfrog-pull"

# Testes do ambiente: health e versão da imagem pelo Service
kubectl -n "$NS" port-forward svc/pyapp 18080:80 > /dev/null 2>&1 & PF=$!
for _ in $(seq 30); do curl -fs -o /dev/null http://127.0.0.1:18080/health && break; sleep 1; done
curl -fsS http://127.0.0.1:18080/health
versao=$(curl -fsS http://127.0.0.1:18080/version)
echo "$versao"
[[ "$versao" == *"\"image\":\"$TAG\""* ]] || die "versão inesperada: $versao"
running=$(kubectl -n "$NS" get deploy pyapp -o jsonpath='{.spec.template.spec.containers[0].image}')
[ "$running" = "$REPO@$DIGEST" ] || die "o Deployment executa $running, mas a imagem esperada é $REPO@$DIGEST"
helm -n "$NS" history pyapp
echo "Imagem implantada em $ALVO: $REPO@$DIGEST ($TAG, chart $CHART_VERSION)"
