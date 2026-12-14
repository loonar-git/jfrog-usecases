# Progresso

Registro por fase: o que foi feito, decisões, pendências e resultados de testes no trial. Horários no fuso de São Paulo.

## Fase 0: base do repositório

Situação: concluída em 13/12/2026.

### Feito

- Estrutura de pastas da seção "Estrutura alvo" do `CLAUDE.md`, com `.gitkeep` nas pastas ainda vazias.
- `.gitignore` com `.env`, `CLAUDE.local.md`, `*.tfstate*`, `.terraform/`, `*.pem`, `*.key` e `.base_digest`, mais `*.tfvars`, `.claude/settings.local.json`, artefatos de build e caches do Python.
- `config/env.example` com `JF_URL`, `JF_HOST`, `JF_OIDC_PROVIDER`, `GH_REPO`, `JFROG_CLI_BUILD_PROJECT=pyapp`, `JFROG_URL` e `JFROG_ACCESS_TOKEN` (vazios).
- `config/supported-versions.json` com `["1.4.2"]`.
- `.pre-commit-config.yaml` com ruff (check e format), shellcheck, hadolint, actionlint e gitleaks, mais hooks básicos (conflito, arquivo grande, chave privada, fim de linha, espaços, JSON e YAML).
- `.claude/settings.json`:
  - `permissions.ask` para `terraform apply/destroy/import/state`, comandos da JFrog CLI que publicam, movem, apagam, promovem ou alteram (`jf rt u`, `bp`, `bpr`, `sp`, `del`, `curl`, `jf evd`, `jf rbc` e outros), `curl` com corpo ou método, `git push`, `git tag`, `gh` que altera algo, `docker push/login`, `helm push/install/upgrade`, `kubectl` que altera e CLIs de nuvem (`aws`, `gcloud`, `az`).
  - `permissions.deny` para leitura de `.env`, chaves (`*.pem`, `*.key`, `*.p12`, `*.pfx`), estado e variáveis do Terraform, `CLAUDE.local.md`, `~/.jfrog`, `~/.docker/config.json`, credenciais do Terraform e `~/.ssh`.
- `README.md` com ferramentas, instalação das que faltam, primeiros passos e estrutura.
- `scripts/install-prerequisites.sh` (pedido fora do plano): instala no Ubuntu ou Debian, nativo ou WSL, as ferramentas que faltam. Usa só instaladores oficiais e pula o que já existe. `--check` só lista o que falta, `--no-hooks` pula o `pre-commit install`. O Docker fica de fora e o script só orienta a instalação.

### Decisões

- Hooks do pre-commit fixados por SHA do commit, com a tag em comentário, como já se exige das GitHub Actions. Versões conferidas nos repositórios oficiais em 13/12/2026: pre-commit-hooks v6.0.0, ruff-pre-commit v0.17.7, shellcheck-py v0.11.0.1, hadolint-py v2.16.1, actionlint v1.7.12 e gitleaks v8.30.1.
- Hadolint pelo `AleksaC/hadolint-py`, que baixa o binário via pip. Assim o hook roda sem Docker e sem hadolint instalado. actionlint e gitleaks usam o hook `golang`; o pre-commit instala o Go sozinho.
- `check-yaml` ignora `deploy/helm/*/templates/`, porque templates Helm não são YAML válido antes do render.
- As regras `ask` listam comandos que mudam algo; comandos de leitura (`jf ... --help`, `terraform plan`, `gh api` de consulta) seguem sem pergunta. As regras do Claude Code casam por prefixo, então um comando novo que altere algo e não esteja na lista precisa ser acrescentado.
- Nomes curtos da JFrog CLI na lista `ask` vêm da documentação; o `jf` não está instalado, então ainda não conferi com `jf <comando> --help`. Conferir na fase 2.

### Verificações

| Verificação | Resultado |
| --- | --- |
| `pre-commit run --all-files` (via `uvx pre-commit`, com todos os arquivos em stage) | Todos os hooks passaram; ruff, shellcheck, hadolint e actionlint sem arquivos para checar |
| gitleaks | Sem segredo |
| JSON de `.claude/settings.json` e `config/supported-versions.json` | Válidos (`jq`) |
| `shellcheck scripts/install-prerequisites.sh` | Sem aviso |
| `scripts/install-prerequisites.sh --check` | Aponta como faltantes pre-commit, JFrog CLI e Helm, o que bate com a conferência manual; sai com código 1. O modo de instalação não foi executado |
| Testes no trial | Nenhum nesta fase |

