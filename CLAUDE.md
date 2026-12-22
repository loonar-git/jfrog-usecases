# CLAUDE.md

Projeto de demonstração da Plataforma JFrog no trial Enterprise X. O app Python `pyapp` gera wheel, `requirements.lock` e imagem Docker, passa pelos controles da JFrog e chega a um cluster. A imagem ganha versão nova quando o sistema operacional ou uma biblioteca Python precisa de correção, mesmo sem mudança no app.

- Especificação e modelos de código: `docs/especificacao.md`. Antes de cada fase, leia as seções indicadas no plano.
- Se este arquivo e a especificação divergirem, vale este arquivo.

## Como trabalhar comigo

- Converse e documente em português do Brasil. Código, nomes de arquivos, variáveis e logs ficam em inglês.
- A documentação em Markdown e os comentários no código-fonte (scripts, Dockerfile, YAML, Terraform, Python e arquivos de configuração) são escritos em português do Brasil.
- Trabalhe uma fase por vez (seção "Plano"). No fim da fase, rode as verificações, atualize `docs/progresso.md` (feito, decisões, pendências e resultados de testes no trial) e pare para eu revisar.
- Peça minha confirmação antes de qualquer ação que mude algo fora desta pasta: `terraform apply`, comandos ou chamadas de API da JFrog que criam, alteram, promovem ou apagam algo, `git push`, criação de tag, disparo de workflow e criação de recurso na nuvem.
- Antes de usar um comando da JFrog CLI pela primeira vez, rode `jf <comando> --help` e confira as flags. Não invente flags, nomes de recursos do Terraform nem versões de actions: confira na documentação oficial.
- Se o trial recusar um recurso, pare, mostre o erro e siga o plano B da especificação.
- Os scripts são bash. No Windows, rode pelo WSL.

## Segredos: regra sem exceção

- Nunca grave token, senha ou chave em arquivo versionado, commit, log, imagem, lock ou build info.
- No CI, autentique por OIDC (`jfrog/setup-jfrog-cli` com `oidc-provider-name`). Ferramenta sem suporte a OIDC usa token de escopo mínimo guardado como secret do GitHub.
- Localmente, use `jf login` ou o `.env`, que fica fora do Git.
- No build Docker, credencial só entra por `--mount=type=secret`. Nunca por `ARG`, `ENV` ou `COPY`.
- Gere locks com `--no-emit-index-url`: sem isso, a URL do índice, com o token, vai para o arquivo.
- Arquivo temporário com credencial: crie com `mktemp` e apague com `trap ... EXIT`.
- `jf rt build-collect-env` grava o ambiente no build info: rode-o em passo sem variável de credencial.
- O `.gitignore` cobre `.env`, `CLAUDE.local.md`, `*.tfstate*`, `.terraform/`, `*.pem`, `*.key` e os arquivos gerados pelo CI (`.base_digest`, `sbom.cdx.json`, `pacotes-*.txt` e `mudancas.txt`). O gitleaks roda antes de cada commit.

## Contexto do trial JFrog (conferido em 11/12/2026)

- Assinatura "Enterprise X Trial", 1 site, válida até 24/12/2026. A conta pede verificação de e-mail para liberar acesso total.
- Liberado: repositórios local, remote e virtual (PyPI, Docker, OCI, Debian, Generic, Helm); build info; AQL; OneModel GraphQL; webhooks; Projects; Stages & Lifecycle; criação de Release Bundle v2; Xray (SCA, contêineres, licenças, pacotes maliciosos, SBOM em SPDX e CycloneDX, políticas, watches, Ignore Rules, Frogbot, On-Demand Scanning, Threat Hub); SSO; SCIM; OIDC; Keys Management; conector Vault; Cleanup Policies; Log Analytics; MCP Server.
- Bloqueado ou ausente: Advanced Security (SAST, segredos, contextual analysis), Curation, Catalog, AppTrust, Runtime, AI Catalog, Connect, JFrog ML, Workers, Distribution, Edge, topologia multi-site e Smart Archiving.
- A promoção de Release Bundle v2 entre estágios acabou em 31/07/2026. Promova com `jf rt build-promote` e use o Release Bundle só como registro assinado da versão.
- A JFrog documenta a criação de evidência (`jf evd create`) como Enterprise+. Teste na fase 2; se falhar, use o plano B: relatórios como artefatos do build info.
- A promoção de build apaga evidências presas ao build. Prenda evidências à imagem, ao wheel ou ao Release Bundle.
- SAST, segredos e lint de Dockerfile ficam com ferramentas abertas: Bandit, gitleaks e Hadolint.

## Convenções

