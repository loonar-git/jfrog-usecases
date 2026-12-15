# Preparação do ambiente e da demo

Este guia prepara o seu ambiente para reproduzir a demonstração da Plataforma JFrog. Ele vem depois do fork do projeto, descrito no [docs/demo.md](demo.md), seção "Antes de começar". Quando o checklist da seção 9 estiver completo, volte ao `docs/demo.md` e siga os blocos da apresentação.

Você trabalha no **seu fork** e no **seu trial da JFrog**. Todos os comandos deste guia agem sobre o fork, nunca sobre o repositório original `loonar-git/jfrog-usecases`. Os comandos que mudam algo no trial, no GitHub ou no Git remoto (`terraform apply`, `gh variable`, `gh workflow`, `git push`, tag) estão indicados: confira cada um antes de rodar. Anote datas e valores escolhidos na tabela da seção 10.

Nos exemplos, `<dono>/<repo>` é o seu fork, por exemplo `fulano/jfrog-usecases`, e `<servidor>.jfrog.io` é o endereço do seu trial.

## 0. Antes desta página

Confira se o fork está pronto, como pede o `docs/demo.md`:

- `gh repo set-default --view` mostra o seu fork.
- GitHub Actions ligado no fork e `pyapp-frogbot-scan` e `pyapp-image-rebuild` desligados (`gh workflow list --all`).
- App na versão 1.4.2, `config/supported-versions.json` com `["1.4.2"]` e nenhuma tag `v*` no fork.

Em todo lugar que pede o repositório GitHub, use o fork:

| Onde | Valor |
| --- | --- |
| `.env` (`GH_REPO`) | `<dono>/<repo>` |
| `platform/terraform/terraform.tfvars` (`github_repository`) | `<dono>/<repo>`: os mapeamentos OIDC só aceitam tokens de workflows desse repositório |
| Relay do webhook (`GH_REPO` e token fine-grained, seção 7) | `<dono>/<repo>`, com o token restrito ao fork |

Use um trial só seu. O Terraform cria o projeto `pyapp` e repositórios com nomes fixos (`pyapp-*`); dois forks no mesmo trial disputariam os mesmos recursos.

Para trazer melhorias do repositório original, sincronize o fork (botão Sync fork ou `git pull upstream main`) **antes** de preparar as cenas da seção 8. Depois disso, não sincronize: a preparação já mudou o `main` do fork.

## 1. Antes de tudo

1. Peça à JFrog um trial Enterprise X e verifique o e-mail da conta. O Launcher pede isso "para liberar acesso total" e, sem ele, recursos podem falhar sem explicação.
2. Confira a validade do trial. Se ele vencer antes da data em que você vai usar o ambiente, peça extensão à JFrog ou recrie o ambiente com o Terraform num trial novo.
3. Instale as ferramentas: `scripts/install-prerequisites.sh` (Ubuntu ou Debian, nativo ou WSL; veja o `README.md`).
4. Crie o `.env` a partir de `config/env.example`, com `GH_REPO` do fork, e rode `jf login`.

## 2. Plataforma como código

O Terraform usa um token de administrador só na sessão do shell, nunca em arquivo.

```bash
export JFROG_URL=https://<servidor>.jfrog.io
read -rs JFROG_ACCESS_TOKEN && export JFROG_ACCESS_TOKEN      # cole o token; não aparece na tela
cp platform/terraform/terraform.tfvars.example platform/terraform/terraform.tfvars   # github_repository = "<dono>/<repo>" (o fork)
terraform -chdir=platform/terraform init
terraform -chdir=platform/terraform plan -out=tfplan
terraform -chdir=platform/terraform apply tfplan              # pede confirmação
```

Confira no `plan`, antes do `apply`:

