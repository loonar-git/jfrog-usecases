![Loonar · Plataforma JFrog na prática: do commit à produção, com segurança](banner-loonar-jfrog-usecases.png)

# Demonstração: comandos e arquivos por seção

Este guia acompanha os slides do **Guia de demonstração da Plataforma JFrog**, seção a seção. Use-o para reproduzir a demonstração no seu ambiente: cada seção diz quais arquivos abrir, quais telas mostrar e quais comandos rodar, com o resultado esperado.

A ordem é sempre a mesma:

1. Prepare a sua máquina com o [docs/preparar-maquina.md](preparar-maquina.md): Windows com WSL 2 ou Linux, Docker, VS Code e as ferramentas do projeto. Ou abra um GitHub Codespace, que já traz tudo (mesmo guia, seção "Alternativa sem instalar nada: GitHub Codespaces").
2. Crie o seu repositório e escolha a sua chave de projeto (seção "Antes de começar").
3. Isole a sua sessão e prepare o ambiente com o [docs/preparacao.md](preparacao.md).
4. Antes de cada apresentação, rode a "Conferência antes de apresentar".
5. Siga as seções 1 a 9.

Nos exemplos, `<dono>/<repo>` é o seu repositório, por exemplo `<org>/jfrog-usecases-ana`, `$P` é a sua chave de projeto JFrog, por exemplo `ana`, e `$JF_HOST` é o endereço do seu Artifactory, por exemplo `exemplo.jfrog.io`.

Os comandos que mudam algo no GitHub ou na JFrog (tag, push, `gh workflow`, `terraform apply`, chamadas de API que gravam) estão marcados com **(muda o ambiente)**. Os demais só leem. Confira cada comando antes de rodar.

## Antes de começar: o seu repositório e a sua chave

A demonstração cria commits em `main`, tags `v1.4.2`, `v1.4.3` e `v1.5.0`, PRs, variáveis e ambientes. Por isso ela roda numa cópia sua, nunca no repositório original `loonar-git/jfrog-usecases`.

Vários participantes podem usar **a mesma instância da JFrog** e **a mesma organização do GitHub**. Cada um isola a sua sessão com duas coisas:

| O que é seu | Exemplo | Para que serve |
| --- | --- | --- |
| **Chave de projeto JFrog** (`$P`) | `ana` | Prefixo de tudo o que o Terraform cria: projeto, repositórios (`ana-docker-dev-local`), políticas, watches, webhook, provedor OIDC (`github-ana`) e grupos. Builds e Release Bundles ficam dentro do projeto. |
| **Repositório GitHub** | `<org>/jfrog-usecases-ana` | Commits, tags, PRs, workflows, variáveis e ambientes. Os mapeamentos OIDC só aceitam tokens de workflows desse repositório. |

A chave tem de 2 a 32 caracteres: letras minúsculas e dígitos, começando por letra. A chave `pyapp` é a padrão; use-a só se você estiver sozinho na instância. A lista completa de arquivos e valores que mudam com a chave está no [docs/preparacao.md](preparacao.md), seção 0.1, "Isolar a sua sessão numa instância compartilhada".

Neste guia, "o seu fork" e `<dono>/<repo>` querem dizer o seu repositório, criado por cópia na organização ou por fork na sua conta.

### Requisitos da organização do GitHub

Peça ao administrador da organização, uma vez para todos:

- Cada participante como **membro**, com permissão para **criar repositórios** (Settings → Member privileges → Repository creation).
- **GitHub Actions liberado** para os repositórios da organização, com permissão para usar actions de fora da organização (Settings → Actions → General). Os workflows usam actions da JFrog, do Docker e do GitHub, fixadas por SHA.
- **Tokens fine-grained aceitos** pela organização (Settings → Personal access tokens), para o relay da seção 7.
- Opcional: as variáveis comuns a todos, com visibilidade para todos os repositórios **(muda o ambiente)**:

  ```bash
  gh variable set JF_URL  --org <org> --visibility all --body "https://<servidor>.jfrog.io"
  gh variable set JF_HOST --org <org> --visibility all --body "<servidor>.jfrog.io"
  ```

  Sem elas, cada participante cria `JF_URL` e `JF_HOST` no próprio repositório (preparação, seção 5).

Revisores obrigatórios no ambiente `prod` funcionam em repositório público em qualquer plano. Em repositório privado, exigem plano pago da organização.

### Por que não um fork na organização

O GitHub aceita **um só fork** de um repositório por conta ou organização. O primeiro participante que fizer o fork na organização ocupa a vaga, e o segundo não consegue. Por isso, na organização, cada participante cria um repositório comum e envia uma cópia do original.