- App `pyapp`, Python 3.13, layout `src/`, versão X.Y.Z (PEP 440). Wheel: `pyapp-X.Y.Z-py3-none-any.whl`.
- Locks com hashes, gerados por `pip-compile` a partir do `pyproject.toml`: `requirements.lock` (execução) e `requirements-dev.lock` (desenvolvimento e CI, contém o de execução). Instale sempre com `--require-hashes`.
- Imagem `pyapp:X.Y.Z-N`. N começa em 1 a cada versão do app e sobe 1 a cada rebuild, sempre acima do maior N em DEV, QA e PROD. Nenhuma tag é reaproveitada; o deploy usa sempre o digest.
- O rebuild não muda a versão do app nem refaz o wheel: baixa o wheel de `pyapp-pypi-release-local`.
- Propriedades no `manifest.json` de cada imagem: `app.version`, `image.rev`, `base.digest`, `lock.sha256`, `vcs.commit` e `rebuild.reason`.
- Projeto JFrog com chave por participante (padrão `pyapp`), para que vários forks usem a mesma instância: a chave vem de `JFROG_CLI_BUILD_PROJECT` (o `.env` localmente; a variável `PYAPP_PROJECT` no CI; `project_key` no Terraform) e prefixa repositórios, políticas, watches, webhook, grupos e o provedor OIDC `github-<chave>`. Nos scripts, `P` (definido em `ci/lib.sh`) guarda a chave: nunca escreva `pyapp-<tecnologia>-...` fixo. Não use `xray_binary_manager_repos`: é uma lista global e tira da indexação os repositórios dos outros projetos. Estágios DEV, QA e PROD; builds `pyapp` (lançamento) e `pyapp-image-rebuild` (rebuild, com número `<execução>-<versão do app>`).
- Base Docker `python:3.13-slim`, sempre fixada por digest e puxada por `pyapp-docker`.
- GitHub Actions: cada action fixada pelo SHA do commit da versão atual, com a tag em comentário. Os workflows definem `JFROG_CLI_BUILD_PROJECT: ${{ vars.PYAPP_PROJECT || 'pyapp' }}`, usam `disable-auto-build-publish: true` no `jfrog/setup-jfrog-cli` e leem as variáveis `PYAPP_PROJECT`, `JF_URL`, `JF_HOST` (estas duas podem vir da organização), `JF_OIDC_PROVIDER`, `PYAPP_CHART_VERSION` e `PYAPP_BASE_DIGEST`.
- `.env` local, a partir de `config/env.example`: `JF_URL`, `JF_HOST`, `JF_OIDC_PROVIDER`, `GH_REPO` e `JFROG_CLI_BUILD_PROJECT`. O Terraform usa `JFROG_URL` e `JFROG_ACCESS_TOKEN`.
- Versões do app que recebem rebuild: `config/supported-versions.json`.

Repositórios, no padrão `<projeto>-<tecnologia>-<maturidade>-<locator>`, com a chave padrão `pyapp` (com outra chave, troque o prefixo):

| Repositório | Tipo |
| --- | --- |
| `pyapp-pypi-remote` | Remote de pypi.org |
| `pyapp-pypi-dev-local`, `pyapp-pypi-qa-local`, `pyapp-pypi-release-local` | Local por estágio; release é o de PROD |
| `pyapp-pypi` | Virtual: `pyapp-pypi-dev-local` + remote |
| `pyapp-debian-remote`, `pyapp-debian-security-remote` | Remotes de deb.debian.org/debian e /debian-security |
| `pyapp-docker-remote` | Remote do Docker Hub |
| `pyapp-docker` | Virtual: `pyapp-docker-dev-local` + remote |
| `pyapp-docker-cache-local` | Local: cache do BuildKit, único que aceita sobrescrita |
| `pyapp-docker-dev-local`, `-qa-local`, `-prod-local` | Local por estágio |
| `pyapp-generic-dev-local`, `-qa-local`, `-prod-local` | Local por estágio: lock, relatórios, SBOM e mudanças |
| `pyapp-helm-local` | Local Helm OCI |

## Estrutura alvo

```text
.
├── CLAUDE.md
├── README.md
├── pyproject.toml
├── requirements.lock
├── requirements-dev.lock
├── Dockerfile
├── .dockerignore               # lista de permissão: só o lock e o wheel
├── .pre-commit-config.yaml
├── .claude/settings.json       # permissões do Claude Code neste projeto
├── config/                     # env.example e supported-versions.json
├── src/pyapp/                  # app FastAPI: /health e /version
├── tests/
├── ci/                         # lib, build-image, publish-image, finalize-build, promote, deploy, rebuild e check-lock
├── .github/workflows/          # pr, release, promote, deploy, rebuild e frogbot-scan
├── .devcontainer/              # Codespaces: devcontainer.json, lock e scripts de ciclo de vida
├── deploy/helm/pyapp/          # chart publicado em pyapp-helm-local
├── platform/terraform/         # projeto, repositórios, Xray, OIDC e permissões
├── platform/check-trial.sh     # testa evidência, promoção e Release Bundle no trial
├── tools/xray-webhook-relay/   # converte o webhook do Xray em repository_dispatch
└── docs/                       # especificacao, progresso, preparacao, consultas e roteiro-demo
```

