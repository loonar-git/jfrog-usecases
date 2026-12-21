#!/usr/bin/env bash
# .devcontainer/post-start.sh — waits for dockerd and creates the buildx builder that ci/build-image.sh
# needs (the registry cache requires the docker-container driver). Never fails: a missing builder
# must not put the Codespace in recovery mode.
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"

for _ in $(seq 1 30); do
  docker info >/dev/null 2>&1 && break
  sleep 2
done

if docker info >/dev/null 2>&1; then
  docker buildx inspect pyapp >/dev/null 2>&1 \
    || docker buildx create --name pyapp --driver docker-container --use >/dev/null \
    || echo "AVISO: não foi possível criar o builder 'pyapp' do buildx." >&2
else
  echo "AVISO: não foi possível acessar o dockerd. Execute 'bash .devcontainer/post-start.sh' novamente mais tarde." >&2
fi
exit 0
