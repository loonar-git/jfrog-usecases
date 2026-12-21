#!/usr/bin/env bash
# ci/install-scanners.sh <dir> — downloads gitleaks and hadolint, pinned by version and SHA-256.
set -euo pipefail
DIR="${1:?Uso: $0 <diretório>}"; mkdir -p "$DIR"
GITLEAKS_VERSION=8.30.1
GITLEAKS_SHA256=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
HADOLINT_VERSION=2.16.1
HADOLINT_SHA256=a61d39d96e6567f80066a978f37374116392ebae7024f1e09130eb1c96402244

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
gl="gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"
curl -fsSL -o "$tmp/$gl" "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/$gl"
echo "${GITLEAKS_SHA256}  $tmp/$gl" | sha256sum -c -
tar -xzf "$tmp/$gl" -C "$DIR" gitleaks

curl -fsSL -o "$tmp/hadolint" \
  "https://github.com/hadolint/hadolint/releases/download/v${HADOLINT_VERSION}/hadolint-linux-x86_64"
echo "${HADOLINT_SHA256}  $tmp/hadolint" | sha256sum -c -
install -m 0755 "$tmp/hadolint" "$DIR/hadolint"