- O nome dos ambientes customizados do projeto (`pyapp-QA`, `pyapp-DEPS`, `pyapp-CACHE`). Se a plataforma usar outro formato, ajuste `local.env` em `platform/terraform/project.tf`.
- O ciclo de vida `DEV → pyapp-QA → PROD`. Na plataforma, cada ambiente do projeto também é um estágio: o `pyapp-QA` nasce do ambiente customizado, e DEV e PROD são globais. Se o provider recusar o ciclo, monte-o na tela Stages & Lifecycle.
- As Cleanup Policies (`pyapp-cleanup-*`): só nos repositórios de DEV e no `pyapp-docker-cache-local`, nunca em QA, PROD e `pyapp-pypi-release-local`. Confira se a plataforma aceita o nome com o prefixo do projeto. Numa política de projeto, o provider exige `included_projects` vazio.

As Cleanup Policies nascem inativas, porque a API recusa criar política ativa. Depois do primeiro `apply`, confira na tela Cleanup Policies os critérios disponíveis no trial (idade, último download e versões a manter) e ligue as políticas com um segundo `apply`, com confirmação:

```bash
terraform -chdir=platform/terraform apply -var cleanup_enabled=true   # pede confirmação
```

O provider não deixa combinar idade com `keep_last_n_versions`. As políticas usam só idade: 30 dias em DEV e 14 no cache (`cleanup_dev_days` e `cleanup_cache_days`).

## 3. Passos que o Terraform não cobre

| Passo | Onde | Detalhe |
| --- | --- | --- |
| Enforce Strict Tag Overwrite | Administration → Artifactory Settings → Packages Settings, seção "Docker, OCI, HelmOCI" | Liga a imutabilidade de tags. O `pyapp-docker-cache-local` continua regravável pelo papel `ci-cache`. |
| Chave `pyapp-rb` | Administration → Keys Management | Par de chaves para assinar o Release Bundle. Se precisar gerar o par na sua máquina para enviar, gere numa pasta temporária fora do repositório e apague a chave privada logo depois do envio (`shred -u`). Ela nunca entra no Git. |
| Frogbot | Documentação do Frogbot v3 | O Terraform cria o `pyapp-frogbot`, indexado e com Deploy para o PR. Mesmo assim, o trial responde 403 ao envio dos resultados do Frogbot: a partir da 3.7 ele pede token com Xray Admin e Catalog Admin, e o Catalog está bloqueado no trial. Por isso o passo do Frogbot nos workflows tem `continue-on-error` e só deixa um aviso; os portões do PR são o `jf audit` e o `candidate-image`. |
| Claims do token OIDC | GitHub Actions | Veja a seção 4 antes de confiar nos mapeamentos. |
| Chart Helm em `pyapp-helm-local` | Máquina local, com `.env` e token de quem publica | Seção 5. O CI não publica o chart. |
| Variáveis e ambientes do GitHub | GitHub | Seção 5. |
| MCP Server da JFrog | Integrations → MCP Server → Set Up | Configure no Claude Code e teste a pergunta do bloco 8 do `docs/demo.md`. |

## 4. Conferir as claims do token OIDC

Os mapeamentos em `platform/terraform/oidc.tf` casam `repository` e `job_workflow_ref` com o curinga `@refs/**`. A ref muda conforme o evento (`refs/heads/main`, `refs/tags/v1.4.2`, `refs/pull/<número>/merge`). No trial, `*` não atravessa `/` e `**` atravessa: com `@*`, a troca do token falha com 403. Confira num token real:

1. Num branch de teste, adicione temporariamente a um workflow um passo que imprime só as claims (o payload), nunca o token:

   ```yaml
   - name: OIDC claims (temporary)
     run: |
       T=$(curl -fsS -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" "$ACTIONS_ID_TOKEN_REQUEST_URL" | jq -r .value)
       cut -d. -f2 <<<"$T" | tr '_-' '/+' | base64 -d 2>/dev/null | jq '{repository, workflow_ref, job_workflow_ref, ref, event_name}'
   ```

2. Compare com `claims_json` dos mapeamentos. Para testar a troca do token sem mudar nada, rode `gh workflow run pyapp-deploy -f ambiente=qa -f tag=0.0.0-1`: o passo `setup-jfrog-cli` deve passar e o deploy deve parar em `pyapp:0.0.0-1: not found`. Um `403 Forbidden` no `setup-jfrog-cli` indica claim que não casa.
3. Remova o passo temporário.