## Plano: uma fase por vez (seções da especificação entre parênteses)

0. **Base do repositório:** confira as ferramentas (Python 3.13, Docker com buildx, `jf`, Terraform, `gh`, Helm e pre-commit) e liste no README as que faltam. Crie a estrutura, `.gitignore`, `config/`, `README.md`, `docs/progresso.md`, `.pre-commit-config.yaml` (ruff, shellcheck, hadolint, actionlint e gitleaks) e `.claude/settings.json`, com `permissions.ask` para os comandos que mudam algo fora da pasta e `permissions.deny` para leitura de `.env` e chaves.
1. **App Python (§1):** FastAPI com `/health` e `/version`, console script `pyapp` na porta 8080, testes, os dois locks e `ci/check-lock.sh`.
2. **Plataforma como código (§2, §3, §5, §6, §9):** Terraform do projeto, repositórios, indexação do Xray, políticas, watches, webhook, OIDC, permissões e Cleanup Policies, com as variáveis `xray_block` e `prod_watch_active`. Passos manuais em `docs/preparacao.md`. `platform/check-trial.sh` testa evidência, promoção e Release Bundle; o resultado decide o plano B.
3. **Imagem (§4, anexos A e C):** `Dockerfile`, `.dockerignore`, `ci/lib.sh`, `ci/build-image.sh` e `ci/publish-image.sh`, que também publica o SBOM. Os scripts rodam no CI e localmente.
4. **CI de PR e lançamento (§4, §5, §6, anexos B e C):** `pr.yml` (com o job de imagem candidata), `release.yml`, `frogbot-scan.yml` e `ci/finalize-build.sh`. Crie `ci/evidence.sh` só se a fase 2 confirmar a evidência no trial.
5. **Promoção, deploy e volta de versão (§8, anexos G e H):** `ci/promote.sh`, `promote.yml` (reutilizável e manual), `ci/deploy.sh`, `deploy.yml`, chart Helm e ambientes `qa` e `prod` do GitHub. Pergunte qual destino de deploy usar antes de escrever o acesso ao cluster.
6. **Rebuild automático (§7, anexos D e E):** `ci/rebuild.sh`, `rebuild.yml` e `tools/xray-webhook-relay`. Capture um payload real do Xray antes de escrever o parser e pergunte onde hospedar o relay.
7. **Dados e roteiro da demo (§9, §10, §11):** prepare as quatro cenas da §10 (1.4.2-1 em PROD, 1.4.3-1 em QA, commit da 1.5.0 sem tag e PR vulnerável aberto), com confirmação a cada ação externa; escreva `docs/consultas.md`, `docs/roteiro-demo.md` e o checklist de `docs/preparacao.md`. O roteiro é material para cliente: marque-o como rascunho para revisão humana.

## Comandos

```bash
pip-compile --generate-hashes --no-emit-index-url -o requirements.lock pyproject.toml
pip-compile --generate-hashes --no-emit-index-url --extra dev -o requirements-dev.lock pyproject.toml
pip install --require-hashes -r requirements-dev.lock
ruff check . && ruff format --check .
pytest
bandit -r src
pre-commit run --all-files     # ruff, shellcheck, hadolint, actionlint e gitleaks
jf audit --project=pyapp --requirements-file=requirements-dev.lock   # SCA local pelo Xray, a partir do lock
terraform -chdir=platform/terraform fmt -check && terraform -chdir=platform/terraform validate   # a partir da fase 2
helm lint deploy/helm/pyapp    # a partir da fase 5
```

## Pronto quando

- Os comandos acima passam e o diff não tem segredo.
- Nenhuma imagem usa tag `latest` nem base sem digest, e nenhum deploy usa tag no lugar do digest.
- Comandos da JFrog CLI que aceitam `--project` recebem `--project=pyapp`.
- `docs/progresso.md` e o `README.md` dizem como rodar a fase e listam os passos manuais que faltam.
- O rebuild só publica com diferença de pacotes, testes e fumaça aprovados e varredura sem violação.
- Cada cena do roteiro (§10) pode ser preparada de novo a partir do `docs/preparacao.md`.