### Pendências

- Rodar `scripts/install-prerequisites.sh` para instalar JFrog CLI, Helm e pre-commit e registrar os hooks.
- Criar o `.env` a partir de `config/env.example`.
- Verificar o e-mail da conta do trial antes da fase 2.
- Primeiro commit: o repositório ainda não tem commits. Nada foi commitado nem enviado.

## Fases 1 a 7: código escrito, sem execução no trial

Situação em 13/12/2026: código das fases 1 a 7 escrito de uma vez, a pedido, e verificado só localmente. **Nada rodou contra o trial, o GitHub ou a nuvem.** Nenhum commit, push, tag, `terraform apply` ou disparo de workflow foi feito.

Decisões do usuário nesta rodada:

- Fazer as fases 1 a 7 em sequência, sem parar entre elas.
- Destino do deploy (fase 5): kind dentro do job.
- Hospedagem do relay (fase 6): contêiner na máquina da demo, exposto por túnel temporário.

### Bloqueio que afeta todas as fases

A JFrog CLI não está instalada e o download para teste local foi recusado. Por isso **nenhuma flag do `jf` foi conferida com `jf <comando> --help`**, como pede o `CLAUDE.md`. Mitigação: os scripts chamam `jf_require_flags` (em `ci/lib.sh`) antes dos comandos críticos e param com erro claro se a flag não existir na versão instalada. Comandos sem essa guarda: `jf pip-config`, `jf pip install`, `jf audit`, `jf docker scan|push|buildx build`, `jf rt upload|download|search|set-props`, `jf rt build-collect-env|build-add-git|build-publish`, `jf build-scan` e `jf evd`. Conferir todos depois de instalar o `jf`.

### Fase 1: app Python

Feito:

- `pyproject.toml` (hatchling, versão 1.4.2, faixas de `fastapi`, `uvicorn` e `requests`; extra `dev`), `src/pyapp` com `/health`, `/version` e cliente HTTP opcional (`PYAPP_UPSTREAM_URL`), console script `pyapp` na porta 8080.
- Testes das rotas, das variáveis de ambiente e do cliente com rede simulada.
- `requirements.lock` (18 pacotes) e `requirements-dev.lock` (44), com hashes.
- `ci/lib.sh` e `ci/check-lock.sh`.

Decisões:

- Flags dos locks centralizadas em `ci/lib.sh` (`compile_runtime_lock` e `compile_dev_lock`). Acrescentei `--allow-unsafe` e `--strip-extras`: sem `--allow-unsafe`, o pip-tools deixa `pip` e `setuptools` sem versão e o `pip install --require-hashes` do lock de dev falha num ambiente novo. Atualizei os comandos no `CLAUDE.md`.
- Testes rodam contra o pacote instalado (`pip install --no-deps --no-build-isolation .`), não em modo editável: o hatchling pede o pacote `editables`, que não está no lock.
- `ci/check-lock.sh` resolve pelo `pyapp-pypi` quando há `JF_HOST`, `JF_USER` e `JF_TOKEN`. Sem eles, só roda com `ALLOW_PUBLIC_INDEX=1` (pypi.org), para uso local antes do trial. Os locks atuais foram gerados pelo pypi.org; os hashes são os mesmos que o remote do Artifactory serve.

Verificações: ruff sem erro; pytest com 11 testes e cobertura de 100%; Bandit sem achado; `check-lock.sh` passou e falhou como esperado nos dois testes negativos (versões divergentes entre os locks e `pyproject.toml` alterado).

### Fase 2: plataforma como código

Feito:

- `platform/terraform`: projeto `pyapp`, ambientes, 17 repositórios, indexação do Xray (repositórios, builds e Release Bundles), políticas de segurança (gate e PROD), pacote malicioso, licença (lista de exemplo) e risco operacional, watches `pyapp-builds`, `pyapp-prod` e `pyapp-release-bundles`, webhook do relay, integração OIDC, papéis e mapeamentos. Variáveis `xray_block` e `prod_watch_active`.
- `platform/check-trial.sh`: passos 1 a 4 da §6, resultado em `reports/` e limpeza com confirmação.
- `docs/preparacao.md`.

Decisões:

- Providers conferidos pelo schema real (`terraform providers schema`): artifactory 12.11.14, project 1.9.9, xray 3.1.13 e platform 2.2.11. Uso `project_project` (o `project` está obsoleto) e papéis de projeto em vez de `platform_permission`.
- Menor privilégio por ambiente do projeto: além de DEV e PROD, os ambientes `QA`, `DEPS` (remotes e virtuais) e `CACHE` (só o cache do BuildKit, único com `DELETE_OVERWRITE`). Cinco papéis (`ci-deps`, `ci-read`, `ci-publish`, `ci-cache` e `ci-promote`) e três identidades OIDC: leitura (PR e Frogbot), publicação (lançamento e rebuild) e promoção.
- Mapeamentos OIDC casam `repository` e `job_workflow_ref` com curinga `@*`. `job_workflow_ref` aponta para o `promote.yml` também quando o lançamento o chama.
- A política de PROD só dispara o webhook e nunca bloqueia; a de builds bloqueia conforme `xray_block`. Pacote malicioso e licença sempre bloqueiam.
- O webhook do Xray aceita cabeçalhos, mas não corpo personalizado. O relay continua necessário; o segredo vai no cabeçalho `X-Relay-Secret`.
- Build `pyapp-check` indexado, mas fora da watch, para o `check-trial.sh`.

Verificações: `terraform fmt -check` e `terraform validate` passaram. Sem `plan` nem `apply`.

A conferir no `plan` e no trial: nome real dos ambientes customizados (`pyapp-QA`); aceitação do curinga nas claims; se os papéis cobrem build info, Release Bundle e varreduras; estágios e ciclo de vida.

### Fase 3: imagem

Feito: `Dockerfile` (anexo A, com `PYTHONDONTWRITEBYTECODE`), `.dockerignore` em lista de permissão, `ci/build-image.sh` e `ci/publish-image.sh`.

Decisões: `--platform linux/amd64` explícito; digest da base validado por expressão regular; `publish-image.sh` gera o SBOM CycloneDX só se `jf docker scan --help` listar o formato e o publica no Generic.

Verificações: Hadolint e shellcheck sem aviso. O build da imagem não rodou: precisa do Artifactory.

### Fase 4: CI de PR e lançamento

Feito: `pr.yml` (ruff, pytest, testes do relay, `check-lock.sh`, Bandit, gitleaks, Hadolint, `helm lint`, `jf audit` com SARIF e Frogbot), `release.yml`, `frogbot-scan.yml`, `ci/finalize-build.sh`, `ci/publish-chart.sh` e `ci/install-scanners.sh`.

Decisões:

- Actions fixadas por SHA, conferidas em 13/12/2026: checkout v7.0.1, setup-python v7.1.0, setup-jfrog-cli v5.3.7, login-action v4.8.0, setup-buildx-action v4.4.1, upload-artifact v7.0.2, frogbot v3.8.3, setup-helm v5.1.0, kind-action v1.15.2 e codeql-action v4.39.6.
- `disable-auto-build-publish: "true"` no setup-jfrog-cli: quem publica o build info é o `finalize-build.sh`.
- gitleaks 8.30.1 e Hadolint 2.16.1 baixados com SHA-256 fixo no script.
- `finalize-build.sh` para com erro se achar variável de credencial no ambiente.
- Frogbot com OIDC (`oidc-provider-name`) e `JF_PROJECT_KEY=pyapp`. A configuração do pip no Frogbot v3 ficou como passo manual.
- `ci/evidence.sh` não foi criado: depende do resultado do `check-trial.sh`.

Verificações: actionlint sem aviso.

### Fase 5: promoção e deploy

Feito: `ci/promote.sh` (anexo G, com validação de entradas e descoberta da tag promovida), `ci/deploy-kind.sh`, `promote.yml` e o chart `deploy/helm/pyapp`.

Decisões:

- Deploy em kind dentro do job, pela escolha do usuário. O job promove, cria o cluster, implanta pelo digest e testa `/health`, `/version` e a imagem em execução.
- Rollback: entrada `rollback_tag` no `promote.yml`, que pula a promoção e implanta o digest de uma tag que já está no estágio.
- Secret de pull criado de arquivo temporário, sem token na linha de comando.
- O chart só aceita `image.digest` no formato `sha256:<64 hex>` e não tem campo de tag.

Verificações: `helm lint --strict` passou (Helm 4.3.3 em contêiner); o template falha sem digest e com digest inválido, como esperado.

### Fase 6: rebuild automático