## 5. GitHub: variáveis e ambientes

```bash
gh variable set JF_URL --body "https://<servidor>.jfrog.io"
gh variable set JF_HOST --body "<servidor>.jfrog.io"
gh variable set JF_OIDC_PROVIDER --body "github-pyapp"
gh variable set PYAPP_CHART_VERSION --body "<versão do Chart.yaml publicada>"
```

`PYAPP_BASE_DIGEST` não é criada aqui: o GitHub recusa variável vazia, e variável ausente vale como vazia. Sem ela, o build usa o digest atual da base. Ela só existe durante a preparação dos dados da demo (seção 8).

`PYAPP_CHART_VERSION` diz qual versão do chart o `promote.yml` e o `deploy.yml` implantam. A versão do chart é a do `deploy/helm/pyapp/Chart.yaml` e não segue a do app. Para publicar, com confirmação, porque grava no trial:

```bash
set -a; source .env; set +a                     # JF_HOST
export JF_USER=<seu usuário>; read -rs JF_TOKEN && export JF_TOKEN   # token não aparece na tela
./ci/publish-chart.sh                           # helm package e helm push da versão do Chart.yaml
```

Mudou o chart? Suba a `version` do `Chart.yaml`, publique de novo e atualize `PYAPP_CHART_VERSION`. Uma versão publicada não é regravada.

Ambientes, em Settings → Environments:

- `qa`: sem aprovação.
- `prod`: revisores obrigatórios com quem tem o papel Release Manager. Fork público tem revisores obrigatórios em qualquer plano do GitHub; num fork privado, eles exigem plano pago.

Nenhum segredo do GitHub é necessário para os workflows: todos autenticam por OIDC.

Os workflows agendados `pyapp-frogbot-scan` (diário) e `pyapp-image-rebuild` (semanal) estão desligados no fork desde o `docs/demo.md`. Depois das variáveis e do Terraform, religue o Frogbot. O rebuild fica desligado até o bloco 7 da demonstração:

```bash
gh workflow list --all                    # confira o estado
gh api -X PUT 'repos/{owner}/{repo}/actions/workflows/frogbot-scan.yml/enable'
```

Num fork, o GitHub marca os workflows como `disabled_fork`, e `gh workflow enable <nome>` responde "could not find any workflows named ...". A chamada da API pelo arquivo do workflow funciona em qualquer estado.

## 6. Teste do trial: `platform/check-trial.sh`

```bash
platform/check-trial.sh     # pergunta antes de gravar e antes de apagar os dados de teste
```

Anote o resultado de `reports/check-trial-*.md` na seção 10. Como ler:

- Passo 1 (evidência assinada) falhou: o seu trial não cria evidência. No bloco 5, mostre o build info e o Release Bundle, e trate a evidência como recurso do Enterprise+.
- Passo 1 passou: o trial cria evidência, mas o projeto ainda não a gera nos pipelines. O bloco 5 segue com build info e Release Bundle.
- Passo 2 (promoção por cópia e status) falhou: o `pyapp-promote` não vai funcionar no seu trial. Registre o erro e avise os mantenedores do repositório original.
- O teste não cobre a cópia da imagem (`jf rt docker-promote`), porque ainda não há imagem: ela é conferida na primeira promoção para QA, no lançamento da `v1.4.2` (seção 8).

## 7. Relay do webhook do Xray

O webhook do Xray aceita cabeçalhos personalizados (`headers` em `xray_webhook`), mas não corpo personalizado. O GitHub exige corpo próprio em `repository_dispatch`, então o relay continua necessário. Hospedagem: contêiner na sua máquina, exposto por túnel temporário.

Faça esta seção **depois do passo 5 da seção 8**: o teste precisa de uma imagem com violação em QA, como a `1.4.3-1`.