### Passo a passo

1. **Escolha a chave e confira que está livre** (só lê). A máquina precisa estar pronta, com `gh` e `jf` autenticados ([docs/preparar-maquina.md](preparar-maquina.md), seção C, ou a seção do Codespace):

   ```bash
   P=ana                                                         # a sua chave
   ORG=<org>                                                     # a organização do GitHub
   REPO="$ORG/jfrog-usecases-$P"
   jf api /access/api/v1/projects 2>/dev/null | jq -r '.[].project_key'   # a sua chave não pode aparecer
   gh repo view "$REPO" >/dev/null 2>&1 && echo "já existe: escolha outra chave"
   gh auth status                                                # Token scopes deve ter repo e workflow
   ```

   Sem o escopo `workflow`, o GitHub recusa o envio dos arquivos de `.github/workflows`. Acrescente com `gh auth refresh -h github.com -s workflow`.

2. **Crie o repositório na organização com o Actions desligado** **(muda o ambiente)**. Um repositório que não é fork já nasce com os workflows ativos; desligar o Actions antes do envio evita que o primeiro push dispare workflows sem a preparação feita:

   ```bash
   git clone --single-branch https://github.com/loonar-git/jfrog-usecases.git "jfrog-usecases-$P"
   cd "jfrog-usecases-$P"
   git remote rename origin upstream                             # upstream = loonar-git/jfrog-usecases
   gh repo create "$REPO" --public --source=. --remote=origin   # --private: veja os revisores acima
   gh api -X PUT "repos/$REPO/actions/permissions" -F enabled=false
   git push -u origin main                                       # só o main, sem tags
   pre-commit install                                            # lint e gitleaks antes de cada commit
   gh api -X PUT "repos/$REPO/actions/permissions" -F enabled=true
   ```

   Se a organização impedir a mudança do Actions por repositório, peça ao administrador para desligar o Actions do seu repositório durante o envio.

   **Num GitHub Codespace** ([docs/preparar-maquina.md](preparar-maquina.md), "Alternativa sem instalar nada: GitHub Codespaces"), o repositório já vem clonado e o `pre-commit install` já foi feito: pule o `git clone`, o `cd` e o `pre-commit install`. Rode `git remote -v`. Se `origin` for `loonar-git/jfrog-usecases`, siga o bloco a partir do `git remote rename`. Se `origin` já for o seu repositório, pule o `rename`, o `gh repo create` e o `git push`, ajuste `REPO` para o nome dele e siga o passo 3. Em qualquer caso, entre no GitHub com `unset GITHUB_TOKEN` antes do `gh auth login`, como o guia explica: o token do Codespace não cria repositórios nem envia workflows.

3. **Aponte o `gh` para o seu repositório e desligue os dois workflows agendados**, que falhariam antes da preparação **(muda o ambiente)**:

   ```bash
   gh repo set-default "$REPO"
   gh repo set-default --view          # deve mostrar o seu repositório
   git remote -v                       # origin = o seu; upstream = loonar-git/jfrog-usecases
   gh workflow disable pyapp-frogbot-scan
   gh workflow disable pyapp-image-rebuild
   gh workflow list --all
   ```

   Abra todo PR da demonstração dentro do seu repositório, com base no `main` dele.

4. **Confira o ponto de partida:**

   ```bash
   grep '^version' pyproject.toml                   # version = "1.4.2"
   cat config/supported-versions.json               # ["1.4.2"]
   git ls-remote --tags origin 'v*'                 # nada
   ```

5. **Isole a sua sessão e prepare o ambiente** com o [docs/preparacao.md](preparacao.md): primeiro a seção 0.1, que lista cada arquivo e variável que recebe a sua chave; depois as seções 1 a 9: ferramentas, Terraform, variáveis e ambientes do GitHub, chart, relay do webhook e as quatro cenas da demonstração. Volte aqui quando o checklist da seção 9 estiver completo.

### Alternativa: fork na sua conta

Sem organização compartilhada, faça o fork na sua conta pessoal. A chave de projeto continua obrigatória se a instância da JFrog for compartilhada.

```bash
P=ana                                         # a sua chave, conferida como no passo 1
REPO=<sua conta>/jfrog-usecases
gh repo fork loonar-git/jfrog-usecases --clone --default-branch-only   # (muda o ambiente)
cd jfrog-usecases                             # origin = o seu fork; upstream = o original
pre-commit install
```