Feito: `ci/rebuild.sh` (anexo D), `rebuild.yml` (anexo E, com o passo do PR do lock), `tools/xray-webhook-relay` (servidor, parser, testes, Dockerfile e `run-demo.sh` com Cloudflare quick tunnel).

Decisões:

- Relay só com a biblioteca padrão do Python: sem dependência de terceiros nem lock próprio.
- Responde 202 antes de processar; valida o segredo com `hmac.compare_digest`; limita o corpo a 1 MB e a 5 disparos por payload; valida nome de pacote e CVE.
- Pacote Debian vira rebuild completo (`package` vazio); só pacote PyPI vai para `--upgrade-package`.
- PR do lock aberto pelo `GITHUB_TOKEN`. Atenção: PR aberto por esse token não dispara o `pr.yml`; rode os checks à mão ou troque por um GitHub App.

**Pendência obrigatória:** o `CLAUDE.md` pede capturar um payload real do Xray antes de escrever o parser. Como o trial ainda não tem a watch, o parser segue o formato documentado e a fixture é sintética, marcada como tal. Antes da demo: capturar com `run-demo.sh log`, anonimizar, trocar a fixture e ajustar o parser.

Verificações: 9 testes do relay passaram; Bandit sem achado; imagem do relay construída e testada localmente (health 200, segredo errado 401, payload 202 e gravado em modo de registro).

### Fase 7: dados e roteiro da demo

Feito: `docs/preparacao.md` (passos manuais, dados da demo da §10, checklist da §11 e registro), `docs/consultas.md` (AQL das propriedades; GraphQL a escrever no playground) e `docs/roteiro-demo.md`, marcado como rascunho para revisão humana.

A `1.4.2-1` vulnerável não foi gerada: depende do trial e de comandos com confirmação (seção 8 de `docs/preparacao.md`).

### Verificações gerais

| Verificação | Resultado |
| --- | --- |
| `pre-commit run --all-files` | Todos os hooks passaram (ruff, shellcheck, hadolint, actionlint, gitleaks e básicos) |
| `ruff check` e `ruff format --check` | Sem erro |
| `pytest` (app) | 11 testes, cobertura de 100% |
| `pytest` (relay) | 9 testes |
| `bandit -r src tools/xray-webhook-relay/relay` | Sem achado |
| `terraform fmt -check` e `validate` | Passaram |
| `helm lint --strict` | Passou |
| Testes no trial | Nenhum |

### Pendências, na ordem

1. Instalar a JFrog CLI e conferir com `--help` cada comando listado no bloqueio acima.
2. Seguir `docs/preparacao.md`: e-mail do trial, `terraform plan` e `apply`, passos manuais, claims do OIDC, variáveis e ambientes do GitHub.
3. Rodar `platform/check-trial.sh` e decidir o plano B da evidência.
4. Primeiro commit e push; testar `pr.yml`, depois a tag `v1.4.2` (lançamento, promoção para QA e deploy em kind).
5. Capturar o payload real do Xray e ajustar o parser do relay.
6. Gerar os dados da demo e revisar o roteiro.

## Atualização para a spec-final

Situação em 14/12/2026: o código das fases 0 a 7 foi escrito com a versão anterior da especificação. Esta rodada alinha o código à especificação marcada com a tag `spec-final`, uma fase por vez, no branch `atualiza-codigo`. Plano e tabela de comparação aprovados pelo usuário.

Decisões do usuário nesta rodada:

- Deploy continua em kind dentro do job; `ci/deploy.sh` genérico substitui `ci/deploy-kind.sh`.
- Chart publicado à mão na preparação, com a versão do `Chart.yaml`; essa versão vai para a variável `PYAPP_CHART_VERSION`.

Fato novo: a JFrog CLI 2.137.0 está instalada. Cada fase confere com `jf <comando> --help` as flags que usa.

### Fase 0: `.gitignore`

Feito: `.gitignore` cobre `sbom.cdx.json`, `pacotes-*.txt` e `mudancas.txt`, gerados pelo CI.

Verificações:

| Verificação | Resultado |
| --- | --- |
| `git check-ignore` dos três nomes | Ignorados |
| `pre-commit run --all-files` | Todos os hooks passaram (inclusive gitleaks) |

### Fase 2: Terraform

Feito:

- `platform/terraform/cleanup.tf`: quatro `artifactory_package_cleanup_policy` (Docker, PyPI e Generic de DEV, mais `pyapp-docker-cache-local`). Nenhuma em QA, PROD ou `pyapp-pypi-release-local`. Variáveis novas `cleanup_enabled` (padrão `false`), `cleanup_dev_days` (30) e `cleanup_cache_days` (14). Saída `cleanup_policies`.
- `oidc.tf`: papel `ci-cache-read` (leitura do ambiente `CACHE`) dado à identidade `reader` do PR; papel `ci-deploy` (leitura de QA e PROD) e identidade `deployer`, mapeada ao `deploy.yml`, com `ci-deps` + `ci-deploy`. O `ci-publish` não fala mais em chart.
- `repositories.tf`: `pyapp-helm-local` passou do ambiente DEV para `DEPS`.
- `docs/preparacao.md`: conferência e ativação das Cleanup Policies, publicação manual do chart e variável `PYAPP_CHART_VERSION`. `README.md` atualizado.

Decisões:

- Atributos conferidos no schema do provider artifactory 12.11.14 (`terraform providers schema -json`). O provider não combina idade com `keep_last_n_versions`; as políticas usam só idade (`created_before_in_days`). Um mínimo de versões guardadas, como a §9 sugere, fica para conferir no trial.
- A API cria a política inativa: o primeiro `apply` usa `cleanup_enabled=false` e um segundo `apply` liga as políticas.
- O chart foi para o ambiente `DEPS` porque nenhuma identidade de CI publica nele (publicação manual) e todas já leem esse ambiente. Assim a identidade de deploy lê só QA, PROD e `DEPS`, sem acesso a DEV.
- `ci-deps` tem `DEPLOY_CACHE_REPOSITORY`, que vale para cache de remotes e não dá escrita no `pyapp-helm-local`, que é local.

A conferir no `plan` e no trial: prefixo exigido na chave de política de projeto; se `included_projects` é aceito em política de projeto; se o `apply` aceita `enabled=true` depois da criação.

Verificações:

| Verificação | Resultado |
| --- | --- |
| `terraform fmt -check` | Passou |
| `terraform validate` | Passou |
| `pre-commit run --all-files` | Todos os hooks passaram |
| Testes no trial | Nenhum: sem `plan` nem `apply` |

### Fase 3: imagem

Feito:

- `ci/build-image.sh`: aceita `CACHE_EXPORT` (padrão `1`; só `0` ou `1`). O cache do BuildKit é sempre lido; o `--cache-to` só entra com `CACHE_EXPORT=1`. O PR vai usar `0`.
- `ci/publish-image.sh`: o SBOM CycloneDX passou a ser obrigatório. Sai em `sbom.cdx.json` (ignorado pelo Git) e sobe para `pyapp-generic-dev-local/pyapp/<versão>/<N>/sbom.cdx.json`, com as propriedades `app.version` e `image.rev`. Se a CLI não tiver o formato, o script para com erro, em vez de pular o SBOM.

Decisões:

- Flags conferidas na JFrog CLI 2.137.0: `jf docker scan` tem `--project`, `--format` (com `cyclonedx`), `--fail` e `--sbom`; `jf rt upload` tem `--target-props`; `jf rt search` tem `--build`. As guardas `jf_require_flags` passaram contra a CLI instalada.
- O SBOM usa `--sbom` para listar todos os componentes, não só os vulneráveis. Sai sem `--project`: a ajuda diz que o CycloneDX só leva vulnerabilidades, não violações, e o portão já rodou no `jf docker scan --project=pyapp` anterior.
- O script confere que o arquivo é CycloneDX (`bomFormat`) antes de publicar.
- Correção fora do plano: o hook do shellcheck falhava no commit (SC1091) quando só um script de `ci/` estava em stage, porque não seguia o `ci/lib.sh`. Com `--all-files` passava. O hook ganhou `--external-sources` no `.pre-commit-config.yaml`.

Verificações:

| Verificação | Resultado |
| --- | --- |
| `shellcheck -x` dos dois scripts | Sem aviso |
| `jf_require_flags` contra a CLI 2.137.0 | Passou |
| `pre-commit run --all-files` | Todos os hooks passaram |
| Build e publicação da imagem | Não rodou: precisa do trial |

### Fase 4: CI de PR e lançamento

Feito:

- `pr.yml`: job novo `candidate-image`. Gera o wheel, constrói a imagem `pyapp:<versão>-pr<número>` com `CACHE_EXPORT=0` e `IMAGE_REV=pr<número>` pelo `ci/build-image.sh` e roda `jf docker scan --project=pyapp`. Se a política barrar, o job falha. Nada é publicado: sem push, upload ou build info. Usa a identidade OIDC de leitura, que lê o cache pelo papel `ci-cache-read` da fase 2.
- `release.yml`, na ordem do anexo B: testes e wheel → imagem (varredura, push, propriedades e SBOM) → upload de wheel, lock e relatórios → `finalize-build.sh`. Se o Xray barrar a imagem, nada sobe. Saíram o passo do chart e o `setup-helm`.
- `ci/publish-chart.sh`: usa a `version` do `Chart.yaml`, roda à mão e recusa publicar uma versão que já existe em `pyapp-helm-local`. No fim, mostra o comando de `gh variable set PYAPP_CHART_VERSION`.
- `deploy/helm/pyapp/Chart.yaml`: versão própria `1.0.0`, sem `appVersion`. O rótulo `app.kubernetes.io/version` virou `helm.sh/chart`, porque a versão da imagem vem do digest.
- `.claude/settings.json`: `ask` para os scripts que gravam no trial (`publish-chart`, `publish-image`, `finalize-build`, `promote`, `deploy`, `deploy-kind`, `rebuild` e `platform/check-trial.sh`). Antes, rodar um script escapava das regras de `jf` e `helm`. O `jq` tirou as linhas em branco da lista.
- `README.md` atualizado.

Decisões:

- `disable-auto-build-publish: "true"` em todos os `setup-jfrog-cli`, inclusive no job novo. O `frogbot-scan.yml` e o job `frogbot` do PR não usam essa action.
- A imagem candidata tem nome local, sem registro (`pyapp:<versão>-pr<n>`), para não haver push por engano.
- Transitório até a fase 5: o `ci/deploy-kind.sh` ainda pede o chart com `--version "$APP_VERSION"`, que não existe mais. A fase 5 troca pelo `ci/deploy.sh` com `CHART_VERSION`.

Verificações:

| Verificação | Resultado |
| --- | --- |
| actionlint (pre-commit) | Sem aviso |
| `shellcheck -x ci/publish-chart.sh` | Sem aviso |
| `helm lint --strict` e `helm template` com digest de exemplo | Passaram; sem digest, falha como esperado |
| `pre-commit run --all-files` | Todos os hooks passaram |
| Workflows e publicação do chart | Não rodaram: precisam do GitHub e do trial |

### Fase 5: promoção, deploy e volta de versão

Feito:

- `ci/promote.sh`: devolve a tag promovida na saída `tag` (anexo G), no lugar de `image_tag`.
- `ci/deploy.sh <qa|prod> <X.Y.Z-N>` (anexo H): substitui o `ci/deploy-kind.sh`, com histórico preservado pelo `git mv`. Lê o digest da tag no repositório do ambiente e implanta o chart na versão `CHART_VERSION` (variável `PYAPP_CHART_VERSION`). Mantém o pull secret criado de arquivo temporário e os testes de ambiente: `/health`, `/version` com a tag e a imagem em execução igual a `repositório@digest`.
- `promote.yml`: sem `rollback_tag`; `build_number` passou a ser obrigatório; `CHART_VERSION` no `env`; o deploy usa `steps.promo.outputs.tag` e o `ci/deploy.sh`.
- `deploy.yml` novo (`pyapp-deploy`): `workflow_dispatch` com `ambiente` e `tag`, ambiente do GitHub (PROD pede aprovação também para voltar versão), `setup-jfrog-cli` com `disable-auto-build-publish: "true"`, kind no job e `ci/deploy.sh`. Usa a identidade OIDC `deployer` da fase 2.
- `.claude/settings.json` e `README.md` sem referências ao `deploy-kind.sh`.

Decisões:

- O destino continua kind dentro do job, por escolha do usuário. A volta de versão pelo `pyapp-deploy` implanta o digest anterior num cluster novo: mostra o fluxo (tag anterior, digest, nada reconstruído), mas não a troca num cluster vivo.
- Os testes de ambiente ficaram no `ci/deploy.sh`, e não num passo do workflow, para valer igual na promoção e no deploy manual.
- O login do Helm no registro fica dentro do script, com `--password-stdin`, como antes. O anexo H faz esse login no workflow; o efeito é o mesmo.

Verificações:

| Verificação | Resultado |
| --- | --- |
| `shellcheck -x` de `ci/deploy.sh` e `ci/promote.sh` | Sem aviso |
| `helm lint --strict` com digest de exemplo | Passou |
| actionlint e `pre-commit run --all-files` | Todos os hooks passaram |
| Promoção, deploy e volta de versão | Não rodaram: precisam do GitHub e do trial |

### Fase 6: rebuild

Feito: `ci/rebuild.sh` grava a comparação de pacotes com os nomes do anexo D, na raiz e ignorados pelo Git (fase 0): `pacotes-ref.txt`, `pacotes-cand.txt` e `mudancas.txt`. O arquivo publicado em `pyapp-generic-dev-local/pyapp/<versão>/<N>/` passou de `changes.txt` para `mudancas.txt`.

Sem outra mudança: o `rebuild.yml` já atendia à especificação nova. Ele dispara o `pyapp-promote` para QA, que agora implanta pelo `ci/deploy.sh` da fase 5. Continua pendente capturar um payload real do Xray para o parser do relay.

Verificações:

| Verificação | Resultado |
| --- | --- |
| `shellcheck -x ci/rebuild.sh` | Sem aviso |
| `jf_require_flags` de `rt download --flat` e `rt search --build` contra a CLI 2.137.0 | Passou |
| `pytest` do relay | 9 testes passaram |
| `pre-commit run --all-files` | Todos os hooks passaram |
| Rebuild no trial | Não rodou |

### Fase 7: documentos da demo

Feito:

- `docs/preparacao.md`, seção 8: tabela das quatro cenas da §10 e os nove passos para prepará-las (1.4.2-1 em PROD, 1.4.3-1 em QA, commit da 1.5.0 em `main` sem tag, com o PR validado pelo job `candidate-image`, e PR vulnerável aberto). Cada passo que muda algo fora da pasta está marcado "com confirmação". Ganhou uma conferência rápida das cenas antes da demo.
- `docs/preparacao.md`, seção 9: checklist da §11 nova, com `PYAPP_CHART_VERSION`, chart publicado, Cleanup Policies ligadas, volta de versão testada com o `pyapp-deploy` em QA e as quatro cenas.
- `docs/roteiro-demo.md`: bloco 3 com a tag `v1.5.0` ao vivo e o SBOM; bloco 4 com a imagem do PR reprovada; bloco 6 com a `1.4.3-1` barrada, a `1.5.0-1` aprovada e a volta de versão pelo `pyapp-deploy`; bloco 7 com o `mudancas.txt`; bloco 8 com as Cleanup Policies. Continua marcado como **rascunho para revisão humana**.
- `docs/consultas.md`: conferido, sem referência a nome que mudou.

Decisões:

- Passo 4: os locks vulneráveis entram por commit em `main` antes da tag `v1.4.2`, porque o lançamento e o rebuild leem os locks da tag. A especificação não diz onde fica esse commit.
- Passo 3 explica por que o rebuild fica desligado: o `rebuild.yml` também dispara quando o `requirements.lock` muda em `main`, o que acontece nos passos 4, 7 e 8.
- Passo 7 mantém `"1.4.2"` em `config/supported-versions.json` ao incluir `"1.5.0"`, para o rebuild do bloco 7 achar a 1.4.2.

Verificações:

| Verificação | Resultado |
| --- | --- |
| `pre-commit run --all-files` | Todos os hooks passaram |
| Verificação geral do branch: ruff, `pytest` (11 testes, cobertura de 100%), Bandit, `terraform fmt -check` e `validate`, `helm lint --strict` | Tudo passou |
| Cenas no trial | Não preparadas: exigem `terraform apply`, tags, push e workflows, com confirmação |

### Merge, push e workflows desligados

Em 14/12/2026, a pedido do usuário:

- Merge do `atualiza-codigo` em `main` por avanço direto (`ec1a838`) e branch local apagado.
- Primeiro push de `main` para `loonar-git/jfrog-usecases`; o `main` remoto não existia. Nenhum workflow rodou com o push. A tag `spec-final` ficou só na máquina local.
- `pyapp-frogbot-scan` e `pyapp-image-rebuild` desligados no GitHub (`gh workflow disable`), porque os agendamentos falhariam sem o trial e as variáveis. Religar o Frogbot está em `docs/preparacao.md`, seção 5; o rebuild só religa no bloco 7.

### Pendências, na ordem (atualizadas)