1. Gere o segredo compartilhado só no shell, **em duas linhas**. Numa linha só (`export A=$(…) B="$A"`), o shell expande `$A` antes de defini-lo, o Terraform recebe outro valor e o relay responde 401 ao Xray:

   ```bash
   export RELAY_SECRET=$(openssl rand -hex 24)
   export TF_VAR_relay_secret="$RELAY_SECRET"
   ```

2. Suba em modo de registro, que só grava o payload e não dispara nada no GitHub. O script imprime o `relay_url`:

   ```bash
   tools/xray-webhook-relay/run-demo.sh log
   ```

3. Aplique o Terraform com o endereço impresso (pede confirmação). O plano mostra a criação do webhook `pyappRebuildRelay` e a alteração da política `pyapp-security-prod`; a watch `pyapp-prod` não pode aparecer:

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=false \
     -var relay_url='https://<endereço impresso>.trycloudflare.com/xray'
   ```

4. Provoque uma violação **sem usar a watch `pyapp-prod`**: violação que já existe não gera webhook de novo, e a da `pyapp-prod` fica para o bloco 7. Crie uma watch temporária no `pyapp-docker-qa-local` com a política `pyapp-security-prod` e aplique-a ao conteúdo existente (grava no trial). Ela precisa de uma imagem com violação em QA, como a `1.4.3-1` da seção 8:

   ```bash
   jf xr curl -s -X POST "/api/v2/watches?projectKey=pyapp" -H 'Content-Type: application/json' -d '{
     "general_data": {"name": "pyapp-relay-test", "description": "Temporary: relay payload capture", "active": true},
     "project_resources": {"resources": [{"type": "repository", "name": "pyapp-docker-qa-local", "bin_mgr_id": "default",
       "repo_type": "local", "filters": [{"type": "regex", "value": ".*"}]}]},
     "assigned_policies": [{"name": "pyapp-security-prod", "type": "security"}]}'
   jf xr curl -s -X POST "/api/v1/applyWatch?projectKey=pyapp" -H 'Content-Type: application/json' \
     -d '{"watch_names": ["pyapp-relay-test"], "date_range": {"start_date": "2026-01-01T00:00:00Z", "end_date": "2099-01-01T00:00:00Z"}}'
   docker logs --since 5m pyapp-xray-relay | grep -v /health    # esperado: POST /xray 202 e "captured payload"
   ```

   O webhook chega em segundos, às vezes duas vezes com o mesmo alerta. Um alerta traz todas as violações da watch.
5. Confira o payload em `tools/xray-webhook-relay/captures/` (fora do Git) com o parser, e apague a watch temporária:

   ```bash
   (cd tools/xray-webhook-relay && python3 -I -c 'import json,sys,glob; sys.path.insert(0,"."); from relay.parser import extract_event; print(extract_event(json.load(open(sorted(glob.glob("captures/*.json"))[-1]))))')
   jf xr curl -s -X DELETE "/api/v2/watches/pyapp-relay-test?projectKey=pyapp"
   ```

   O esperado é um `Event` com a versão do app, as CVEs e `package` vazio ou com o nome de uma biblioteca. Se vier `None`, o formato mudou em relação à fixture real `tests/fixtures/xray-violation.real.json`: use o disparo manual do bloco 7 e avise os mantenedores do repositório original, com o payload anonimizado.
6. Desfaça até o dia da demo: remova o webhook e pare o relay.

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=false -var relay_url=''
   docker rm -f pyapp-xray-relay pyapp-relay-tunnel
   ```

7. Para o modo de envio, no bloco 7: crie um token fine-grained do GitHub só com Contents: write no seu fork. Os comandos estão no `docs/demo.md`, bloco 7.
8. Reserva: disparo manual do `pyapp-image-rebuild`.

O endereço do túnel muda a cada execução. Reaplique o Terraform com o novo `relay_url` no dia da demo.

## 8. Dados da demo (spec §10)

A demonstração precisa de quatro cenas prontas antes de começar:

