#!/usr/bin/env bash
# .devcontainer/on-create.sh — instala as ferramentas uma vez (também roda nos prebuilds do Codespaces).
# A instalação essencial interrompe o script de propósito se falhar. As ferramentas extras são opcionais:
# assim, um download instável não deixa o Codespace em modo de recuperação.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

optional() { "$@" || echo "AVISO: falha na etapa opcional: $*" >&2; }

# DESIRED_VERSION fixa o Helm na versão que o CI usa (azure/setup-helm, versão v4.3.3).
DESIRED_VERSION=v4.3.3 bash scripts/install-prerequisites.sh --no-hooks

optional bash ci/install-scanners.sh "$HOME/.local/bin"
optional bash .devcontainer/install-k8s-tools.sh "$HOME/.local/bin"
