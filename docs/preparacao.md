# Preparação do ambiente e da demo

Passos manuais, na ordem. Cada passo que muda algo fora desta pasta (trial, GitHub, nuvem) exige confirmação de quem executa. Registre data e valores escolhidos na tabela do fim.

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
cp platform/terraform/terraform.tfvars.example platform/terraform/terraform.tfvars   # ajuste github_repository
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
5. Crie um token fine-grained do GitHub só com Contents: write neste repositório. Exporte `GH_REPO` e `GH_TOKEN` no shell e suba em modo de envio: `run-demo.sh dispatch`.
6. Reserva: disparo manual do `pyapp-image-rebuild`.

O endereço do túnel muda a cada execução. Reaplique o Terraform com o novo `relay_url` no dia da demo.

## 8. Dados da demo (spec §10)

O bloco 7 precisa de uma `1.4.2-1` em PROD com base antiga e biblioteca vulnerável. Os portões barrariam essa versão; por isso o bloqueio é desligado e religado de forma explícita.

1. **Biblioteca:** rode `jf audit --project=pyapp` com versões antigas do urllib3 (ou de outra dependência) e escolha uma com CVE High ou maior e versão de correção dentro das faixas do `pyproject.toml`.
2. **Base antiga:** escolha o digest de uma tag de patch antiga, por exemplo `python:3.13.<patch>-slim`, puxada por `pyapp-docker`: `docker buildx imagetools inspect <JF_HOST>/pyapp-docker/python:3.13.<patch>-slim`.
3. **Portões em modo aviso e rebuild parado** (cada comando pede confirmação):

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=false -var prod_watch_active=false
   gh workflow disable pyapp-image-rebuild
   ```

4. **Versão 1.4.2-1:** gere os locks com a versão vulnerável e publique:

   ```bash
   source ci/lib.sh
   # JF_HOST, JF_USER e JF_TOKEN no shell; a URL com o token não vai para o lock (--no-emit-index-url)
   PIP_INDEX_URL=$(pypi_index_url); export PIP_INDEX_URL
   compile_runtime_lock requirements.lock --upgrade-package '<biblioteca>==<versão vulnerável>'
   compile_dev_lock requirements-dev.lock --upgrade-package '<biblioteca>==<versão vulnerável>'
   gh variable set PYAPP_BASE_DIGEST --body "sha256:<digest antigo>"
   git tag v1.4.2 && git push origin v1.4.2       # dispara o pyapp; promove para QA
   ```

   Depois, promova para PROD pelo `pyapp-promote` (alvo `prod`, com aprovação).
5. **Volta ao normal:** `gh variable set PYAPP_BASE_DIGEST --body ""` e `terraform ... apply -var xray_block=true`. A watch de PROD e o rebuild continuam desligados.
6. **Na demo:** `gh workflow enable pyapp-image-rebuild`, ligue a watch (`-var prod_watch_active=true`) e aplique-a ao conteúdo existente (confira no trial a opção "Apply on existing content" ou a API equivalente). A violação dispara webhook, relay e rebuild, que gera `1.4.2-2`.

## 9. Checklist (spec §11)

- [ ] E-mail da conta do trial verificado.
- [ ] Data da demo confirmada diante do fim do trial (24/12/2026).
- [ ] Terraform aplicado e passos da seção 3 feitos.
- [ ] Claims do token OIDC conferidas.
- [ ] `platform/check-trial.sh` executado e resultado registrado.
- [ ] Variáveis e ambientes do GitHub criados; revisores do `prod` confirmados.
- [ ] Relay testado com payload real; parser ajustado.
- [ ] Deploy em kind testado pelo `pyapp-promote` em QA.
- [ ] Dados da demo gerados (seção 8).
- [ ] MCP Server configurado no Claude Code e pergunta do bloco 8 testada.
- [ ] Caches dos remotes aquecidos na véspera e execução completa gravada como reserva.

## 10. Registro

| Data | Passo | Valor escolhido ou resultado |
| --- | --- | --- |
| | | |
