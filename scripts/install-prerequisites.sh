#!/usr/bin/env bash
# scripts/install-prerequisites.sh — instala as ferramentas de desenvolvimento do projeto.
# Para Ubuntu ou Debian, nativo ou no WSL. Pula as ferramentas já instaladas.
#
# Uso:
#   scripts/install-prerequisites.sh            # instala o que falta
#   scripts/install-prerequisites.sh --check    # só verifica o que falta
#   scripts/install-prerequisites.sh --no-hooks # não executa "pre-commit install"
#
# Fontes (só instaladores oficiais):
#   uv           https://astral.sh/uv/install.sh
#   Python 3.13  uv python install
#   pre-commit   uv tool install
#   Terraform    repositório apt da HashiCorp
#   gh           repositório apt da GitHub CLI
#   JFrog CLI    https://install-cli.jfrog.io (confere o checksum do binário)
#   Helm         https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 (confere o checksum)
#   Docker       não é instalado aqui: Docker Desktop (WSL) ou documentação do Docker Engine
set -euo pipefail

CHECK_ONLY=false
INSTALL_HOOKS=true
for arg in "$@"; do
  case "$arg" in
    --check) CHECK_ONLY=true ;;
    --no-hooks) INSTALL_HOOKS=false ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "Opção desconhecida: $arg" >&2; exit 2 ;;
  esac
done

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

missing=()
log()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mAVISO:\033[0m %s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }

SUDO=""
if [ "$(id -u)" -ne 0 ]; then SUDO="sudo"; fi

is_wsl() { grep -qi microsoft /proc/version 2>/dev/null; }

need() {
  # need <comando> <rótulo> <função de instalação>
  local cmd="$1" label="$2" fn="$3"
  if have "$cmd"; then
    log "$label: disponível ($(command -v "$cmd"))"
    return 0
  fi
  if $CHECK_ONLY; then
    warn "$label: não encontrado"
    missing+=("$label")
    return 0
  fi
  log "Instalando $label"
  if ! "$fn" || ! have "$cmd"; then
    warn "$label: falha na instalação"
    missing+=("$label")
  fi
}

apt_ready=false
apt_update() {
  if ! $apt_ready; then
    $SUDO apt-get update -qq
    apt_ready=true
  fi
}

install_apt_base() {
  apt_update
  $SUDO apt-get install -y -qq ca-certificates curl gnupg lsb-release git jq shellcheck unzip
}

install_uv() {
  curl -fsSL https://astral.sh/uv/install.sh -o "$tmp/uv-install.sh"
  sh "$tmp/uv-install.sh"
}

install_python313() {
  uv python install 3.13
}

install_pre_commit() {
  uv tool install pre-commit
}

install_terraform() {
  local keyring=/usr/share/keyrings/hashicorp-archive-keyring.gpg
  curl -fsSL https://apt.releases.hashicorp.com/gpg | gpg --dearmor -o "$tmp/hashicorp.gpg"
  $SUDO install -m 0644 "$tmp/hashicorp.gpg" "$keyring"
  echo "deb [arch=$(dpkg --print-architecture) signed-by=$keyring] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
    | $SUDO tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
  apt_ready=false
  apt_update
  $SUDO apt-get install -y -qq terraform
}

install_gh() {
  local keyring=/etc/apt/keyrings/githubcli-archive-keyring.gpg
  $SUDO mkdir -p -m 0755 /etc/apt/keyrings
  curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "$tmp/gh.gpg"
  $SUDO install -m 0644 "$tmp/gh.gpg" "$keyring"
  echo "deb [arch=$(dpkg --print-architecture) signed-by=$keyring] https://cli.github.com/packages stable main" \
    | $SUDO tee /etc/apt/sources.list.d/github-cli.list >/dev/null
  apt_ready=false
  apt_update
  $SUDO apt-get install -y -qq gh
}

install_jf() {
  curl -fsSL https://install-cli.jfrog.io -o "$tmp/jf-install.sh"
  (cd "$tmp" && sh ./jf-install.sh)
}

install_helm() {
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 -o "$tmp/get-helm.sh"
  bash "$tmp/get-helm.sh"
}

install_docker() {
  if is_wsl; then
    warn "Docker: instale o Docker Desktop no Windows e ative a integração com o WSL para esta distribuição."
    warn "        https://docs.docker.com/desktop/features/wsl/"
  else
    warn "Docker: instale o Docker Engine conforme as instruções em https://docs.docker.com/engine/install/"
  fi
  return 1
}

# --- principal --------------------------------------------------------------

if ! have apt-get; then
  warn "apt-get não encontrado. Este script só oferece suporte ao Ubuntu e ao Debian. Apenas a verificação será executada (--check)."
  CHECK_ONLY=true
fi

if ! $CHECK_ONLY; then
  log "Instalando os pacotes básicos (curl, git, jq, shellcheck, gnupg)"
  install_apt_base
fi

need curl       "curl"        install_apt_base
need git        "git"         install_apt_base
need jq         "jq"          install_apt_base
need shellcheck "ShellCheck"  install_apt_base
need uv         "uv"          install_uv
need python3.13 "Python 3.13" install_python313
need pre-commit "pre-commit"  install_pre_commit
need terraform  "Terraform"   install_terraform
need gh         "GitHub CLI"  install_gh
need jf         "JFrog CLI"   install_jf
need helm       "Helm"        install_helm
need docker     "Docker"      install_docker

if have docker; then
  if docker buildx version >/dev/null 2>&1; then
    log "Docker buildx: disponível"
  else
    warn "Docker buildx: não encontrado. Ele vem com o Docker Desktop ou com o pacote docker-buildx-plugin."
    missing+=("Docker buildx")
  fi
fi

if ! $CHECK_ONLY && $INSTALL_HOOKS && have pre-commit && [ -d "$REPO_ROOT/.git" ]; then
  log "Instalando os hooks do Git (pre-commit install)"
  (cd "$REPO_ROOT" && pre-commit install)
fi

echo
if [ "${#missing[@]}" -eq 0 ]; then
  log "Todos os pré-requisitos estão disponíveis."
else
  warn "Pré-requisitos ausentes: ${missing[*]}"
fi
if ! grep -qs '.local/bin' "$HOME/.profile" "$HOME/.bashrc"; then
  warn "Adicione \$HOME/.local/bin ao PATH no perfil do shell. É lá que ficam uv, python3.13 e pre-commit."
fi
echo "Próximos passos: execute 'cp config/env.example .env', preencha o arquivo .env e execute 'jf login' e 'gh auth login'."
[ "${#missing[@]}" -eq 0 ]