| Cena | Bloco | Como fica pronta |
| --- | --- | --- |
| Build ao vivo | 3 | Commit da 1.5.0 em `main`, sem a tag |
| PR barrado e imagem do PR reprovada | 4 | PR aberto com a biblioteca vulnerável |
| Promoção barrada | 6 | `1.4.3-1` em QA, com violação |
| Rebuild automático | 7 | `1.4.2-1` em PROD, com base antiga e biblioteca vulnerável |

Com o bloqueio ligado, os portões barrariam as versões vulneráveis. Por isso o bloqueio é desligado e religado de forma explícita e registrada. **Cada comando que muda o trial, o GitHub ou o Git remoto (`terraform apply`, `gh`, `git push`, tag, workflow) pede confirmação de quem executa.** Registre na seção 10 cada passo, os valores escolhidos e a data.

1. **Biblioteca:** rode `jf audit --project=pyapp --requirements-file=requirements-dev.lock` com versões antigas do urllib3 (ou de outra dependência do app) e escolha uma com CVE High ou maior e versão de correção dentro das faixas do `pyproject.toml`.
2. **Base antiga:** escolha o digest de uma tag de patch antiga da mesma linha, como `python:3.13.<patch antigo>-slim`, puxada por `pyapp-docker`:

   ```bash
   docker buildx imagetools inspect <JF_HOST>/pyapp-docker/python:3.13.<patch>-slim
   ```