O GitHub deixa os workflows de um fork desligados. Na aba Actions do fork, clique em "I understand my workflows, go ahead and enable them" e siga os passos 3 a 5 acima.

Num Codespace criado no seu fork, o repositório já vem clonado, com o `origin` apontando para o fork e o `pre-commit install` feito: pule o `gh repo fork`, o `cd` e o `pre-commit install`, defina `P` e `REPO` e acrescente o original com `git remote add upstream https://github.com/loonar-git/jfrog-usecases.git`.

## Sessão de terminal da demonstração

Abra um terminal na pasta do seu repositório e carregue as variáveis. Todos os comandos deste guia partem daqui:

```bash
set -a; source .env; set +a          # JF_URL, JF_HOST, GH_REPO, JF_OIDC_PROVIDER e JFROG_CLI_BUILD_PROJECT
P="$JFROG_CLI_BUILD_PROJECT"         # a sua chave de projeto: todo comando deste guia usa $P
echo "$P"                            # confira: a sua chave, nunca a de outro participante
jf rt ping                           # OK: a JFrog CLI está autenticada (jf login)
gh repo set-default --view           # o seu repositório
docker login "$JF_HOST"              # usuário da plataforma e token; só para as seções 1 e 4
```

## Conferência antes de apresentar

Rode no dia, antes de começar. Todos os comandos só leem:

```bash
# Cenas da seção 8 da preparação
jf rt search "${P}-docker-prod-local/pyapp/1.4.2-1/manifest.json" | jq length   # 1
jf rt search "${P}-docker-qa-local/pyapp/1.4.3-1/manifest.json" | jq length     # 1
grep '^version' pyproject.toml                                                     # 1.5.0, depois de git pull
git ls-remote --tags origin 'v1.5.0'                                               # nada
gh pr list                                                                         # o PR vulnerável, aberto

# gates e watches
jf xr curl -s "/api/v2/policies/${P}-security?projectKey=$P" | jq -c '.rules[].actions'   # fail_build: true
jf xr curl -s "/api/v2/watches?projectKey=$P" | jq -c '.[] | {name: .general_data.name, active: (.general_data.active // false)}'
#   ${P}-prod com active false; ${P}-builds e ${P}-release-bundles com active true
gh workflow list --all                     # pyapp-image-rebuild desligado; pyapp-frogbot-scan ligado
```

Se algo divergir, refaça o passo correspondente da seção 8 da preparação.

## Seção 1. Caso de uso (5 min)

Slides: riscos que a demonstração ataca, a mesma versão do app em três imagens, os três artefatos ligados entre si.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `pyproject.toml` | Versão do app e dependências por faixa |
| `requirements.lock` | Cada dependência fixada, com o hash de cada pacote |
| `src/pyapp/app.py` | Rotas `/health` e `/version`; `/version` mostra a versão do app, a da imagem e a data do build |
| `Dockerfile` | Base `python:3.13-slim` fixada por digest; imagem final sem pip, sem root e numa camada só |
| `ci/publish-image.sh` | Propriedades de rastreio gravadas na imagem (`app.version`, `image.rev`, `base.digest`, `lock.sha256`, `vcs.commit`, `rebuild.reason`) |

Comandos:

```bash
grep -A3 '^urllib3==' requirements.lock                     # versão fixada e hashes

# Propriedades da imagem que está em PROD
jf rt search "${P}-docker-prod-local/pyapp/1.4.2-1/manifest.json" \
  | jq '.[0].props | with_entries(select(.key | test("^(app|image|base|lock|vcs\\.commit|rebuild)")))'

# A imagem de PROD rodando na sua máquina, pelo digest
D=sha256:$(jf rt search "${P}-docker-prod-local/pyapp/1.4.2-1/manifest.json" | jq -r '.[0].sha256')
docker run --rm -d -p 8080:8080 --name pyapp-demo "$JF_HOST/${P}-docker-prod-local/pyapp@$D"
curl -s localhost:8080/version                              # {"app":"1.4.2","image":"1.4.2-1","built":"..."}
docker rm -f pyapp-demo
```

## Seção 2. Fundação (10 min)

Slides: tudo passa pelo Artifactory; projeto, repositórios por maturidade, CI sem senha fixa, papéis e tags imutáveis.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `platform/terraform/repositories.tf` | Remotes, virtuais e locais por estágio (DEV, QA e PROD) |
| `platform/terraform/oidc.tf` | Uma identidade OIDC por grupo de workflows, com o mínimo de permissão |
| `platform/terraform/xray.tf` | Políticas e watches |
| `.github/workflows/release.yml` | Login por OIDC, sem senha guardada (`oidc-provider-name`) |

