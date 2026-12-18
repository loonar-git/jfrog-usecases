#!/usr/bin/env bash
# .devcontainer/post-create.sh — environment report and manual next steps. Changes nothing.
# Logins, .env, push, terraform apply and any JFrog/GitHub change stay manual (see CLAUDE.md).
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

bash scripts/install-prerequisites.sh --check || echo "WARN: some prerequisites are missing; see the report above." >&2

for tool in kind kubectl gitleaks hadolint claude; do
  command -v "$tool" >/dev/null 2>&1 || echo "WARN: optional tool missing: $tool" >&2
done
[ -x .git/hooks/pre-commit ] || echo "WARN: git hook not installed; run: pre-commit install" >&2
[ -n "$(git config user.email)" ] || echo "WARN: git user.email is empty; run: git config user.email <you@example.com>" >&2

if [ "$(printf '%s' "${GITHUB_REPOSITORY:-}" | tr '[:upper:]' '[:lower:]')" = "loonar-git/jfrog-usecases" ]; then
  echo "WARN: this Codespace is on the upstream repository loonar-git/jfrog-usecases." >&2
  echo "      The demo changes main, tags, variables and environments: point origin to your own repository or fork" >&2
  echo "      before any push (see docs/demo.md)." >&2
fi

cat <<'EOF'

Next steps (manual by design; see CLAUDE.md and docs/preparar-maquina.md):
  1. cp config/env.example .env      # then fill in JF_URL, JF_HOST, JFROG_CLI_BUILD_PROJECT, JF_OIDC_PROVIDER, GH_REPO
  2. unset GITHUB_TOKEN              # in each terminal: the Codespaces token cannot push workflows or create repos
     gh auth login -h github.com -p https -w -s workflow && gh auth setup-git
  3. jf login                        # no browser? jf c add <id> --url="$JF_URL" --access-token-stdin --interactive=false
  4. set -a; source .env; set +a; docker login "$JF_HOST"
  5. Work on your own repository, never on loonar-git/jfrog-usecases (docs/demo.md)
  6. After editing src/, reinstall: .venv/bin/python -m pip install --no-deps --no-build-isolation .
  7. Back up platform/terraform/terraform.tfstate (or terraform destroy) before deleting this Codespace
  8. When done, delete this Codespace: tokens stay in ~/.config/gh, ~/.jfrog and ~/.docker/config.json
EOF
