![Loonar · Plataforma JFrog na prática: do commit à produção, com segurança](banner-loonar-jfrog-usecases.png)

# Preparação do ambiente e da demo

Este guia prepara o seu ambiente para reproduzir a demonstração da Plataforma JFrog. Ele vem depois da criação do seu repositório e da escolha da sua chave de projeto, descritas no [docs/demo.md](demo.md), seção "Antes de começar". Quando o checklist da seção 9 estiver completo, volte ao `docs/demo.md` e siga as seções da apresentação.

Você trabalha no **seu fork** (o seu repositório na organização ou na sua conta) e no **seu projeto JFrog**, identificado pela sua chave `$P`. A instância da JFrog e a organização do GitHub podem ser compartilhadas com outros participantes. Todos os comandos deste guia agem sobre o seu repositório e o seu projeto, nunca sobre o repositório original `loonar-git/jfrog-usecases` nem sobre o projeto de outra pessoa. Os comandos que mudam algo na JFrog, no GitHub ou no Git remoto (`terraform apply`, `gh variable`, `gh workflow`, `git push`, tag) estão indicados: confira cada um antes de rodar. Anote datas e valores escolhidos na tabela da seção 10.

Nos exemplos, `<dono>/<repo>` é o seu repositório, por exemplo `<org>/jfrog-usecases-ana`, `<chave>` e `$P` são a sua chave de projeto, por exemplo `ana`, e `<servidor>.jfrog.io` é o endereço da instância.

## 0. Antes desta página

Confira se o seu repositório está pronto, como pede o `docs/demo.md`:

- `gh repo set-default --view` mostra o seu repositório.
- GitHub Actions ligado e `pyapp-frogbot-scan` e `pyapp-image-rebuild` desligados (`gh workflow list --all`).
- App na versão 1.4.2, `config/supported-versions.json` com `["1.4.2"]` e nenhuma tag `v*` no seu repositório.

Para trazer melhorias do repositório original, rode `git pull upstream main` e `git push origin main` (ou o botão Sync fork, num fork) **antes** de preparar as cenas da seção 8. Depois disso, não sincronize: a preparação já mudou o `main` do seu repositório.

### 0.1 Isolar a sua sessão numa instância compartilhada

> **Faça esta seção inteira antes do primeiro `terraform apply`.** Ela é o que impede que o seu ambiente apague ou altere o de outro participante.

Tudo o que é seu deriva de **um valor: a sua chave de projeto**. Com ela, o Terraform cria o projeto `<chave>`, os repositórios `<chave>-*`, as políticas e watches `<chave>-*`, o webhook `<chave>RebuildRelay`, o provedor OIDC `github-<chave>` e o grupo `<chave>-ci-build-scan`. Os scripts de `ci/` e os workflows leem a chave de `JFROG_CLI_BUILD_PROJECT` e montam os nomes dos repositórios a partir dela. Builds (`pyapp`, `pyapp-image-rebuild`) e Release Bundles (`pyapp`) mantêm o nome, porque a JFrog os separa por projeto.

**1. Escolha a chave e confira que está livre** (só lê):

```bash
jf api /access/api/v1/projects 2>/dev/null | jq -r '.[].project_key'   # a sua chave não pode aparecer
```

A chave tem de 2 a 32 caracteres: letras minúsculas e dígitos, começando por letra. Use `pyapp` só se estiver sozinho na instância. Os scripts recusam chave fora desse formato.

**2. Grave a chave em cada lugar desta tabela.** São todas as alterações de configuração que isolam a sua sessão; nenhum arquivo versionado muda:

| Arquivo ou lugar | Variável | Valor | Quando |
| --- | --- | --- | --- |
| `.env` (fora do Git) | `JFROG_CLI_BUILD_PROJECT` | `<chave>` | Agora |
| `.env` | `JF_OIDC_PROVIDER` | `github-<chave>` (ou o valor de `oidc_provider_name`, se você o definir no `terraform.tfvars`) | Agora |
| `.env` | `GH_REPO` | `<dono>/<repo>` | Agora |
| `.env` | `JF_URL` e `JF_HOST` | Os da instância, iguais para todos | Agora |
| `platform/terraform/terraform.tfvars` (fora do Git) | `project_key` | `"<chave>"` | Antes do `terraform plan` (seção 2) |
| `platform/terraform/terraform.tfvars` | `github_repository` | `"<dono>/<repo>"` | Antes do `terraform plan` |
| `-var relay_url=...` nos `apply` da seção 7 | `relay_url` | A URL do **seu** relay, nunca a de outro participante | Seção 7 |
| Variável do seu repositório no GitHub | `PYAPP_PROJECT` | `<chave>` | Seção 5 |
| Variável do seu repositório no GitHub | `JF_OIDC_PROVIDER` | A saída `oidc_provider_name` do Terraform, igual ao `.env` | Seção 5, depois do `apply` |
| Variável do seu repositório no GitHub | `PYAPP_CHART_VERSION` | A versão do chart que **você** publicou | Seção 5 |
| Variável da organização ou do repositório | `JF_URL` e `JF_HOST` | Os da instância | Seção 5 |
| Relay do webhook | `GH_REPO` e token fine-grained | O seu repositório, com o token restrito a ele | Seção 7 |

Comandos:

```bash
cp config/env.example .env                    # edite as cinco variáveis da tabela
cp platform/terraform/terraform.tfvars.example platform/terraform/terraform.tfvars   # edite project_key e github_repository
grep -E '^(JFROG_CLI_BUILD_PROJECT|JF_OIDC_PROVIDER|GH_REPO)=' .env                 # confira os três valores
grep -E '^(project_key|github_repository)' platform/terraform/terraform.tfvars       # confira os dois valores
```

Sem `PYAPP_PROJECT` no repositório, os workflows usam a chave `pyapp` e agem sobre o projeto de quem a usa. Por isso a variável é obrigatória numa instância compartilhada.

**3. Use as suas credenciais e o seu estado do Terraform:**

- **Token de administrador próprio.** Todo participante é administrador da instância e gera o próprio token (o seu perfil → Edit Profile → Generate an Identity Token, ou Administration → User Management → Access Tokens). Ele só existe na sessão do shell (seção 2). Não use o token de outra pessoa e revogue o seu ao fim da demonstração.
- **Estado do Terraform próprio.** O `terraform.tfstate` fica na sua pasta, fora do Git. Nunca copie o estado de outra pessoa nem rode o Terraform na pasta de outro participante: um `apply` ou `destroy` com o estado errado altera ou apaga o ambiente dele.
- **`jf login` no seu usuário.** A JFrog CLI usa a sua identidade, e a build info registra quem publicou.

**4. Saiba o que é compartilhado.** Estes itens existem uma vez por instância. Quem chegar primeiro cria; os demais só conferem:

| Item | Onde | Regra |
| --- | --- | --- |
| Chave de assinatura `pyapp-rb` | Administration → Keys Management | Todos assinam os Release Bundles com ela. Não apague nem troque. |
| Enforce Strict Tag Overwrite | Administration → Artifactory Settings → Packages Settings | Configuração global. Não desligue. |
| Variáveis `JF_URL` e `JF_HOST` da organização | GitHub, Settings → Secrets and variables → Actions | Criadas pelo administrador da organização, se ele preferir. |
| Banco de vulnerabilidades do Xray | Instância | Igual para todos: as mesmas imagens geram as mesmas violações. |

**5. O que não fazer numa instância compartilhada:**

- Não use a chave de outro participante, nem a `pyapp` se alguém já a usa.
- Não mude a indexação de repositórios de outros em Administration → Xray → Indexed Resources. Cada repositório do seu projeto já nasce indexado pelo Terraform (`xray_index = true`).
- Não edite políticas, watches, webhooks nem mapeamentos OIDC sem o prefixo da sua chave.
- Não crie o token fine-grained do relay com acesso a outros repositórios da organização.
- Não rode `terraform destroy` antes de conferir no `plan` que só aparecem recursos com a sua chave.

**6. Confira no primeiro `plan`** (seção 2) que todo recurso criado tem a sua chave no nome: `<chave>-*`, `github-<chave>`, `<chave>RebuildRelay`. Se aparecer `pyapp-*` e a sua chave não é `pyapp`, o `terraform.tfvars` está errado: pare e corrija antes do `apply`.

