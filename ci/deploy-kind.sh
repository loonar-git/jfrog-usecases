#!/usr/bin/env bash
# ci/deploy-kind.sh <qa|prod> <X.Y.Z-N> — deploys the image by digest to the kind cluster of the job
# and runs the environment tests. Needs JF_HOST, JF_USER, JF_TOKEN, docker login to JF_HOST and kubectl.
# The cluster lives only during the job (destination chosen for the demo: kind inside the job).
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=ci/lib.sh
source ci/lib.sh
[ $# -eq 2 ] || die "usage: $0 <qa|prod> <X.Y.Z-N>"
ALVO="$1"; TAG="$2"
[[ "$ALVO" =~ ^(qa|prod)$ ]] || die "invalid target: $ALVO"
[[ "$TAG" =~ ^([0-9]+\.[0-9]+\.[0-9]+)-[0-9]+$ ]] || die "invalid image tag: $TAG"
APP_VERSION="${BASH_REMATCH[1]}"
require_env JF_HOST JF_USER JF_TOKEN
NS="pyapp-$ALVO"
REPO="$JF_HOST/pyapp-docker-${ALVO}-local/pyapp"

# Digest approved in the promotion; the deploy never uses the tag
DIGEST=$(docker buildx imagetools inspect "$REPO:$TAG" | awk '/^Digest:/{print $2; exit}')
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || die "digest not found for $REPO:$TAG"
echo "Deploying $REPO@$DIGEST ($TAG)"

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
helm upgrade --install pyapp "oci://${JF_HOST}/pyapp-helm-local/pyapp" --version "$APP_VERSION" \
  --namespace "$NS" --wait --timeout 5m \
  --set image.repository="$REPO" --set image.digest="$DIGEST" \
  --set "imagePullSecrets[0].name=jfrog-pull"

# Environment tests: health and image version through the Service
kubectl -n "$NS" port-forward svc/pyapp 18080:80 > /dev/null 2>&1 & PF=$!
for _ in $(seq 30); do curl -fsS -o /dev/null http://127.0.0.1:18080/health && break; sleep 1; done
curl -fsS http://127.0.0.1:18080/health
versao=$(curl -fsS http://127.0.0.1:18080/version)
echo "$versao"
[[ "$versao" == *"\"image\":\"$TAG\""* ]] || die "unexpected version: $versao"
running=$(kubectl -n "$NS" get deploy pyapp -o jsonpath='{.spec.template.spec.containers[0].image}')
[ "$running" = "$REPO@$DIGEST" ] || die "deployment runs $running, expected $REPO@$DIGEST"
helm -n "$NS" history pyapp
