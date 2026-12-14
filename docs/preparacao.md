# Preparação do ambiente e da demo

Passos manuais, na ordem, para quem vai apresentar a demonstração. Cada pessoa trabalha no **próprio fork** deste repositório e no **próprio trial da JFrog**: todos os comandos deste guia agem sobre o fork, nunca sobre o repositório original `loonar-git/jfrog-usecases`. Cada passo que muda algo fora da pasta (trial, GitHub, nuvem) exige confirmação de quem executa. Registre data e valores escolhidos na tabela do fim.

Nos exemplos, `<dono>/<repo>` é o seu fork, por exemplo `fulano/jfrog-usecases`.

## 0. Seu fork do projeto

A demo muda o repositório: cria commits em `main`, tags `v1.4.2`, `v1.4.3` e `v1.5.0`, PRs, variáveis e ambientes. Por isso ela roda numa cópia sua.

1. **Crie o fork.** Pela tela do GitHub (botão Fork) ou pelo `gh`:

   ```bash
   gh repo fork loonar-git/jfrog-usecases --clone --default-branch-only   # use --org <org> para criar numa organização
   cd jfrog-usecases
   ```

   O repositório original é privado. O fork só é possível se a organização `loonar-git` permitir fork de repositório privado, e ele nasce privado. Ambiente com revisores obrigatórios (o `prod`, seção 5) em repositório privado exige plano pago do GitHub (Team ou Enterprise, ou Pro para conta pessoal). Sem isso, a aprovação de PROD fica sem trava; confira antes de marcar a demo.
2. **Aponte o `gh` para o fork.** O `gh repo fork --clone` deixa o fork como `origin` e o original como `upstream`. Fixe o fork como repositório padrão, para que `gh variable`, `gh workflow` e `gh pr` nunca ajam sobre o original:

   ```bash
   gh repo set-default <dono>/<repo>
   gh repo set-default --view          # deve mostrar o fork
   git remote -v                       # origin = fork; upstream = loonar-git/jfrog-usecases
   ```

   Abra todo PR da demo dentro do fork (base `main` do fork). Nunca abra PR da demo para o `loonar-git/jfrog-usecases`. Achou um erro no código ou nos guias? Corrija num branch criado a partir de `upstream/main`, sem dados da demo, e abra o PR desse branch para o original.
3. **Ligue o GitHub Actions no fork.** O GitHub deixa os workflows de um fork desligados. Na aba Actions do fork, clique em "I understand my workflows, go ahead and enable them". Depois desligue os dois agendados, que falhariam sem o trial e as variáveis (com confirmação):

   ```bash
   gh workflow disable pyapp-frogbot-scan
   gh workflow disable pyapp-image-rebuild
   gh workflow list --all
   ```

   O Frogbot volta na seção 5; o rebuild, só no bloco 7 da demo (seção 8, passo 9).
4. **Confira o ponto de partida.** O fork precisa estar como a demo espera: app na versão 1.4.2, sem tags de lançamento e com uma versão suportada.

   ```bash
   grep '^version' pyproject.toml                   # version = "1.4.2"
   cat config/supported-versions.json               # ["1.4.2"]
   git ls-remote --tags origin 'v*'                 # nada
   ```

5. **Troque os valores que apontam para o repositório.** Em todo lugar que pede o repositório GitHub, use o fork:

   | Onde | Valor |
   | --- | --- |
   | `.env` (`GH_REPO`) | `<dono>/<repo>` |
   | `platform/terraform/terraform.tfvars` (`github_repository`) | `<dono>/<repo>`: os mapeamentos OIDC só aceitam tokens de workflows desse repositório |
   | Relay do webhook (`GH_REPO` e token fine-grained, seção 7) | `<dono>/<repo>`, com o token restrito ao fork |

6. **Use um trial só seu.** O Terraform cria o projeto `pyapp` e repositórios com nomes fixos (`pyapp-*`). Dois forks no mesmo trial disputariam os mesmos recursos. Peça um trial Enterprise X próprio à JFrog e confira a validade antes de marcar a data.
7. **Atualizações do original.** Para trazer melhorias do `loonar-git/jfrog-usecases`, sincronize o fork (botão Sync fork ou `git pull upstream main`) **antes** de preparar as cenas da seção 8. Depois disso, não sincronize: a demo já mudou `main` no fork.
8. **Repetir a demo.** As cenas deixam versões, tags e dados no fork e no trial. Para apresentar de novo do zero, apague o fork, crie outro e use um trial novo, ou siga a seção 8 a partir de um estado limpo do trial (`terraform destroy` e `apply`, com confirmação).

## 1. Antes de tudo