**Limite de projetos.** O trial pode limitar o número de projetos. Se o `apply` recusar o projeto, mostre o erro ao organizador antes de tentar outra coisa.

**Quem já aplicou uma versão anterior deste Terraform.** As versões anteriores tinham o recurso `xray_binary_manager_repos`, que fixava a lista **global** de repositórios indexados pelo Xray e tirava da indexação tudo o que não era do projeto. Ele saiu do código. Antes do próximo `plan`, tire-o do estado sem apagá-lo na instância:

```bash
terraform -chdir=platform/terraform state rm xray_binary_manager_repos.pyapp   # só mexe no estado local
```

Sem esse passo, o próximo `apply` tenta destruir o recurso, com efeito incerto sobre a indexação de toda a instância. Depois, confira em Administration → Xray → Indexed Resources se repositórios de outros projetos que precisam de varredura (por exemplo os `sample-*`) continuam indexados, e religue os que faltarem.

## 1. Antes de tudo

1. Peça à JFrog um trial Enterprise X e verifique o e-mail da conta. O Launcher pede isso "para liberar acesso total" e, sem ele, recursos podem falhar sem explicação.
2. Confira a validade do trial. Se ele vencer antes da data em que você vai usar o ambiente, peça extensão à JFrog ou recrie o ambiente com o Terraform num trial novo.
3. Prepare a máquina com o [docs/preparar-maquina.md](preparar-maquina.md): WSL 2 no Windows ou Linux, Docker, VS Code e as ferramentas, instaladas por `scripts/install-prerequisites.sh`.
4. Crie o `.env` a partir de `config/env.example`, com a sua chave e o seu repositório (seção 0.1), e rode `jf login`.

## 2. Plataforma como código

O Terraform usa um token de administrador só na sessão do shell, nunca em arquivo.

```bash
export JFROG_URL=https://<servidor>.jfrog.io
read -rs JFROG_ACCESS_TOKEN && export JFROG_ACCESS_TOKEN      # cole o token; não aparece na tela
cp platform/terraform/terraform.tfvars.example platform/terraform/terraform.tfvars   # se ainda não existe: project_key e github_repository (seção 0.1)
terraform -chdir=platform/terraform init
terraform -chdir=platform/terraform plan -out=tfplan
terraform -chdir=platform/terraform apply tfplan              # pede confirmação
terraform -chdir=platform/terraform output -raw oidc_provider_name   # só lê: deve ser igual a JF_OIDC_PROVIDER do .env
```

Confira no `plan`, antes do `apply`:

- O nome dos ambientes customizados do projeto (`${P}-QA`, `${P}-DEPS`, `${P}-CACHE`). Se a plataforma usar outro formato, ajuste `local.env` em `platform/terraform/project.tf`.
- O ciclo de vida `DEV → ${P}-QA → PROD`. Na plataforma, cada ambiente do projeto também é um estágio: o `${P}-QA` nasce do ambiente customizado, e DEV e PROD são globais. Se o provider recusar o ciclo, monte-o na tela Stages & Lifecycle.
- As Cleanup Policies (`${P}-cleanup-*`): só nos repositórios de DEV e no `${P}-docker-cache-local`, nunca em QA, PROD e `${P}-pypi-release-local`. Confira se a plataforma aceita o nome com o prefixo do projeto. Numa política de projeto, o provider exige `included_projects` vazio.

As Cleanup Policies nascem inativas, porque a API recusa criar política ativa. Depois do primeiro `apply`, confira na tela Cleanup Policies os critérios disponíveis no trial (idade, último download e versões a manter) e ligue as políticas com um segundo `apply`, com confirmação:

```bash
terraform -chdir=platform/terraform apply -var cleanup_enabled=true   # pede confirmação
```

O provider não deixa combinar idade com `keep_last_n_versions`. As políticas usam só idade: 30 dias em DEV e 14 no cache (`cleanup_dev_days` e `cleanup_cache_days`).

## 3. Passos que o Terraform não cobre

