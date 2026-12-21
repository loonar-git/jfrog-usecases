#!/usr/bin/env bash
# .devcontainer/on-create.sh — installs the toolchain once (it also runs in Codespaces prebuilds).
# The essential install is fatal on purpose; the extra tools are best-effort, so a flaky download
# does not put the Codespace in recovery mode.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

optional() { "$@" || echo "AVISO: falha na etapa opcional: $*" >&2; }

# DESIRED_VERSION pins Helm to the version the CI uses (azure/setup-helm, version v4.3.3).
DESIRED_VERSION=v4.3.3 bash scripts/install-prerequisites.sh --no-hooks

optional bash ci/install-scanners.sh "$HOME/.local/bin"
optional bash .devcontainer/install-k8s-tools.sh "$HOME/.local/bin"