1. Conferir com `--help` os comandos da JFrog CLI ainda sem guarda: `jf pip-config`, `jf pip install`, `jf audit`, `jf docker push`, `jf rt set-props`, `jf rt build-collect-env`, `jf rt build-add-git`, `jf rt build-publish`, `jf build-scan` e `jf evd`.
2. Seguir `docs/preparacao.md`: e-mail do trial, `terraform plan` e `apply` (conferindo os pontos das Cleanup Policies), passos manuais, chart publicado, claims do OIDC, variáveis e ambientes do GitHub.
3. Rodar `platform/check-trial.sh` e decidir o plano B da evidência.
4. Testar `pr.yml` (inclusive `candidate-image`), lançamento, promoção, deploy e volta de versão; religar o `pyapp-frogbot-scan`.
5. Capturar o payload real do Xray e ajustar o parser do relay.
6. Preparar as quatro cenas e revisar o roteiro.

### Documentação para uso por fork

Em 14/12/2026, a pedido do usuário: o projeto passa a ser usado em demonstrações. Cada apresentador faz um fork e prepara a demo na própria cópia, com um trial da JFrog próprio.

Feito:

- `docs/preparacao.md`: seção 0 nova, "Seu fork do projeto": criar o fork (`gh repo fork --clone --default-branch-only`), fixar o fork como repositório padrão do `gh` (`gh repo set-default`), ligar o Actions e desligar os agendados no fork, conferir o ponto de partida (1.4.2, sem tags `v*`), trocar `GH_REPO`, `github_repository` e o token do relay pelo fork, usar trial próprio, quando sincronizar com o original e como repetir a demo. O texto de abertura, a seção 5, o passo 3 da seção 8 e o checklist passaram a falar do fork. Saiu do registro a linha dos workflows desligados no original, que continua nesta página.
- `README.md`: seção "Usar em uma demonstração" no topo, lista de documentos, situação atual e tabela de ferramentas sem o estado de uma máquina específica. "Passos manuais pendentes" virou "Passos manuais", começando pelo fork.
- `config/env.example` e `platform/terraform/terraform.tfvars.example`: comentário dizendo que o repositório é o fork.

Decisões:

- A numeração das seções do `docs/preparacao.md` foi mantida (fork na seção 0), porque o roteiro, o README e esta página citam as seções pelo número.
- Flags do `gh` conferidas com `--help` (gh 2.106.1): `repo fork` tem `--clone`, `--default-branch-only`, `--org` e `--fork-name`; `repo set-default` tem `--view`.
- O repositório original é privado. O guia avisa que o fork depende de a organização permitir fork de repositório privado e que revisores obrigatórios no ambiente `prod` exigem plano pago do GitHub em repositório privado.

### Guias para os participantes da demonstração

Em 14/12/2026, a pedido do usuário: o repositório de referência ficou público, e o projeto passa a servir de base para os participantes reproduzirem a demonstração no próprio ambiente.

Feito:

- `docs/demo.md` novo: começa pelo fork (antes na seção 0 do `docs/preparacao.md`), manda para o `docs/preparacao.md` e traz, bloco a bloco, os arquivos para abrir ou editar e os comandos de cada slide do "Guia de demonstração da Plataforma JFrog". Comandos que mudam o ambiente estão marcados.
- `docs/preparacao.md`: escrito para o participante, não para o apresentador. A seção 0 virou "Antes desta página" (conferência do fork, valores do fork, trial próprio e sincronização). Sem referências à data do trial do apresentador, a `docs/progresso.md`, à criação de `ci/evidence.sh` ou ao ajuste do parser; o passo 9 da seção 8 aponta para o bloco 7 do `docs/demo.md`. A numeração das seções foi mantida.
- `README.md` reescrito para o público da apresentação: o que a demonstração mostra, como preparar o ambiente (ferramentas, depois `docs/demo.md`), app local, segredos, estrutura, documentos e limites do trial. Saíram a descrição das fases de criação, a situação do desenvolvimento e a configuração interna.

Decisões:

- O `docs/demo.md` cita os slides pelo nome e pelo número do bloco, sem link: o `.pptx` não está no Git (2,5 MB, acima do limite de 500 KB do hook).
- Comandos do `gh` conferidos com `--help` (gh 2.106.1): `run list --workflow --json number,headBranch`, `run rerun --failed`, `pr checks`, `repo fork`, `repo set-default`.
- `docs/roteiro-demo.md` continua como material do apresentador, fora da lista de documentos do README.