| Passo | Onde | Detalhe |
| --- | --- | --- |
| Enforce Strict Tag Overwrite | Administration → Artifactory Settings → Packages Settings, seção "Docker, OCI, HelmOCI" | Liga a imutabilidade de tags. O `${P}-docker-cache-local` continua regravável pelo papel `ci-cache`. |
| Chave `pyapp-rb` | Administration → Keys Management | Par de chaves para assinar o Release Bundle. Se precisar gerar o par na sua máquina para enviar, gere numa pasta temporária fora do repositório e apague a chave privada logo depois do envio (`shred -u`). Ela nunca entra no Git. |
| Frogbot | Documentação do Frogbot v3 | O Terraform cria o `${P}-frogbot`, indexado e com Deploy para o PR. Mesmo assim, o trial responde 403 ao envio dos resultados do Frogbot: a partir da 3.7 ele pede token com Xray Admin e Catalog Admin, e o Catalog está bloqueado no trial. Por isso o passo do Frogbot nos workflows tem `continue-on-error` e só deixa um aviso; os gates do PR são o `jf audit` e o `candidate-image`. |
| Claims do token OIDC | GitHub Actions | Veja a seção 4 antes de confiar nos mapeamentos. |
| Chart Helm em `${P}-helm-local` | Máquina local, com `.env` e token de quem publica | Seção 5. O CI não publica o chart. |
| Variáveis e ambientes do GitHub | GitHub | Seção 5. |
| MCP Server da JFrog | Integrations → MCP Server → Set Up | Configure no Claude Code e teste a pergunta da seção 8 do `docs/demo.md`. |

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

Faça esta seção depois do `apply` da seção 2. O GitHub não cria nada de OIDC: ele só emite o token. Quem cria o provedor é o Terraform, do lado da JFrog. A variável `JF_OIDC_PROVIDER` diz aos workflows o nome desse provedor e precisa ser idêntica a ele. Por isso o valor vem da saída do Terraform, e não é digitado. Isso cobre também quem definiu `oidc_provider_name` no `terraform.tfvars`, caso em que o nome deixa de ser `github-<chave>`.

```bash
gh variable set PYAPP_PROJECT --body "<chave>"                    # a sua chave: sem ela, os workflows usam pyapp
gh variable set JF_OIDC_PROVIDER --body "$(terraform -chdir=platform/terraform output -raw oidc_provider_name)"   # nome do provedor criado no apply
gh variable set JF_URL --body "https://<servidor>.jfrog.io"      # dispensável se a organização já tem JF_URL
gh variable set JF_HOST --body "<servidor>.jfrog.io"             # idem para JF_HOST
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
- `prod`: revisores obrigatórios com quem tem o papel Release Manager. Repositório público tem revisores obrigatórios em qualquer plano do GitHub; num repositório privado, eles exigem plano pago.

Nenhum segredo do GitHub é necessário para os workflows: todos autenticam por OIDC.

Os workflows agendados `pyapp-frogbot-scan` (diário) e `pyapp-image-rebuild` (semanal) estão desligados no seu repositório desde o `docs/demo.md`. Depois das variáveis e do Terraform, religue o Frogbot. O rebuild fica desligado até a seção 7 do `docs/demo.md`:

```bash
gh workflow list --all                    # confira o estado
gh api -X PUT 'repos/{owner}/{repo}/actions/workflows/frogbot-scan.yml/enable'
```

Num fork, o GitHub marca os workflows como `disabled_fork`, e `gh workflow enable <nome>` responde "could not find any workflows named ...". A chamada da API pelo arquivo do workflow funciona em qualquer estado.

## 6. Teste do trial: `platform/check-trial.sh`

```bash
platform/check-trial.sh --info   # só lê: versões encontradas e limitações conhecidas do trial
platform/check-trial.sh          # o mesmo relatório e depois os testes; pergunta antes de gravar e antes de apagar
```

Nas duas confirmações `[s/N]`, digite `s` ou `sim` para confirmar. Pressione Enter para recusar. Se recusar a primeira, o script não grava nada no trial. Se recusar a segunda, os dados de teste são mantidos.

O relatório começa pela plataforma encontrada: versões do Artifactory, do Xray, do serviço de evidências e da JFrog CLI, e as evidências que já existem nos Release Bundles do seu projeto. Depois vem a tabela de limitações conhecidas do Enterprise X, com o que o projeto faz em cada caso. A API de uma instância SaaS não informa o nome da assinatura: confira em Administration → Subscription.

Anote o resultado de `reports/check-trial-*.md` na seção 10. Como ler:

- Passo 1 (evidência assinada) falhou: o seu trial não cria evidência ("evidence deployment requires an Enterprise+ license"). A única evidência no Content Graph é a CycloneDX VEX que o próprio Xray anexa a cada Release Bundle varrido; pacotes, imagens e builds ficam sem evidência. Na seção 5 do `docs/demo.md`, mostre o build info e o Release Bundle, e trate a evidência como recurso do Enterprise+.
- Passo 1 passou: o trial cria evidência, mas o projeto ainda não a gera nos pipelines. A seção 5 do `docs/demo.md` segue com build info e Release Bundle.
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

3. Aplique o Terraform com o endereço impresso (pede confirmação). O plano mostra a criação do webhook `${P}RebuildRelay` e a alteração da política `${P}-security-prod`; a watch `${P}-prod` não pode aparecer:

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=false \
     -var relay_url='https://<endereço impresso>.trycloudflare.com/xray'
   ```

