#!/usr/bin/env bash
# .devcontainer/update-content.sh — content-dependent setup: .venv from the hashed locks, pre-commit
# hooks and Terraform providers. Idempotent: runs in Codespaces prebuilds and when content is updated.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

optional() { "$@" || echo "AVISO: falha na etapa opcional: $*" >&2; }

# Keep the venv only if it already runs Python 3.13.
if ! .venv/bin/python -c 'import sys; sys.exit(0 if sys.version_info[:2] == (3, 13) else 1)' 2>/dev/null; then
  rm -rf .venv
  python3.13 -m venv .venv
fi
.venv/bin/python -m pip install --require-hashes -r requirements-dev.lock
# Not editable: the hashed lock has no "editables", so tests import the installed copy.
.venv/bin/python -m pip install --no-deps --no-build-isolation .

pre-commit install
optional pre-commit install-hooks
# readonly keeps the versioned .terraform.lock.hcl untouched.
optional terraform -chdir=platform/terraform init -backend=false -input=false -lockfile=readonly