1. Verifique o e-mail da conta do trial. O Launcher pede isso "para liberar acesso total" e, sem ele, recursos podem falhar sem explicação.
2. Confirme a data da demo. O trial vence em 24/12/2026. Se a demo passar disso, peça extensão à JFrog ou recrie o ambiente com o Terraform num trial novo.
3. Instale as ferramentas: `scripts/install-prerequisites.sh`.
4. Crie o `.env` a partir de `config/env.example` e rode `jf login`.

## 2. Plataforma como código (fase 2)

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
- Os estágios `pyapp-DEV` e `pyapp-QA` e o ciclo de vida. Se o provider recusar, crie os estágios na tela Stages & Lifecycle.
- As Cleanup Policies (`pyapp-cleanup-*`): só nos repositórios de DEV e no `pyapp-docker-cache-local`, nunca em QA, PROD e `pyapp-pypi-release-local`. Confira se a plataforma aceita o nome com o prefixo do projeto e `included_projects` numa política de projeto.

As Cleanup Policies nascem inativas, porque a API recusa criar política ativa. Depois do primeiro `apply`, confira na tela Cleanup Policies os critérios disponíveis no trial (idade, último download e versões a manter) e ligue as políticas com um segundo `apply`, com confirmação:

```bash
terraform -chdir=platform/terraform apply -var cleanup_enabled=true   # pede confirmação
```

O provider não deixa combinar idade com `keep_last_n_versions`. As políticas usam só idade: 30 dias em DEV e 14 no cache (`cleanup_dev_days` e `cleanup_cache_days`).

## 3. Passos que o Terraform não cobre

| Passo | Onde | Detalhe |
| --- | --- | --- |
| Enforce Strict Tag Overwrite | Administration → Artifactory → Packages Settings → Docker | Liga a imutabilidade de tags. O `pyapp-docker-cache-local` continua regravável pelo papel `ci-cache`. |
| Chave `pyapp-rb` | Administration → Keys Management | Par de chaves para assinar o Release Bundle. A chave privada não sai da plataforma. |
| Configuração do Frogbot para pip | Documentação do Frogbot v3 | O Frogbot precisa resolver pelo `pyapp-pypi` e instalar com `pip install --require-hashes -r requirements-dev.lock`. Confira na documentação onde a v3 recebe essa configuração. |
| Claims do token OIDC | GitHub Actions | Veja a seção 4 antes de confiar nos mapeamentos. |
| Chart Helm em `pyapp-helm-local` | Máquina local, com `.env` e token de quem publica | Seção 5. O CI não publica o chart. |
| Variáveis e ambientes do GitHub | GitHub | Seção 5. |
| MCP Server da JFrog | Integrations → MCP Server → Set Up | Configure no Claude Code e teste a pergunta do bloco 8 do roteiro. |

## 4. Conferir as claims do token OIDC

Os mapeamentos em `platform/terraform/oidc.tf` casam `repository` e `job_workflow_ref` com curinga `@*`. Confira num token real:

1. Num branch de teste, adicione temporariamente a um workflow um passo que imprime só as claims (o payload), nunca o token:

   ```yaml
   - name: OIDC claims (temporary)
     run: |
       T=$(curl -fsS -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" "$ACTIONS_ID_TOKEN_REQUEST_URL" | jq -r .value)
       cut -d. -f2 <<<"$T" | tr '_-' '/+' | base64 -d 2>/dev/null | jq '{repository, workflow_ref, job_workflow_ref, ref, event_name}'
   ```

2. Compare com `claims_json` dos mapeamentos. Confira também se a plataforma aceita o curinga `@*` no valor da claim. Se não aceitar, troque por `workflow_ref` com a ref fixa (`@refs/heads/main` e `@refs/tags/v*`) ou por mapeamentos por ref.
3. Remova o passo temporário.

## 5. GitHub: variáveis e ambientes

```bash
gh variable set JF_URL --body "https://<servidor>.jfrog.io"
gh variable set JF_HOST --body "<servidor>.jfrog.io"
gh variable set JF_OIDC_PROVIDER --body "github-pyapp"
gh variable set PYAPP_BASE_DIGEST --body ""     # vazio, exceto na preparação dos dados da demo
gh variable set PYAPP_CHART_VERSION --body "<versão do Chart.yaml publicada>"
```

`PYAPP_CHART_VERSION` diz qual versão do chart o `promote.yml` e o `deploy.yml` implantam. A versão do chart é a do `deploy/helm/pyapp/Chart.yaml` e não segue a do app. Para publicar, com confirmação, porque grava no trial:

```bash
set -a; source .env; set +a                     # JF_HOST
export JF_USER=<seu usuário>; read -rs JF_TOKEN && export JF_TOKEN   # token não aparece na tela
./ci/publish-chart.sh                           # helm package e helm push da versão do Chart.yaml
```

Mudou o chart? Suba a `version` do `Chart.yaml`, publique de novo e atualize `PYAPP_CHART_VERSION`. Uma versão publicada não é regravada.

Ambientes, em Settings → Environments:

- `qa`: sem aprovação.
- `prod`: revisores obrigatórios com quem tem o papel Release Manager. Confira se o plano do GitHub permite revisores em repositório privado; senão, use um repositório público de demo.

Nenhum segredo do GitHub é necessário para os workflows: todos autenticam por OIDC.

Os workflows agendados `pyapp-frogbot-scan` (diário) e `pyapp-image-rebuild` (semanal) estão desligados no fork desde a seção 0. Depois das variáveis e do Terraform, religue o Frogbot, com confirmação. O rebuild fica desligado até o bloco 7 da demo (seção 8, passo 9):

```bash
gh workflow list --all                    # confira o estado
gh workflow enable pyapp-frogbot-scan
```

## 6. Teste do trial: `platform/check-trial.sh`

```bash
platform/check-trial.sh     # pergunta antes de gravar e antes de apagar os dados de teste
```

Copie o resultado de `reports/check-trial-*.md` para `docs/progresso.md`. Decisões:

- Passo 1 falhou: plano B. Os relatórios seguem como artefatos do build info, e a evidência entra no roteiro como recurso do Enterprise+. Não crie `ci/evidence.sh`.
- Passo 1 passou: crie `ci/evidence.sh` e chame-o depois do `ci/finalize-build.sh`.
- Passo 2 falhou: ajuste `ci/promote.sh` antes de usar o `pyapp-promote`.

## 7. Relay do webhook do Xray

O webhook do Xray aceita cabeçalhos personalizados (`headers` em `xray_webhook`), mas não corpo personalizado. O GitHub exige corpo próprio em `repository_dispatch`, então o relay continua necessário. Hospedagem escolhida: contêiner na máquina da demo, exposto por túnel temporário.

1. Gere o segredo compartilhado só no shell: `export RELAY_SECRET=$(openssl rand -hex 24)` e `export TF_VAR_relay_secret="$RELAY_SECRET"`.
2. Suba em modo de registro: `tools/xray-webhook-relay/run-demo.sh log`. O script imprime o `relay_url`.
3. Aplique o Terraform com `relay_url` (pede confirmação) e provoque uma violação na watch `pyapp-prod`.
4. Pegue o payload em `tools/xray-webhook-relay/captures/` (fora do Git), anonimize-o e troque a fixture sintética `tests/fixtures/xray-violation.synthetic.json` por ele. Ajuste `relay/parser.py` se o formato real for diferente e rode os testes.
5. Crie um token fine-grained do GitHub só com Contents: write no seu fork. Exporte `GH_REPO` e `GH_TOKEN` no shell e suba em modo de envio: `run-demo.sh dispatch`.
6. Reserva: disparo manual do `pyapp-image-rebuild`.

O endereço do túnel muda a cada execução. Reaplique o Terraform com o novo `relay_url` no dia da demo.

## 8. Dados da demo (spec §10)

O roteiro precisa de quatro cenas prontas antes da demo:

| Cena | Bloco | Como fica pronta |
| --- | --- | --- |
| Build ao vivo | 3 | Commit da 1.5.0 em `main`, sem a tag |
| PR barrado e imagem do PR reprovada | 4 | PR aberto com a biblioteca vulnerável |
| Promoção barrada | 6 | `1.4.3-1` em QA, com violação |
| Rebuild automático | 7 | `1.4.2-1` em PROD, com base antiga e biblioteca vulnerável |

Com o bloqueio ligado, os portões barrariam as versões vulneráveis. Por isso o bloqueio é desligado e religado de forma explícita e registrada. **Cada comando que muda o trial, o GitHub ou o Git remoto (`terraform apply`, `gh`, `git push`, tag, workflow) pede confirmação de quem executa.** Registre na seção 10 cada passo, os valores escolhidos e a data.

1. **Biblioteca:** rode `jf audit --project=pyapp` com versões antigas do urllib3 (ou de outra dependência do app) e escolha uma com CVE High ou maior e versão de correção dentro das faixas do `pyproject.toml`.
2. **Base antiga:** escolha o digest de uma tag de patch antiga da mesma linha, como `python:3.13.<patch antigo>-slim`, puxada por `pyapp-docker`:

   ```bash
   docker buildx imagetools inspect <JF_HOST>/pyapp-docker/python:3.13.<patch>-slim
   ```