4. Provoque uma violação **sem usar a watch `${P}-prod`**: violação que já existe não gera webhook de novo, e a da `${P}-prod` fica para a seção 7 do `docs/demo.md`. Crie uma watch temporária no `${P}-docker-qa-local` com a política `${P}-security-prod` e aplique-a ao conteúdo existente (grava no trial). Ela precisa de uma imagem com violação em QA, como a `1.4.3-1` da seção 8:

   ```bash
   WATCH=$(jq -nc --arg p "$P" '{
     general_data: {name: "\($p)-relay-test", description: "Temporary: relay payload capture", active: true},
     project_resources: {resources: [{type: "repository", name: "\($p)-docker-qa-local", bin_mgr_id: "default",
       repo_type: "local", filters: [{type: "regex", value: ".*"}]}]},
     assigned_policies: [{name: "\($p)-security-prod", type: "security"}]}')
   jf xr curl -s -X POST "/api/v2/watches?projectKey=$P" -H 'Content-Type: application/json' -d "$WATCH"
   jf xr curl -s -X POST "/api/v1/applyWatch?projectKey=$P" -H 'Content-Type: application/json' \
     -d "$(jq -nc --arg w "${P}-relay-test" '{watch_names: [$w], date_range: {start_date: "2026-01-01T00:00:00Z", end_date: "2099-01-01T00:00:00Z"}}')"
   docker logs --since 5m pyapp-xray-relay | grep -v /health    # esperado: POST /xray 202 e "captured payload"
   ```

   O webhook chega em segundos, às vezes duas vezes com o mesmo alerta. Um alerta traz todas as violações da watch.
5. Confira o payload em `tools/xray-webhook-relay/captures/` (fora do Git) com o parser, e apague a watch temporária:

   ```bash
   (cd tools/xray-webhook-relay && python3 -I -c 'import json,sys,glob; sys.path.insert(0,"."); from relay.parser import extract_event; print(extract_event(json.load(open(sorted(glob.glob("captures/*.json"))[-1]))))')
   jf xr curl -s -X DELETE "/api/v2/watches/${P}-relay-test?projectKey=$P"
   ```

   O esperado é um `Event` com a versão do app, as CVEs e `package` vazio ou com o nome de uma biblioteca. Se vier `None`, o formato mudou em relação à fixture real `tests/fixtures/xray-violation.real.json`: use o disparo manual da seção 7 do `docs/demo.md` e avise os mantenedores do repositório original, com o payload anonimizado.