3. **Portões em modo aviso e rebuild parado** (com confirmação; o `pyapp-image-rebuild` já está desligado desde o fork, confira com `gh workflow list --all`). As políticas continuam gerando violações, mas não barram. A agenda e os merges em `main` (o `rebuild.yml` também dispara quando o `requirements.lock` muda em `main`) não geram imagem nova antes da hora:

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=false -var prod_watch_active=false
   gh workflow disable pyapp-image-rebuild
   ```

   Use `-var` em todo `plan` e `apply` da preparação, ou exporte `TF_VAR_xray_block=false` e `TF_VAR_prod_watch_active=false` **desde que o `terraform.tfvars` não defina essas duas variáveis**: o `terraform.tfvars` vale mais que `TF_VAR_*`, e só `-var` vale mais que ele. Um apply sem os valores volta ao padrão (`true`) e religa o bloqueio. Por isso o `terraform.tfvars.example` não traz essas duas variáveis: não as acrescente ao seu `terraform.tfvars`. Confira no Xray:

   ```bash
   jf xr curl -sS /api/v2/policies/pyapp-security | jq -c '.rules[].actions'   # esperado: {}
   ```

   Se vier `{"fail_build":true}`, rode o apply de novo com `-var xray_block=false`.

4. **1.4.2-1 em PROD** (com confirmação a cada comando externo). Gere os dois locks com a versão vulnerável, faça o commit, preencha `PYAPP_BASE_DIGEST` com o digest antigo e crie a tag `v1.4.2`:

   ```bash
   source ci/lib.sh
   # JF_HOST, JF_USER e JF_TOKEN no shell; a URL com o token não vai para o lock (--no-emit-index-url).
   # JF_USER é o nome de usuário da plataforma (o fim do campo "sub" do token), não o e-mail:
   # com o e-mail, o índice responde 401 e o pip-compile, em --quiet, diz só "from versions: none".
   # Token: reaproveite o do Terraform (export JF_TOKEN="$JFROG_ACCESS_TOKEN") ou digite
   # read -rs JF_TOKEN numa linha sozinha: colado junto com o bloco, o read lê a linha seguinte.
   PIP_INDEX_URL=$(pypi_index_url); export PIP_INDEX_URL
   compile_runtime_lock requirements.lock --upgrade-package '<biblioteca>==<versão vulnerável>'
   compile_dev_lock requirements-dev.lock --upgrade-package '<biblioteca>==<versão vulnerável>'
   unset PIP_INDEX_URL
   git commit -am "demo: locks da 1.4.2 com <biblioteca> <versão vulnerável>"
   git push origin main
   gh variable set PYAPP_BASE_DIGEST --body "sha256:<digest antigo>"
   git tag v1.4.2 && git push origin v1.4.2       # pyapp gera 1.4.2-1 e promove para QA
   ```

   Depois, promova para PROD pelo `pyapp-promote` (alvo `prod`, com aprovação do Release Manager no ambiente `prod`).
5. **1.4.3-1 em QA** (com confirmação). Mude só a versão para 1.4.3 no `pyproject.toml`, com os mesmos locks vulneráveis, e crie a tag `v1.4.3`. O lançamento a deixa em QA. **Não promova:** ela é a promoção barrada do bloco 6.

   ```bash
   git commit -am "demo: versão 1.4.3 com os locks vulneráveis"
   git push origin main
   git tag v1.4.3 && git push origin v1.4.3
   ```

6. **Volta ao normal** (com confirmação). A watch de PROD e o rebuild continuam desligados:

   ```bash
   gh variable delete PYAPP_BASE_DIGEST       # ausente = digest atual da base
   terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=false
   ```

7. **1.5.0 pronta para o bloco 3** (com confirmação). Num branch a partir de `main`: faça uma mudança visível no app (por exemplo, o `/version` passa a mostrar também a versão do Python, com `platform.python_version()`, e o teste correspondente em `tests/test_app.py`), mude a versão para 1.5.0, refaça os locks com `--upgrade` (sem a versão vulnerável) e inclua `"1.5.0"` em `config/supported-versions.json`, mantendo `"1.4.2"`. Abra um PR: o job `candidate-image` do `pyapp-pr` confirma que a imagem passa no Xray. Faça o merge **sem criar a tag**; a tag `v1.5.0` sai ao vivo no bloco 3. Antes do merge, confirme que o `pyapp-image-rebuild` está desligado (`gh workflow list --all`): ele dispara em todo push em `main` que muda o `requirements.lock`.
8. **PR vulnerável** (com confirmação). Num branch a partir de `main`, troque a biblioteca pela versão vulnerável nos dois locks (`--upgrade-package '<biblioteca>==<versão vulnerável>'`) e abra o PR. Com o bloqueio ligado, o `jf audit` do job `checks` e o job `candidate-image` falham. O job `frogbot` não reprova: o trial recusa o envio dos resultados (403) e o job só deixa um aviso. Deixe o PR aberto, sem merge; na demo, rode os jobs de novo para mostrar ao vivo.
9. **Na demonstração, bloco 7:** o rebuild e a watch de PROD só são ligados ao vivo. Os comandos estão no `docs/demo.md`, bloco 7.

Conferência rápida das cenas antes da demo:

- `1.4.2-1` em `pyapp-docker-prod-local` e `1.4.3-1` em `pyapp-docker-qa-local` (aba Packages).
- `main` com versão 1.5.0 no `pyproject.toml` e sem a tag `v1.5.0` (`git ls-remote --tags origin`).
- PR vulnerável aberto, com os jobs `checks` e `candidate-image` reprovados.
- `xray_block=true`, `prod_watch_active=false` e `pyapp-image-rebuild` desligado.

## 9. Checklist (spec §11)

- [ ] Fork pronto, como pede o `docs/demo.md`: `gh repo set-default` apontando para ele, Actions ligado e agendados desligados.
- [ ] `GH_REPO` e `github_repository` com o nome do fork; trial próprio.
- [ ] E-mail da conta do trial verificado e validade do trial conferida.
- [ ] Terraform aplicado e passos da seção 3 feitos; Cleanup Policies ligadas.
- [ ] Claims do token OIDC conferidas.
- [ ] `platform/check-trial.sh` executado e resultado registrado.
- [ ] Variáveis e ambientes do GitHub criados, inclusive `PYAPP_CHART_VERSION`; revisores do `prod` confirmados.
- [ ] `pyapp-frogbot-scan` religado; `pyapp-image-rebuild` desligado até o bloco 7.
- [ ] Relay hospedado e webhook testado com payload real; parser ajustado.
- [ ] Chart publicado em `pyapp-helm-local`; deploy testado pelo `pyapp-promote` em QA e volta de versão testada com o `pyapp-deploy` em QA.
- [ ] Quatro cenas da seção 8 prontas: 1.4.2-1 em PROD, 1.4.3-1 em QA, commit da 1.5.0 em `main` sem tag e PR vulnerável aberto.
- [ ] MCP Server configurado no Claude Code e pergunta do bloco 8 testada.
- [ ] Caches dos remotes aquecidos na véspera e, se for apresentar, execução completa gravada como reserva.

## 10. Registro

| Data | Passo | Valor escolhido ou resultado |
| --- | --- | --- |
| | | |

## 11. Valores de referência e problemas conhecidos

Resultados da preparação completa feita em 14 e 15/12/2026, num trial Enterprise X. Use-os para conferir o seu ambiente; os números de violação mudam conforme o banco do Xray.

| Item | Valor de referência |
| --- | --- |
| `check-trial.sh` | Passo 1 (evidência) falhou: "evidence deployment requires an Enterprise+ license". Passos 2 (promoção por cópia e status), 3 (Release Bundle assinado) e 4 (build-scan) passaram |
| Biblioteca vulnerável (8.1) | `urllib3==2.5.0`: CVE-2025-66418, CVE-2025-66471 e CVE-2026-21441, High, com correção dentro da faixa. O `requests` aceita `urllib3>=1.26,<3` |
| Base antiga (8.2) | `python:3.13.7-slim` (trixie, a mesma linha Debian da atual). Ela traz também CVEs do próprio Python 3.13.7, que o rebuild corrige ao trocar a base |
| Portão com o bloqueio ligado (8.6) | `jf build-scan` do build da `v1.4.3` acha violações (urllib3 2.5.0 entre elas) e falha com código 3. No modo aviso, a mesma varredura diz "No violations found": ela só mostra violações de regra com ação |
| PR vulnerável (8.8) | `checks` (`jf audit`) e `candidate-image` reprovados, cada um com 10 violações do urllib3 2.5.0, e alertas na aba Security |
| Payload do webhook (7) | Um alerta com todas as violações da watch (21 na `1.4.3-1`), enviado duas vezes. O relay faz um disparo por alerta e ignora o repetido |

| Sintoma | Causa | O que fazer |
| --- | --- | --- |
| O apply religou o Fail Build da `pyapp-security` | `xray_block` no `terraform.tfvars`, que vale mais que `TF_VAR_*` | Tire a variável do `terraform.tfvars` e use `-var` em todo apply (seção 8, passo 3) |
| `pip-compile` diz "from versions: none" | Índice respondendo 401: `JF_USER` com o e-mail, ou `read -rs` colado junto com outras linhas | Use o nome de usuário da plataforma e digite o `read -rs JF_TOKEN` numa linha sozinha |
| `pip-compile --upgrade` demora vários minutos | O pip-tools baixa todos os arquivos de cada versão para calcular os hashes | Espere; o resultado não muda. Prefira `--upgrade-package` quando der |
| `gh workflow enable` diz "could not find any workflows" | Workflow de fork no estado `disabled_fork` | `gh api -X PUT 'repos/{owner}/{repo}/actions/workflows/<arquivo>.yml/enable'` |
| Job `frogbot` com aviso de 403 | O trial recusa o envio dos resultados do Frogbot (seção 3) | Nada: o job não reprova o PR |
| Relay responde 401 ao Xray | `TF_VAR_relay_secret` diferente do `RELAY_SECRET` do relay | Exporte os dois em linhas separadas e reaplique o Terraform (seção 7) |
| Merge em `main` disparou o rebuild | `pyapp-image-rebuild` ligado e `requirements.lock` mudado | Mantenha o rebuild desligado até o bloco 7 |
| Imagem nova reprovada com CVEs de urllib3, msgpack ou setuptools que o app não usa | Bibliotecas embutidas no pip da imagem base | Já corrigido: a imagem final não tem pip e é uma camada só, porque o Xray lê todas as camadas |