Comandos:

```bash
terraform -chdir=platform/terraform output     # repositórios, mapeamentos OIDC e Cleanup Policies

# Repositórios do projeto: tipo, tecnologia e nome
jf rt curl -s "/api/repositories?project=$P" | jq -r '.[] | "\(.type)\t\(.packageType)\t\(.key)"'

# Mapeamentos OIDC: um por grupo de workflows, mais o da varredura de build
jf api /access/api/v1/oidc/$JF_OIDC_PROVIDER/identity_mappings 2>/dev/null | jq -r '.[] | "\(.priority)\t\(.name)"'

# Políticas e watches do Xray
jf xr curl -s "/api/v2/policies?projectKey=$P" | jq -r '.result[] | "\(.type)\t\(.name)"'
jf xr curl -s "/api/v2/watches?projectKey=$P" | jq -r '.[].general_data.name'
```

Telas: Projects, Repositories, Manage Integrations (OIDC), Global Roles e Packages Settings (Enforce Strict Tag Overwrite).

## Seção 3. Build ao vivo (15 min)

Slides: uma tag gera wheel, lock, imagem e build info; o build sai enxuto, rápido e reproduzível.

O commit da 1.5.0 já está em `main`, sem tag (preparação, seção 8, passo 7). Os arquivos editados nesse commit foram:

| Arquivo | Mudança |
| --- | --- |
| `src/pyapp/app.py` e `tests/test_app.py` | Uma mudança visível no app |
| `pyproject.toml` | `version = "1.5.0"` |
| `requirements.lock` e `requirements-dev.lock` | Refeitos com `--upgrade` |
| `config/supported-versions.json` | `["1.4.2", "1.5.0"]` |

Ao vivo, crie a tag **(muda o ambiente)** e acompanhe o workflow `pyapp`:

```bash
git pull origin main
git tag v1.5.0 && git push origin v1.5.0
sleep 10; gh run list --workflow release.yml --limit 1
gh run watch "$(gh run list --workflow release.yml --limit 1 --json databaseId -q '.[0].databaseId')"
```

O lançamento leva de 4 a 6 minutos: testes, wheel, imagem, varredura antes do push, publicação, build info, Release Bundle e promoção para QA.

O número do build é o número da execução do workflow. Guarde-o para as seções 5 e 6:

```bash
gh run list --workflow release.yml --json number,headBranch -q '.[] | "\(.headBranch) \(.number)"'
N=<número do build da v1.5.0>
```

Depois do build, confira no Artifactory:

```bash
jf rt search "${P}-docker-dev-local/pyapp/1.5.0-1/manifest.json" | jq '.[0].props["app.version","image.rev","rebuild.reason"]'
jf rt search "${P}-generic-dev-local/pyapp/1.5.0/1/*" | jq -r '.[].path'      # lock, SBOM e relatórios
jf rt curl -s "/api/build/pyapp/$N?project=$P" \
  | jq '.buildInfo | {number, started, commit: .vcs[0].revision, modules: [.modules[].id], statuses: [.statuses[]?.status]}'
```

Telas: Builds (commit, dependências e artefatos com checksum), Packages e Artifacts.

## Seção 4. Segurança (20 min)

Slides: as mesmas políticas agem do editor ao cluster; quatro políticas; como o Xray decide.

**Editor:** varredura local das dependências pelo Xray, a partir do lock:

```bash
jf audit --project=$P --requirements-file=requirements-dev.lock
```

Sem `--requirements-file`, o `jf audit` resolve o `pyproject.toml` e pega as versões mais novas das faixas, e não as do lock.

**Pull request barrado:** o PR com a biblioteca vulnerável já está aberto (preparação, seção 8, passo 8). Mostre:

- o job `checks`, reprovado pelo `jf audit`;
- os alertas do Xray na aba Security do PR;
- o job `candidate-image`, que constrói a imagem do PR sem publicar e falha no Xray.

O job `frogbot` não reprova: o trial recusa o envio dos resultados do Frogbot (403), e o job só deixa um aviso.

```bash
gh pr list
gh pr checks <número do PR>                                  # checks e candidate-image: fail
gh api "repos/{owner}/{repo}/code-scanning/alerts?ref=refs/pull/<número do PR>/merge" --jq '.[].rule.id'
```

Para rodar de novo ao vivo **(muda o ambiente)**:

```bash
RUN=$(gh run list --workflow pr.yml --branch <branch do PR> --limit 1 --json databaseId -q '.[0].databaseId')
gh run rerun "$RUN" --failed
gh run watch "$RUN"
```

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `.github/workflows/pr.yml` | Jobs `checks`, `candidate-image` e `frogbot` (este só avisa) |
| `ci/build-image.sh` | `CACHE_EXPORT=0`: o PR lê o cache sem gravar |
| `requirements.lock` no PR | A versão vulnerável da biblioteca |

**Build barrado:** em `ci/publish-image.sh`, a varredura `jf docker scan --project=$P` roda antes do push. Se a política barrar, nada é publicado. A regra que barra:

```bash
jf xr curl -s "/api/v2/policies/${P}-security?projectKey=$P" | jq '.rules[] | {name, criteria, actions}'
```

**A imagem de PROD vista pelo Xray:** a `1.4.2-1` foi publicada com a biblioteca vulnerável e a base antiga, em modo aviso (preparação, seção 8):

```bash
docker pull "$JF_HOST/${P}-docker-prod-local/pyapp:1.4.2-1"
jf docker scan "$JF_HOST/${P}-docker-prod-local/pyapp:1.4.2-1" --project=$P --fail=false
```

**Violações registradas pelas watches:**

```bash
jf xr curl -s -X POST /api/v1/violations -H 'Content-Type: application/json' \
  -d "$(jq -nc --arg w "${P}-builds" '{filters: {watch_name: $w, min_severity: "High"}, pagination: {limit: 10}}')" \
  | jq -r '.violations[] | "\(.severity)\t\(.issue_id)\t\(.impacted_artifacts[0])"'
```

**SBOM da imagem em produção:**

```bash
jf rt download "${P}-generic-prod-local/pyapp/1.4.2/1/sbom.cdx.json" ./ --flat
jq '.components | length' sbom.cdx.json
jq -r '.components[] | select(.name == "urllib3") | "\(.name) \(.version)"' sbom.cdx.json
```

Telas: Scans List, Watches & Policies, Watch Violations e Reports. O pacote malicioso aparece na imagem de exemplo que o trial oferece.

## Seção 5. Cadeia e atestação (10 min)

Slides: cada versão em produção tem prova de origem e de conteúdo.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `ci/finalize-build.sh` | Publica o build info, varre o build e cria o Release Bundle assinado com a chave `pyapp-rb` |
| `requirements.lock` publicado em `${P}-generic-*-local` | O lock que acompanha cada imagem |

Comandos:

```bash
# Release Bundles: um registro assinado por versão de imagem
jf release-bundle-search versions pyapp --project=$P

# O lock publicado é o mesmo que a imagem declara (lock.sha256)
jf rt download "${P}-generic-prod-local/pyapp/1.4.2/1/requirements.lock" ./lock-1.4.2-1/ --flat
sha256sum lock-1.4.2-1/requirements.lock | cut -d' ' -f1
jf rt search "${P}-docker-prod-local/pyapp/1.4.2-1/manifest.json" | jq -r '.[0].props["lock.sha256"][0]'   # igual

# O commit de origem, no build info
jf rt curl -s "/api/build/pyapp/$N?project=$P" | jq -r '.buildInfo.vcs[0] | "\(.url) \(.revision)"'
```

Telas: Builds, Release Lifecycle e aba Evidence dos pacotes. O trial Enterprise X não cria evidência assinada (`jf evd create` pede Enterprise+; preparação, seção 6): mostre o build info e o Release Bundle, e apresente a evidência como recurso do Enterprise+. No Content Graph do Release Bundle aparece uma evidência, a CycloneDX VEX criada pelo próprio Xray ao varrer o bundle: use-a para mostrar como a evidência fica ligada à versão. Imagem, wheel e build não têm evidência no trial.

## Seção 6. Promoção e deploy (15 min)

Slides: a mesma imagem sobe de DEV para PROD, sem novo build.

Os números de build das tags `v1.4.3` e `v1.5.0` saem do mesmo comando da seção 3:

```bash
gh run list --workflow release.yml --json number,headBranch -q '.[] | "\(.headBranch) \(.number)"'
```

**Promoção barrada:** tente levar a `1.4.3-1` de QA para PROD **(muda o ambiente)**. O `jf build-scan` reprova e nada é promovido:

```bash
gh workflow run pyapp-promote -f build_name=pyapp -f build_number=<número do build da v1.4.3> -f alvo=prod
sleep 10; gh run watch "$(gh run list --workflow promote.yml --limit 1 --json databaseId -q '.[0].databaseId')"
```

**Promoção aprovada:** leve a `1.5.0-1`, que o lançamento já deixou em QA, para PROD **(muda o ambiente)**. O ambiente `prod` do GitHub pede aprovação; aprove na tela da execução:

```bash
gh workflow run pyapp-promote -f build_name=pyapp -f build_number=<número do build da v1.5.0> -f alvo=prod
sleep 10; gh run watch "$(gh run list --workflow promote.yml --limit 1 --json databaseId -q '.[0].databaseId')"
```

O job promove, cria um cluster kind, implanta pelo digest e testa `/health` e `/version`.

**Volta de versão:** implante a versão anterior, que continua em PROD, sem novo build nem nova promoção **(muda o ambiente)**:

```bash
gh workflow run pyapp-deploy -f ambiente=prod -f tag=1.4.2-1
sleep 10; gh run watch "$(gh run list --workflow deploy.yml --limit 1 --json databaseId -q '.[0].databaseId')"
```

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `ci/promote.sh` | gate do Xray, cópia da imagem e dos arquivos do build, e status do build |
| `ci/deploy.sh` | Digest lido no repositório do ambiente; o deploy nunca usa a tag |
| `deploy/helm/pyapp/values.yaml` | Só `image.repository` e `image.digest`, sem campo de tag |

Telas: Builds (histórico de promoção) e GitHub Actions.

### Como saber se o deploy deu certo

O cluster é um kind criado dentro do job e apagado no fim dele (veja "Implantação no Kubernetes" no [README](../README.md#implantação-no-kubernetes)). Por isso não há `kubectl` para rodar depois: confira pelo log da execução e pelo Artifactory. Todos os comandos abaixo são só leitura.

1. **Veja a situação da execução.** Cada passo aparece com ✓ (passou), X (falhou) ou como pulado:

   ```bash
   gh run list --workflow promote.yml --limit 3     # na volta de versão: --workflow deploy.yml
   gh run view <id da execução>
   ```

   Se a execução ficar em "Waiting", o ambiente `prod` do GitHub está esperando a sua aprovação.

2. **Procure as linhas do deploy no log:**

   ```bash
   gh run view <id da execução> --log | grep -E 'Imagem promovida para|Implantando|Imagem implantada em|"status"|"image"'
   ```

   Num deploy bem-sucedido da `1.5.0-1` em PROD, aparecem, nesta ordem:

   ```text
   Imagem promovida para prod: pyapp:1.5.0-1
   Implantando <JF_HOST>/${P}-docker-prod-local/pyapp@sha256:<digest> (1.5.0-1)
   {"status":"ok"}
   {"app":"1.5.0","image":"1.5.0-1","built":"<data e hora UTC do build>", ...}
   Imagem implantada em prod: <JF_HOST>/${P}-docker-prod-local/pyapp@sha256:<digest> (1.5.0-1, chart <versão>)
   ```

   No `pyapp-deploy` não há a linha `Imagem promovida para`, porque ele não promove. A última linha só aparece se todas as checagens passaram: health, versão da imagem e Deployment rodando exatamente `<repositório>@<digest>`. Logo antes dela, o `helm history` mostra uma única revisão, porque o cluster é novo a cada execução.

3. **Confira a imagem no Artifactory:**

   ```bash
   jf rt search "${P}-docker-prod-local/pyapp/1.5.0-1/manifest.json" | jq -r '.[0].sha256'
   jf rt curl -s "/api/build/pyapp/<número do build da v1.5.0>?project=$P" | jq -r '[.buildInfo.statuses[]?.status] | join(",")'   # QA,PROD
   ```

   O `sha256` do `manifest.json` é o digest da imagem e deve ser igual ao da linha `Implantando`.

Resultado esperado em cada cena:

| Cena | Execução | Como reconhecer |
| --- | --- | --- |
| Promoção barrada da `1.4.3-1` | **Falha, e esse é o resultado certo** | O passo "Verificação do Xray e promoção" falha no `jf build-scan`, que aponta a violação; os passos de deploy ficam pulados; `jf rt search "${P}-docker-prod-local/pyapp/1.4.3-1/manifest.json"` devolve `[]` |
| Promoção aprovada da `1.5.0-1` | Passa | As cinco linhas acima e a imagem em `${P}-docker-prod-local` |
| Volta de versão para `1.4.2-1` | Passa | `{"app":"1.4.2","image":"1.4.2-1","built":"..."}` e `Imagem implantada em prod: ... (1.4.2-1, chart <versão>)` |

Se falhar fora do esperado, procure a mensagem no log:

```bash
gh run view <id da execução> --log-failed
```

| Mensagem ou sintoma | Causa provável | O que fazer |
| --- | --- | --- |
| `jf build-scan` reprova o build | O Xray achou violação numa política do watch | Esperado na `1.4.3-1`. Em outra versão, veja a violação na tela Watch Violations |
| `erro: esperava uma única imagem em ${P}-docker-dev-local para <build>/<número>` | Número de build errado, ou o build não tem imagem | Confira o número com o `gh run list` da seção 3 |
| `erro: digest não encontrado para <repositório>:<tag>` | A tag não está no estágio, por exemplo um deploy em PROD de imagem que só está em QA | `jf rt search "${P}-docker-<estágio>-local/pyapp/<tag>/manifest.json"`; promova antes de implantar |
| `erro: variável de ambiente não definida: CHART_VERSION` | A variável `PYAPP_CHART_VERSION` não existe no seu repositório | Crie-a (preparação, seção 5) |
| Erro no `helm upgrade` ao baixar o chart | Chart não publicado em `${P}-helm-local`, ou `PYAPP_CHART_VERSION` diferente da versão publicada | Publique o chart ou corrija a variável (preparação, seção 5) |
| `helm upgrade` falha depois de 5 minutos (`--wait`) | O pod não ficou pronto: imagem não baixada (segredo de pull ou permissão de leitura da identidade OIDC) ou app parando ao iniciar | Confira o mapeamento OIDC de deploy em `platform/terraform/oidc.tf` e as claims do token (preparação, seção 4). O cluster some com o job; para ver os pods, inclua no workflow, de forma temporária, um passo com `if: failure()` que rode `kubectl -n pyapp-<ambiente> describe pods` e `kubectl -n pyapp-<ambiente> logs deploy/pyapp` |
| `erro: versão inesperada: ...` | O app respondeu outra tag em `/version` | A imagem no estágio não é a esperada; confira as propriedades do `manifest.json` |
| `erro: o Deployment executa ..., mas a imagem esperada é ...` | O Deployment não usa o digest lido | O chart foi alterado; confira `deploy/helm/pyapp/templates/_helpers.tpl` |
| 403 no status do build ou no `jf build-scan` | O mapeamento OIDC global `${P}-build-scan` ou o grupo `${P}-ci-build-scan` não existem | Reaplique o Terraform (`platform/terraform/oidc.tf`) |

## Seção 7. Rebuild automático (15 min)

Slides: uma CVE nova gera a próxima imagem, sem tocar no código; `1.4.2-1` e `1.4.2-2` lado a lado.

**Antes da seção** (pode ser antes da apresentação), suba o relay em modo de envio. Você precisa de um token fine-grained do GitHub só com Contents: write no seu repositório, e em nenhum outro (preparação, seção 7). Faça tudo no mesmo terminal, com cada `export` numa linha **(muda o ambiente)**:

```bash
export RELAY_SECRET=$(openssl rand -hex 24)
export TF_VAR_relay_secret="$RELAY_SECRET"
export GH_REPO=<dono>/<repo>
read -rs GH_TOKEN                     # cole o token fine-grained numa linha sozinha
export GH_TOKEN
tools/xray-webhook-relay/run-demo.sh dispatch       # imprime relay_url = "https://<...>.trycloudflare.com/xray"
unset GH_TOKEN                        # o relay já recebeu o token
```

**Ao vivo**, ligue o rebuild, o webhook e a watch de PROD num só apply **(muda o ambiente)**. Sem o `relay_url`, o apply apaga o webhook:

```bash
gh api -X PUT 'repos/{owner}/{repo}/actions/workflows/rebuild.yml/enable'   # funciona também no estado disabled_fork
terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=true \
  -var relay_url='https://<endereço impresso>.trycloudflare.com/xray'
```

Aplique a watch `${P}-prod` ao conteúdo existente: na tela da watch, "Apply on existing content", ou pela API **(muda o ambiente)**:

```bash
jf xr curl -s -X POST "/api/v1/applyWatch?projectKey=$P" -H 'Content-Type: application/json' \
  -d "$(jq -nc --arg w "${P}-prod" '{watch_names: [$w], date_range: {start_date: "2026-01-01T00:00:00Z", end_date: "2099-01-01T00:00:00Z"}}')"
```

A violação na `1.4.2-1` chega em segundos ao relay, que dispara o `pyapp-image-rebuild`:

```bash
docker logs --since 5m pyapp-xray-relay | grep -E 'POST /xray|dispatched|already handled'
#   POST /xray 202 e "dispatched {...} -> HTTP 204"; se o Xray mandar o mesmo alerta de novo, "already handled"
sleep 10; gh run list --workflow rebuild.yml --limit 1
gh run watch "$(gh run list --workflow rebuild.yml --limit 1 --json databaseId -q '.[0].databaseId')"
```

O relay faz um disparo por alerta. O `package` vem vazio quando há falha fora das bibliotecas Python (como o Python 3.13.7 da base antiga): o rebuild então atualiza tudo dentro das faixas e troca a base pelo digest atual.

Reserva, se o webhook não chegar **(muda o ambiente)**:

```bash
gh workflow run pyapp-image-rebuild -f upgrade_package=<biblioteca>    # vazio atualiza tudo
```

Depois do rebuild, compare as duas imagens:

```bash
jf rt download "${P}-generic-dev-local/pyapp/1.4.2/2/mudancas.txt" ./ --flat
cat mudancas.txt                                  # pacotes Debian, Python e bibliotecas que mudaram

for t in 1.4.2-1 1.4.2-2; do
  jf rt search "${P}-docker-*-local/pyapp/$t/manifest.json" \
    | jq -c --arg t "$t" '.[0].props | {tag: $t, base: .["base.digest"][0][0:19], lock: .["lock.sha256"][0][0:12], reason: .["rebuild.reason"][0]}'
done
```

A `1.4.2-2` tem outra base e outro lock, `rebuild.reason` igual a `dependencias` e a mesma versão do app. O rebuild também dispara o `pyapp-promote` para QA e, se o lock mudou e `main` está na mesma versão, abre um PR com o lock novo. A `1.5.0`, em dia, não ganha imagem nova.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `.github/workflows/rebuild.yml` | Gatilhos: webhook, agenda semanal, merge de lock e disparo manual |
| `ci/rebuild.sh` | Lock refeito, imagem candidata, comparação de pacotes, testes e fumaça |
| `tools/xray-webhook-relay/relay/server.py` e `parser.py` | O relay que converte o alerta do Xray em um `repository_dispatch` |

Telas: Watch Violations, Threat Hub e Builds (build `pyapp-image-rebuild`).

## Seção 8. Operação e IA (5 min)

Slides: a plataforma responde o que roda onde, por consulta ou por IA.

**Consulta de rastreio:** as consultas AQL estão em [docs/consultas.md](consultas.md). Por exemplo, todas as imagens da 1.4.2, em qualquer estágio, e as geradas por rebuild:

```bash
cat > consulta.aql <<EOF
items.find({"repo": {"\$match": "${P}-docker-*-local"}, "name": "manifest.json", "@app.version": "1.4.2"}).include("repo", "path", "property")
EOF
jf rt curl -s -XPOST /api/search/aql -H "Content-Type: text/plain" -d @consulta.aql | jq -r '.results[] | "\(.repo)/\(.path)"'

cat > consulta.aql <<EOF
items.find({"repo": {"\$match": "${P}-docker-*-local"}, "name": "manifest.json", "@rebuild.reason": "dependencias"}).include("repo", "path", "created")
EOF
jf rt curl -s -XPOST /api/search/aql -H "Content-Type: text/plain" -d @consulta.aql | jq -r '.results[] | "\(.created)\t\(.repo)/\(.path)"'
```

**IA:** com o MCP Server da JFrog configurado no Claude Code (preparação, seção 3), pergunte: "quais imagens do projeto <sua chave> usam o urllib3 2.5.0?".

**Retenção:** `platform/terraform/cleanup.tf` mostra as Cleanup Policies, só em DEV e no cache do build:

```bash
terraform -chdir=platform/terraform output    # ${P}-cleanup-*
```

Telas: OneModel GraphQL, Integrations e Cleanup Policies.

## Seção 9. Evolução e perguntas (5 min)

Sem comandos. As telas de Advanced Security, Curation, AppTrust e Runtime aparecem bloqueadas no trial.

## Depois da demonstração

Desligue o rebuild, a watch de PROD e o webhook, e pare o relay **(muda o ambiente)**:

```bash
gh workflow disable pyapp-image-rebuild
terraform -chdir=platform/terraform apply -var xray_block=true -var prod_watch_active=false -var relay_url=''
docker rm -f pyapp-xray-relay pyapp-relay-tunnel
```

Revogue o token fine-grained do GitHub usado pelo relay e o seu token de administrador da JFrog. Para repetir do zero, apague o seu repositório e crie outro, ou volte o seu projeto a um estado limpo com `terraform destroy` e `apply` e refaça a seção 8 da preparação. O `destroy` só remove os recursos do seu estado, todos com a sua chave; confira no plano antes de confirmar. Numa instância compartilhada, nunca rode o `destroy` com o estado de outro participante.