6. Desfaça até o dia da demo: remova o webhook e pare o relay.

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=false -var relay_url=''
   docker rm -f pyapp-xray-relay pyapp-relay-tunnel
   ```

7. Para o modo de envio, na seção 7 do `docs/demo.md`: crie um token fine-grained do GitHub só com Contents: write no seu repositório, e em nenhum outro da organização. Os comandos estão no `docs/demo.md`, seção 7.
8. Reserva: disparo manual do `pyapp-image-rebuild`.

O endereço do túnel muda a cada execução. Reaplique o Terraform com o novo `relay_url` no dia da demo.

## 8. Dados da demo (spec §10)

A demonstração precisa de quatro cenas prontas antes de começar:

| Cena | Seção do `docs/demo.md` | Como fica pronta |
| --- | --- | --- |
| Build ao vivo | 3 | Commit da 1.5.0 em `main`, sem a tag |
| PR barrado e imagem do PR reprovada | 4 | PR aberto com a biblioteca vulnerável |
| Promoção barrada | 6 | `1.4.3-1` em QA, com violação |
| Rebuild automático | 7 | `1.4.2-1` em PROD, com base antiga e biblioteca vulnerável |

Com o bloqueio ligado, os gates barrariam as versões vulneráveis. Por isso o bloqueio é desligado e religado de forma explícita e registrada. **Cada comando que muda o trial, o GitHub ou o Git remoto (`terraform apply`, `gh`, `git push`, tag, workflow) pede confirmação de quem executa.** Registre na seção 10 cada passo, os valores escolhidos e a data.

1. **Biblioteca:** rode `jf audit --project=$P --requirements-file=requirements-dev.lock` com versões antigas do urllib3 (ou de outra dependência do app) e escolha uma com CVE High ou maior e versão de correção dentro das faixas do `pyproject.toml`.
2. **Base antiga:** escolha o digest de uma tag de patch antiga da mesma linha, como `python:3.13.<patch antigo>-slim`, puxada por `${P}-docker`:

   ```bash
   docker buildx imagetools inspect <JF_HOST>/${P}-docker/python:3.13.<patch>-slim
   ```

3. **gates em modo aviso e rebuild parado** (com confirmação; o `pyapp-image-rebuild` já está desligado desde a criação do repositório, confira com `gh workflow list --all`). As políticas continuam gerando violações, mas não barram. A agenda e os merges em `main` (o `rebuild.yml` também dispara quando o `requirements.lock` muda em `main`) não geram imagem nova antes da hora:

   ```bash
   terraform -chdir=platform/terraform apply -var xray_block=false -var prod_watch_active=false
   gh workflow disable pyapp-image-rebuild
   ```

   Use `-var` em todo `plan` e `apply` da preparação, ou exporte `TF_VAR_xray_block=false` e `TF_VAR_prod_watch_active=false` **desde que o `terraform.tfvars` não defina essas duas variáveis**: o `terraform.tfvars` vale mais que `TF_VAR_*`, e só `-var` vale mais que ele. Um apply sem os valores volta ao padrão (`true`) e religa o bloqueio. Por isso o `terraform.tfvars.example` não traz essas duas variáveis: não as acrescente ao seu `terraform.tfvars`. Confira no Xray:

   ```bash
   jf xr curl -sS /api/v2/policies/${P}-security | jq -c '.rules[].actions'   # esperado: {}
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
5. **1.4.3-1 em QA** (com confirmação). Mude só a versão para 1.4.3 no `pyproject.toml`, com os mesmos locks vulneráveis, e crie a tag `v1.4.3`. O lançamento a deixa em QA. **Não promova:** ela é a promoção barrada da seção 6 do `docs/demo.md`.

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

