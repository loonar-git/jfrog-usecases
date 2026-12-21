#!/usr/bin/env bash
# .devcontainer/install-k8s-tools.sh <dir> — downloads kind and kubectl, pinned by version and SHA-256.
# The versions are the defaults of helm/kind-action v1.15.2, which the CI uses to create its kind cluster.
set -euo pipefail
DIR="${1:?Uso: $0 <diretório>}"; mkdir -p "$DIR"
KIND_VERSION=0.33.0
KIND_SHA256=aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d
KUBECTL_VERSION=1.37.1
KUBECTL_SHA256=65691ff77eb6fa44c908b77a1082c9f092c3b9733b5cefabec0d1104890e21a8

case "$(uname -m)" in
  x86_64 | amd64) ;;
  *) echo "Apenas linux/amd64 é compatível. Arquitetura detectada: $(uname -m)" >&2; exit 1 ;;
esac

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

if [[ "$("$DIR/kind" version 2>/dev/null || true)" == "kind v${KIND_VERSION} "* ]]; then
  echo "kind v${KIND_VERSION} já está instalado."
else
  curl -fsSL -o "$tmp/kind" "https://kind.sigs.k8s.io/dl/v${KIND_VERSION}/kind-linux-amd64"
  echo "${KIND_SHA256}  $tmp/kind" | sha256sum -c -
  install -m 0755 "$tmp/kind" "$DIR/kind"
  echo "kind v${KIND_VERSION} instalado."
fi

if [[ "$("$DIR/kubectl" version --client 2>/dev/null || true)" == *"Client Version: v${KUBECTL_VERSION}"* ]]; then
  echo "kubectl v${KUBECTL_VERSION} já está instalado."
else
  curl -fsSL -o "$tmp/kubectl" "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/amd64/kubectl"
  echo "${KUBECTL_SHA256}  $tmp/kubectl" | sha256sum -c -
  install -m 0755 "$tmp/kubectl" "$DIR/kubectl"
  echo "kubectl v${KUBECTL_VERSION} instalado."
fi