3. **Portões em modo aviso e rebuild parado** (com confirmação; o `pyapp-image-rebuild` já está desligado desde a seção 0, confira com `gh workflow list --all`). As políticas continuam gerando violações, mas não barram. A agenda e os merges em `main` (o `rebuild.yml` também dispara quando o `requirements.lock` muda em `main`) não geram imagem nova antes da hora:

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=false -var prod_watch_active=false
   gh workflow disable pyapp-image-rebuild
   ```

4. **1.4.2-1 em PROD** (com confirmação a cada comando externo). Gere os dois locks com a versão vulnerável, faça o commit, preencha `PYAPP_BASE_DIGEST` com o digest antigo e crie a tag `v1.4.2`:

   ```bash
   source ci/lib.sh
   # JF_HOST, JF_USER e JF_TOKEN no shell; a URL com o token não vai para o lock (--no-emit-index-url)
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
   gh variable set PYAPP_BASE_DIGEST --body ""
   terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=false
   ```

7. **1.5.0 pronta para o bloco 3** (com confirmação). Num branch a partir de `main`: faça uma mudança visível no app, mude a versão para 1.5.0, refaça os locks com `--upgrade` (sem a versão vulnerável) e inclua `"1.5.0"` em `config/supported-versions.json`, mantendo `"1.4.2"`. Abra um PR: o job `candidate-image` do `pyapp-pr` confirma que a imagem passa no Xray. Faça o merge **sem criar a tag**; a tag `v1.5.0` sai ao vivo no bloco 3.
8. **PR vulnerável** (com confirmação). Num branch a partir de `main`, troque a biblioteca pela versão vulnerável nos dois locks (`--upgrade-package '<biblioteca>==<versão vulnerável>'`) e abra o PR. Com o bloqueio ligado, o Frogbot reprova o PR e o job `candidate-image` falha. Deixe o PR aberto, sem merge; na demo, rode os jobs de novo para mostrar ao vivo.
9. **Na demo, bloco 7:** `gh workflow enable pyapp-image-rebuild` e `terraform -chdir=platform/terraform apply -var prod_watch_active=true`, com confirmação. Aplique a watch `pyapp-prod` ao conteúdo existente (confira no trial a opção "Apply on existing content" ou a API equivalente). A violação dispara o webhook, o relay e o rebuild, que gera `1.4.2-2`; a 1.5.0, em dia, não ganha imagem nova. Reserva: disparo manual do `pyapp-image-rebuild`.

Conferência rápida das cenas antes da demo:

- `1.4.2-1` em `pyapp-docker-prod-local` e `1.4.3-1` em `pyapp-docker-qa-local` (aba Packages).
- `main` com versão 1.5.0 no `pyproject.toml` e sem a tag `v1.5.0` (`git ls-remote --tags origin`).
- PR vulnerável aberto, com o comentário do Frogbot e o job `candidate-image` reprovado.
- `xray_block=true`, `prod_watch_active=false` e `pyapp-image-rebuild` desligado.

## 9. Checklist (spec §11)

- [ ] Fork criado, `gh repo set-default` apontando para ele, Actions ligado e agendados desligados (seção 0).
- [ ] `GH_REPO` e `github_repository` com o nome do fork; trial próprio.
- [ ] E-mail da conta do trial verificado.
- [ ] Data da demo confirmada diante do fim do trial (24/12/2026); se passar disso, pedir extensão à JFrog ou recriar o ambiente com o Terraform.
- [ ] Terraform aplicado e passos da seção 3 feitos; Cleanup Policies ligadas.
- [ ] Claims do token OIDC conferidas.
- [ ] `platform/check-trial.sh` executado e resultado registrado.
- [ ] Variáveis e ambientes do GitHub criados, inclusive `PYAPP_CHART_VERSION`; revisores do `prod` confirmados.
- [ ] `pyapp-frogbot-scan` religado; `pyapp-image-rebuild` desligado até o bloco 7.
- [ ] Relay hospedado e webhook testado com payload real; parser ajustado.
- [ ] Chart publicado em `pyapp-helm-local`; deploy testado pelo `pyapp-promote` em QA e volta de versão testada com o `pyapp-deploy` em QA.
- [ ] Quatro cenas da seção 8 prontas: 1.4.2-1 em PROD, 1.4.3-1 em QA, commit da 1.5.0 em `main` sem tag e PR vulnerável aberto.
- [ ] MCP Server configurado no Claude Code e pergunta do bloco 8 testada.
- [ ] Caches dos remotes aquecidos na véspera e execução completa gravada como reserva.

## 10. Registro

| Data | Passo | Valor escolhido ou resultado |
| --- | --- | --- |
| | | |