7. **1.5.0 pronta para a seção 3 do `docs/demo.md`** (com confirmação). Num branch a partir de `main`: faça uma mudança visível no app (por exemplo, o `/version` passa a mostrar também a versão do Python, com `platform.python_version()`, e o teste correspondente em `tests/test_app.py`), mude a versão para 1.5.0, refaça os locks com `--upgrade` (sem a versão vulnerável) e inclua `"1.5.0"` em `config/supported-versions.json`, mantendo `"1.4.2"`. Abra um PR: o job `candidate-image` do `pyapp-pr` confirma que a imagem passa no Xray. Faça o merge **sem criar a tag**; a tag `v1.5.0` sai ao vivo na seção 3 do `docs/demo.md`. Antes do merge, confirme que o `pyapp-image-rebuild` está desligado (`gh workflow list --all`): ele dispara em todo push em `main` que muda o `requirements.lock`.
8. **PR vulnerável** (com confirmação). Num branch a partir de `main`, troque a biblioteca pela versão vulnerável nos dois locks (`--upgrade-package '<biblioteca>==<versão vulnerável>'`) e abra o PR. Com o bloqueio ligado, o `jf audit` do job `checks` e o job `candidate-image` falham. O job `frogbot` não reprova: o trial recusa o envio dos resultados (403) e o job só deixa um aviso. Deixe o PR aberto, sem merge; na demo, rode os jobs de novo para mostrar ao vivo.
9. **Na demonstração, seção 7 do `docs/demo.md`:** o rebuild e a watch de PROD só são ligados ao vivo. Os comandos estão no `docs/demo.md`, seção 7.

Conferência rápida das cenas antes da demo:

- `1.4.2-1` em `${P}-docker-prod-local` e `1.4.3-1` em `${P}-docker-qa-local` (aba Packages).
- `main` com versão 1.5.0 no `pyproject.toml` e sem a tag `v1.5.0` (`git ls-remote --tags origin`).
- PR vulnerável aberto, com os jobs `checks` e `candidate-image` reprovados.
- `xray_block=true`, `prod_watch_active=false` e `pyapp-image-rebuild` desligado.

## 9. Checklist (spec §11)

- [ ] Fork pronto, como pede o `docs/demo.md`: `gh repo set-default` apontando para ele, Actions ligado e agendados desligados.
- [ ] Seção 0.1 feita: chave livre e gravada em `JFROG_CLI_BUILD_PROJECT`, `project_key` e `PYAPP_PROJECT`; `JF_OIDC_PROVIDER` (`.env` e GitHub) = saída `oidc_provider_name` do Terraform; `GH_REPO` e `github_repository` com o seu repositório.
- [ ] `plan` sem nenhum recurso de outra chave; estado do Terraform só seu.
- [ ] E-mail da conta do trial verificado e validade do trial conferida.
- [ ] Terraform aplicado e passos da seção 3 feitos; Cleanup Policies ligadas.
- [ ] Claims do token OIDC conferidas.
- [ ] `platform/check-trial.sh` executado e resultado registrado.
- [ ] Variáveis e ambientes do GitHub criados, inclusive `PYAPP_CHART_VERSION`; revisores do `prod` confirmados.
- [ ] `pyapp-frogbot-scan` religado; `pyapp-image-rebuild` desligado até a seção 7 do `docs/demo.md`.
- [ ] Relay hospedado e webhook testado com payload real; parser ajustado.
- [ ] Chart publicado em `${P}-helm-local`; deploy testado pelo `pyapp-promote` em QA e volta de versão testada com o `pyapp-deploy` em QA.
- [ ] Quatro cenas da seção 8 prontas: 1.4.2-1 em PROD, 1.4.3-1 em QA, commit da 1.5.0 em `main` sem tag e PR vulnerável aberto.
- [ ] MCP Server configurado no Claude Code e pergunta da seção 8 do `docs/demo.md` testada.
- [ ] Caches dos remotes aquecidos na véspera e, se for apresentar, execução completa gravada como reserva.

## 10. Registro

| Data | Passo | Valor escolhido ou resultado |
| --- | --- | --- |
| | 0.1 Chave de projeto e repositório | `<chave>`, `<dono>/<repo>` |
| | | |

## 11. Valores de referência e problemas conhecidos

Resultados da preparação completa feita em 14 e 15/12/2026, num trial Enterprise X. Use-os para conferir o seu ambiente; os números de violação mudam conforme o banco do Xray.

