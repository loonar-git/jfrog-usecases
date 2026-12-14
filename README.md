# pyapp na Plataforma JFrog

Projeto-base da demonstração **Plataforma JFrog na prática: do commit à produção, com segurança**. Um app Python, o `pyapp`, gera três artefatos ligados entre si: o wheel, o `requirements.lock` com hashes e a imagem Docker. Os três passam pelos controles do Artifactory e do Xray e chegam a um cluster Kubernetes pelo digest aprovado.

A imagem ganha versão nova quando o sistema operacional ou uma biblioteca Python recebe correção de segurança, mesmo sem mudança no código: `pyapp:1.4.2-1`, depois `1.4.2-2`, depois `1.4.2-3`.

Com este repositório você reproduz a demonstração no seu próprio ambiente: um fork no GitHub e um trial da JFrog.

## O que a demonstração mostra

| Tema | O que você vê funcionando | Blocos |
| --- | --- | --- |
| Build e entrega | Pacotes de PyPI, Docker Hub e Debian só pelo Artifactory, com cache; build info que liga commit, dependências e artefatos; promoção de DEV para QA e PROD sem novo build | 2, 3 e 6 |
| Segurança | O Xray barra o PR, o build e a promoção quando acha falha grave com correção, pacote malicioso ou licença proibida; SBOM CycloneDX de cada imagem; Release Bundle assinado | 4 e 5 |
| Operação contínua | Uma CVE nova gera a próxima imagem sozinha; consultas e o MCP Server da JFrog respondem o que roda onde | 7 e 8 |

O caminho completo:

```text
PyPI, Docker Hub, Debian ─► remotes e virtuais do Artifactory ─► GitHub Actions (login por OIDC)
   ─► DEV ─► QA ─► PROD ─► cluster, pelo digest
O Xray vigia remotes, repositórios, builds e Release Bundles; uma violação em PROD dispara o rebuild.
```

## Como preparar o seu ambiente

1. **Instale as ferramentas** (seção abaixo).
2. **Faça o fork e siga a demonstração** pelo [docs/demo.md](docs/demo.md). Ele começa pelo fork, leva você ao [docs/preparacao.md](docs/preparacao.md) para montar o ambiente e depois traz os comandos e arquivos de cada bloco da apresentação.

Você vai precisar de:

- Uma conta no GitHub, onde fica o fork, com GitHub Actions.
- Um trial **Enterprise X** da JFrog só seu. A preparação cria nele o projeto `pyapp`, os repositórios, as políticas do Xray e a integração OIDC com o seu fork.
- Uma máquina Linux (Ubuntu ou Debian, nativo ou WSL) com Docker.

## Ferramentas

| Ferramenta | Uso |
| --- | --- |
| Python 3.13 | App, testes e locks |
| Docker com buildx | Build da imagem |
| Terraform | Cria projeto, repositórios, políticas e OIDC no trial |
| GitHub CLI (`gh`) | Fork, variáveis, ambientes, workflows e PRs |
| JFrog CLI (`jf`) | Build info, varreduras e promoção |
| Helm | Chart do app |
| pre-commit | Lint e busca de segredos antes de cada commit |
| ShellCheck, jq, uv | Lint dos scripts, JSON e ambientes Python |

O script `scripts/install-prerequisites.sh` instala o que falta no Ubuntu ou Debian, nativo ou no WSL. Ele pula o que já existe, usa só instaladores oficiais e pede `sudo` para apt e `/usr/local/bin`. O Docker fica de fora: no WSL, use o Docker Desktop com a integração WSL ativa.

```bash
scripts/install-prerequisites.sh --check     # só lista o que falta
scripts/install-prerequisites.sh             # instala o que falta e roda pre-commit install
```

| Ferramenta | Origem no script |
| --- | --- |
| curl, git, jq, ShellCheck | apt |
| uv | instalador oficial da Astral |
| Python 3.13 | `uv python install 3.13` |
| pre-commit | `uv tool install pre-commit` |
| Terraform | repositório apt da HashiCorp |
| GitHub CLI | repositório apt do GitHub CLI |
| JFrog CLI | `install-cli.jfrog.io`, que confere o checksum do binário |
| Helm 4 | script `get-helm-4` do projeto Helm, que confere o checksum |

## Rodar o app na sua máquina

Para conhecer o app antes da demonstração, sem JFrog:

```bash
python3.13 -m venv .venv && source .venv/bin/activate
pip install --require-hashes -r requirements-dev.lock
pip install --no-deps --no-build-isolation .
pytest
pyapp                                    # API em http://localhost:8080: /health e /version
```

## Segredos

Nenhum token, senha ou chave fica no repositório. O GitHub Actions entra na JFrog por OIDC, sem segredo guardado. Na sua máquina, use `jf login` ou o `.env`, criado a partir de `config/env.example` e ignorado pelo Git. O pre-commit roda o gitleaks antes de cada commit.

## Estrutura

```text
src/pyapp/                  app FastAPI: /health e /version
tests/                      testes do app
Dockerfile                  imagem em dois estágios, base fixada por digest
ci/                         scripts do pipeline: build, publicação, promoção, deploy e rebuild
.github/workflows/          pr, release, promote, deploy, rebuild e frogbot-scan
deploy/helm/pyapp/          chart do app, só por digest
platform/terraform/         projeto, repositórios, Xray, OIDC, papéis e Cleanup Policies
platform/check-trial.sh     testa evidência, promoção e Release Bundle no seu trial
tools/xray-webhook-relay/   converte o webhook do Xray no disparo do rebuild
config/                     modelo do .env e versões do app que recebem rebuild
scripts/                    instalação das ferramentas
docs/                       guias da demonstração
```

## Documentos

| Documento | Para quê |
| --- | --- |
| [docs/demo.md](docs/demo.md) | Fork do projeto e comandos e arquivos de cada bloco da apresentação |
| [docs/preparacao.md](docs/preparacao.md) | Montar o ambiente no seu fork e no seu trial, depois do fork |
| [docs/consultas.md](docs/consultas.md) | Consultas de rastreio (AQL) sobre as imagens |
| [docs/especificacao.md](docs/especificacao.md) | Especificação técnica completa do projeto |

## Limites do trial

O trial Enterprise X libera Artifactory, Xray, build info, Release Bundle v2, OIDC, Cleanup Policies e MCP Server. Advanced Security, Curation, Catalog, AppTrust e Runtime aparecem bloqueados; por isso SAST, segredos e lint do Dockerfile rodam com ferramentas abertas (Bandit, gitleaks e Hadolint). Disponibilidade e licenciamento: confirme com a JFrog.
