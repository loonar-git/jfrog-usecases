#!/usr/bin/env bash
# .devcontainer/post-create.sh — relatório do ambiente e próximos passos manuais. Não altera nada.
# Logins, .env, push, terraform apply e qualquer alteração na JFrog/GitHub continuam manuais (veja CLAUDE.md).
set -uo pipefail
export PATH="$HOME/.local/bin:$PATH"
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

bash scripts/install-prerequisites.sh --check || echo "AVISO: faltam alguns pré-requisitos; veja o relatório acima." >&2

for tool in kind kubectl gitleaks hadolint claude; do
  command -v "$tool" >/dev/null 2>&1 || echo "AVISO: ferramenta opcional ausente: $tool" >&2
done
[ -x .git/hooks/pre-commit ] || echo "AVISO: hook do Git não instalado; execute: pre-commit install" >&2
[ -n "$(git config user.email)" ] || echo "AVISO: git user.email está vazio; execute: git config user.email <you@example.com>" >&2

if [ "$(printf '%s' "${GITHUB_REPOSITORY:-}" | tr '[:upper:]' '[:lower:]')" = "loonar-git/jfrog-usecases" ]; then
  echo "AVISO: este Codespace está no repositório original loonar-git/jfrog-usecases." >&2
  echo "       A demonstração altera a branch main, tags, variáveis e ambientes: aponte o origin para seu próprio repositório ou fork" >&2
  echo "       antes de fazer push (veja docs/demo.md)." >&2
fi

cat <<'EOF'

Próximos passos (manuais por definição; veja CLAUDE.md e docs/preparar-maquina.md):
  1. cp config/env.example .env      # depois preencha JF_URL, JF_HOST, JFROG_CLI_BUILD_PROJECT, JF_OIDC_PROVIDER, GH_REPO
  2. unset GITHUB_TOKEN              # em cada terminal: o token do Codespaces não pode enviar workflows nem criar repositórios
     gh auth login -h github.com -p https -w -s workflow && gh auth setup-git
  3. jf login                        # sem navegador? jf c add <id> --url="$JF_URL" --access-token-stdin --interactive=false
  4. set -a; source .env; set +a; docker login "$JF_HOST"
  5. Trabalhe no seu próprio repositório, nunca em loonar-git/jfrog-usecases (docs/demo.md)
  6. Depois de editar src/, reinstale: .venv/bin/python -m pip install --no-deps --no-build-isolation .
  7. Faça backup de platform/terraform/terraform.tfstate (ou execute terraform destroy) antes de excluir este Codespace
  8. Ao terminar, exclua este Codespace: os tokens permanecem em ~/.config/gh, ~/.jfrog e ~/.docker/config.json
EOF
