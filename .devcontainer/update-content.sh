#!/usr/bin/env bash
# .devcontainer/update-content.sh — configuração que depende do conteúdo: .venv a partir dos locks com
# hashes, hooks do pre-commit e providers do Terraform. Idempotente: roda nos prebuilds do Codespaces
# e quando o conteúdo é atualizado.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

optional() { "$@" || echo "AVISO: falha na etapa opcional: $*" >&2; }

# Mantém o venv só se ele já usa o Python 3.13.
if ! .venv/bin/python -c 'import sys; sys.exit(0 if sys.version_info[:2] == (3, 13) else 1)' 2>/dev/null; then
  rm -rf .venv
  python3.13 -m venv .venv
fi
.venv/bin/python -m pip install --require-hashes -r requirements-dev.lock
# Instalação não editável: o lock com hashes não tem "editables", então os testes importam a cópia instalada.
.venv/bin/python -m pip install --no-deps --no-build-isolation .

pre-commit install
optional pre-commit install-hooks
# readonly mantém intacto o .terraform.lock.hcl versionado.
optional terraform -chdir=platform/terraform init -backend=false -input=false -lockfile=readonly