| Item | Valor de referência |
| --- | --- |
| `check-trial.sh` | Passo 1 (evidência) falhou: "evidence deployment requires an Enterprise+ license". Passos 2 (promoção por cópia e status), 3 (Release Bundle assinado) e 4 (build-scan) passaram |
| Biblioteca vulnerável (8.1) | `urllib3==2.5.0`: CVE-2025-66418, CVE-2025-66471 e CVE-2026-21441, High, com correção dentro da faixa. O `requests` aceita `urllib3>=1.26,<3` |
| Base antiga (8.2) | `python:3.13.7-slim` (trixie, a mesma linha Debian da atual). Ela traz também CVEs do próprio Python 3.13.7, que o rebuild corrige ao trocar a base |
| gate com o bloqueio ligado (8.6) | `jf build-scan` do build da `v1.4.3` acha violações (urllib3 2.5.0 entre elas) e falha com código 3. No modo aviso, a mesma varredura diz "No violations found": ela só mostra violações de regra com ação |
| PR vulnerável (8.8) | `checks` (`jf audit`) e `candidate-image` reprovados, cada um com 10 violações do urllib3 2.5.0, e alertas na aba Security |
| Payload do webhook (7) | Um alerta com todas as violações da watch (21 na `1.4.3-1`), enviado duas vezes. O relay faz um disparo por alerta e ignora o repetido |

| Sintoma | Causa | O que fazer |
| --- | --- | --- |
| O workflow tenta resolver ou publicar em `pyapp-*` e recebe 403 | Falta a variável `PYAPP_PROJECT` no seu repositório, e o workflow caiu na chave padrão `pyapp`. O token OIDC só tem papéis no seu projeto, por isso a JFrog recusa | `gh variable set PYAPP_PROJECT --body "<chave>"` (seção 0.1) e rode o workflow de novo |
| `chave de projeto JFrog inválida` | Chave fora do formato: maiúscula, hífen, começa por dígito ou tem mais de 32 caracteres | Escolha outra chave e refaça a seção 0.1 |
| A troca de token OIDC falha com provedor não encontrado, ou 401/403 logo no `setup-jfrog-cli` | `JF_OIDC_PROVIDER` diferente do provedor criado pelo Terraform, variável definida antes do `apply`, ou `github_repository` do Terraform diferente do seu repositório | Compare `gh variable get JF_OIDC_PROVIDER` com `terraform -chdir=platform/terraform output -raw oidc_provider_name`; reaplique o Terraform se o `github_repository` mudou |
| O `plan` quer criar `pyapp-*` ou destruir recursos de outra chave | `terraform.tfvars` sem `project_key`, ou estado de outra pessoa na pasta | Pare. Corrija o `project_key` ou use o seu próprio estado (seção 0.1) |
| O apply religou o Fail Build da `${P}-security` | `xray_block` no `terraform.tfvars`, que vale mais que `TF_VAR_*` | Tire a variável do `terraform.tfvars` e use `-var` em todo apply (seção 8, passo 3) |
| `pip-compile` diz "from versions: none" | Índice respondendo 401: `JF_USER` com o e-mail, ou `read -rs` colado junto com outras linhas | Use o nome de usuário da plataforma e digite o `read -rs JF_TOKEN` numa linha sozinha |
| `pip-compile --upgrade` demora vários minutos | O pip-tools baixa todos os arquivos de cada versão para calcular os hashes | Espere; o resultado não muda. Prefira `--upgrade-package` quando der |
| `gh workflow enable` diz "could not find any workflows" | Workflow de fork no estado `disabled_fork` | `gh api -X PUT 'repos/{owner}/{repo}/actions/workflows/<arquivo>.yml/enable'` |
| Job `frogbot` com aviso de 403 | O trial recusa o envio dos resultados do Frogbot (seção 3) | Nada: o job não reprova o PR |
| Relay responde 401 ao Xray | `TF_VAR_relay_secret` diferente do `RELAY_SECRET` do relay | Exporte os dois em linhas separadas e reaplique o Terraform (seção 7) |
| Merge em `main` disparou o rebuild | `pyapp-image-rebuild` ligado e `requirements.lock` mudado | Mantenha o rebuild desligado até a seção 7 do `docs/demo.md` |
| Imagem nova reprovada com CVEs de urllib3, msgpack ou setuptools que o app não usa | Bibliotecas embutidas no pip da imagem base | Já corrigido: a imagem final não tem pip e é uma camada só, porque o Xray lê todas as camadas |
