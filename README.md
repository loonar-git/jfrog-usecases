# pyapp na Plataforma JFrog

Demonstração da Plataforma JFrog (trial Enterprise X) com um app Python. O app `pyapp` gera wheel, `requirements.lock` e imagem Docker. Os três passam pelos controles do Artifactory e do Xray e chegam a um cluster. A imagem ganha versão nova quando o sistema operacional ou uma biblioteca Python precisa de correção, mesmo sem mudança no app.

## Usar em uma demonstração

Este repositório é o modelo. Quem vai apresentar **faz um fork** e prepara a demo na própria cópia, com um trial da JFrog só seu. A demo cria commits, tags, PRs, variáveis e ambientes, por isso nunca roda no repositório original.

1. Instale as ferramentas (seção [Ferramentas](#ferramentas)).
2. Crie o fork e aponte o `gh` para ele: [docs/preparacao.md, seção 0](docs/preparacao.md#0-seu-fork-do-projeto).

   ```bash
   gh repo fork loonar-git/jfrog-usecases --clone --default-branch-only
   cd jfrog-usecases
   gh repo set-default <dono>/<repo>      # o seu fork
   ```

3. Ligue o GitHub Actions no fork e desligue os workflows agendados (seção 0).
4. Siga o resto do [docs/preparacao.md](docs/preparacao.md) no fork: Terraform no seu trial, variáveis e ambientes do GitHub, chart, relay e as quatro cenas da demo.
5. Apresente com o [docs/roteiro-demo.md](docs/roteiro-demo.md), que é rascunho e precisa de revisão humana antes de ir ao cliente.

Em todo lugar que pede o repositório GitHub (`GH_REPO` no `.env`, `github_repository` no Terraform, token do relay), use o fork: `<dono>/<repo>`.

## Documentos

- Preparação, passo a passo: [docs/preparacao.md](docs/preparacao.md)
- Roteiro da apresentação: [docs/roteiro-demo.md](docs/roteiro-demo.md)
- Consultas de rastreio: [docs/consultas.md](docs/consultas.md)
- Especificação: [docs/especificacao.md](docs/especificacao.md)
- Andamento por fase: [docs/progresso.md](docs/progresso.md)
- Regras de trabalho e convenções: [CLAUDE.md](CLAUDE.md)

## Situação

Código das fases 0 a 7 alinhado à especificação `spec-final` e verificado localmente (lint, testes, `terraform validate`, `helm lint`). **O fluxo ainda não rodou de ponta a ponta contra um trial.** Quem preparar a primeira demo deve registrar o que falhar e abrir PR com a correção no repositório original. O que falta testar está em [docs/progresso.md](docs/progresso.md).

## Ferramentas

| Ferramenta | Uso |
| --- | --- |
| Python 3.13 | App, testes e locks |
| Docker com buildx | Build da imagem |
| Terraform | Plataforma como código |
| GitHub CLI (`gh`) | Fork, variáveis, ambientes, workflows e PRs |
| JFrog CLI (`jf`) | Build info, varreduras e promoção |
| Helm | Chart do app |
| pre-commit | Hooks antes de cada commit |
| ShellCheck, jq, uv | Lint dos scripts, JSON e ambientes Python |
| Hadolint, actionlint, gitleaks | O pre-commit baixa cada um |
| ruff, pip-tools, pytest, bandit | Chegam pelo `requirements-dev.lock` |

O script `scripts/install-prerequisites.sh` instala o que falta no Ubuntu ou Debian, nativo ou no WSL. Ele pula o que já existe, usa só instaladores oficiais e pede `sudo` para apt e `/usr/local/bin`. O Docker fica de fora: no WSL, use o Docker Desktop com a integração WSL ativa.

```bash
scripts/install-prerequisites.sh --check     # só lista o que falta
scripts/install-prerequisites.sh             # instala o que falta e roda pre-commit install
scripts/install-prerequisites.sh --no-hooks  # instala sem rodar pre-commit install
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

## Primeiros passos

```bash
scripts/install-prerequisites.sh
cp config/env.example .env           # preencha JF_URL, JF_HOST, JF_OIDC_PROVIDER e GH_REPO (o fork)
pre-commit install                   # hooks: ruff, shellcheck, hadolint, actionlint e gitleaks
pre-commit run --all-files
jf login                             # autenticação local na JFrog, sem token em arquivo
```

O `.env` fica fora do Git. Nunca grave token, senha ou chave em arquivo versionado.

## Desenvolvimento local

```bash
python3.13 -m venv .venv && source .venv/bin/activate
pip install --require-hashes -r requirements-dev.lock
pip install --no-deps --no-build-isolation .
ruff check . && ruff format --check .
pytest                                   # testes do app, cobertura mínima de 90%
(cd tools/xray-webhook-relay && python -m pytest --no-cov tests)
bandit -r src tools/xray-webhook-relay/relay
ALLOW_PUBLIC_INDEX=1 ci/check-lock.sh    # sem Artifactory; no CI resolve pelo pyapp-pypi
pyapp                                    # sobe a API em http://localhost:8080 (/health e /version)
```

Para mudar uma dependência, edite as faixas no `pyproject.toml` e regere os dois locks com as funções de `ci/lib.sh`:

```bash
source ci/lib.sh && compile_runtime_lock requirements.lock && compile_dev_lock requirements-dev.lock
```

## Como cada fase roda

| Fase | O que entrega | Como rodar |
| --- | --- | --- |
| 1. App | `src/pyapp`, testes, locks, `ci/check-lock.sh` | Seção anterior |
| 2. Plataforma | `platform/terraform` (com Cleanup Policies em DEV e no cache), `platform/check-trial.sh` | `docs/preparacao.md`, seções 2 a 6; variáveis do GitHub, inclusive `PYAPP_CHART_VERSION`, na seção 5 |
| 3. Imagem | `Dockerfile`, `ci/build-image.sh`, `ci/publish-image.sh` | No CI, ou localmente com `JF_HOST`, `JF_USER`, `JF_TOKEN`, `APP_VERSION` e `IMAGE_REV` |
| 4. CI | `pr.yml` (com imagem candidata, sem publicar), `release.yml`, `frogbot-scan.yml`, `ci/finalize-build.sh` | PR para `main`; tag `vX.Y.Z`. O chart sai à mão com `ci/publish-chart.sh` (`docs/preparacao.md`, seção 5) |
| 5. Promoção e deploy | `ci/promote.sh`, `ci/deploy.sh`, `promote.yml`, `deploy.yml`, chart Helm | `pyapp-promote`: chamado pelo lançamento (QA) ou manual (QA e PROD). `pyapp-deploy`: deploy manual e volta de versão, com a tag anterior |
| 6. Rebuild | `ci/rebuild.sh`, `rebuild.yml`, `tools/xray-webhook-relay` | Agenda semanal, webhook do Xray, merge de lock ou manual |
| 7. Demo | `docs/consultas.md`, `docs/roteiro-demo.md`, `docs/preparacao.md` | `docs/preparacao.md`, seção 8 |

O deploy usa um cluster kind criado dentro do job do `pyapp-promote` e do `pyapp-deploy`. Ele some no fim do job, então o app só fica visível durante a execução. O relay roda em contêiner na máquina da demo, exposto por túnel temporário (`tools/xray-webhook-relay/run-demo.sh`).

## Configuração

| Arquivo | Conteúdo |
| --- | --- |
| `config/env.example` | Modelo do `.env` local: `JF_URL`, `JF_HOST`, `JF_OIDC_PROVIDER`, `GH_REPO`, `JFROG_CLI_BUILD_PROJECT` e, para o Terraform, `JFROG_URL` e `JFROG_ACCESS_TOKEN` |
| `config/supported-versions.json` | Versões do app que recebem rebuild automático da imagem |
| `.pre-commit-config.yaml` | Hooks fixados por SHA do commit, com a tag em comentário |
| `.claude/settings.json` | Pede confirmação para comandos que mudam algo fora da pasta e bloqueia a leitura de `.env`, chaves e estado do Terraform |

## Estrutura

```text
config/                     env.example e supported-versions.json
scripts/                    install-prerequisites.sh: ferramentas da máquina do dev
src/pyapp/                  app FastAPI: /health e /version
tests/                      testes do app
ci/                         lib, check-lock, build-image, publish-image, publish-chart, finalize-build,
                            promote, deploy, rebuild e install-scanners
.github/workflows/          pr, release, promote, deploy, rebuild e frogbot-scan
deploy/helm/pyapp/          chart do app, só por digest
platform/terraform/         projeto, repositórios, Xray, OIDC, papéis e Cleanup Policies
platform/check-trial.sh     testa evidência, promoção e Release Bundle no trial
tools/xray-webhook-relay/   webhook do Xray para repository_dispatch (Python, só biblioteca padrão)
docs/                       especificação, progresso, preparação, consultas e roteiro
```

## Passos manuais

A lista completa, na ordem, está em [docs/preparacao.md](docs/preparacao.md). Os primeiros:

- Criar o fork, apontar o `gh` para ele, ligar o Actions e desligar os workflows agendados (seção 0).
- Rodar `scripts/install-prerequisites.sh` e criar o `.env` a partir de `config/env.example`, com `GH_REPO` do fork.
- Pedir um trial Enterprise X próprio, verificar o e-mail da conta e confirmar a validade antes de marcar a data.
