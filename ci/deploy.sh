#!/usr/bin/env bash
# ci/deploy.sh <qa|prod> <X.Y.Z-N> — deploys the image by digest and runs the environment tests.
# With the previous tag, it rolls back: the image is still in the stage repository, nothing is rebuilt
# or promoted again. Called by promote.yml (after the promotion) and deploy.yml (manual and rollback).
# Needs JF_HOST, JF_USER, JF_TOKEN, CHART_VERSION (GitHub variable PYAPP_CHART_VERSION),
# docker login to JF_HOST and kubectl pointing to the cluster.
# Demo destination: kind created inside the job, so the cluster lives only during the job.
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

# Only what is in the stage repository, and always by digest; the deploy never uses the tag
DIGEST=$(docker buildx imagetools inspect "$REPO:$TAG" | awk '/^Digest:/ && !f {print $2; f=1}')
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || die "digest não encontrado para $REPO:$TAG"
echo "Implantando $REPO@$DIGEST ($TAG)"

tmp=$(mktemp -d)
cleanup() { rm -rf "$tmp"; [ -z "${PF:-}" ] || kill "$PF" 2>/dev/null || true; helm registry logout "$JF_HOST" > /dev/null 2>&1 || true; }
trap cleanup EXIT

# Pull secret built in a temporary file, never on the command line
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

# Environment tests: health and image version through the Service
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
