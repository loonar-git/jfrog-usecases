# Demonstração: comandos e arquivos por bloco

Este guia acompanha os slides do **Guia de demonstração da Plataforma JFrog**, bloco a bloco. Use-o para reproduzir a demonstração no seu ambiente: cada bloco diz quais arquivos abrir, quais editar e quais comandos rodar.

A ordem é sempre a mesma:

1. Faça o fork do projeto (seção "Antes de começar").
2. Prepare o ambiente no fork com o [docs/preparacao.md](preparacao.md).
3. Siga os blocos 1 a 9 abaixo.

Nos exemplos, `<dono>/<repo>` é o seu fork, por exemplo `fulano/jfrog-usecases`, e `<JF_HOST>` é o endereço do seu Artifactory, por exemplo `exemplo.jfrog.io`.

Os comandos que mudam algo no GitHub ou na JFrog (tag, push, `gh workflow`, `terraform apply`) estão marcados com **(muda o ambiente)**. Confira o comando antes de rodar.

## Antes de começar: o seu fork

A demonstração cria commits em `main`, tags `v1.4.2`, `v1.4.3` e `v1.5.0`, PRs, variáveis e ambientes. Por isso ela roda numa cópia sua, nunca no repositório original `loonar-git/jfrog-usecases`.

1. **Crie o fork** pela tela do GitHub (botão Fork) ou pelo `gh` **(muda o ambiente)**:

   ```bash
   gh repo fork loonar-git/jfrog-usecases --clone --default-branch-only   # --org <org> cria o fork numa organização
   cd jfrog-usecases
   ```

2. **Aponte o `gh` para o fork.** O `gh repo fork --clone` deixa o fork como `origin` e o original como `upstream`. Fixe o fork como repositório padrão, para que `gh variable`, `gh workflow` e `gh pr` nunca ajam sobre o original:

   ```bash
   gh repo set-default <dono>/<repo>
   gh repo set-default --view          # deve mostrar o fork
   git remote -v                       # origin = fork; upstream = loonar-git/jfrog-usecases
   ```

   Abra todo PR da demonstração dentro do fork, com base no `main` do fork.

3. **Ligue o GitHub Actions no fork.** O GitHub deixa os workflows de um fork desligados. Na aba Actions do fork, clique em "I understand my workflows, go ahead and enable them". Depois desligue os dois workflows agendados, que falhariam antes da preparação **(muda o ambiente)**:

   ```bash
   gh workflow disable pyapp-frogbot-scan
   gh workflow disable pyapp-image-rebuild
   gh workflow list --all
   ```

4. **Confira o ponto de partida:**

   ```bash
   grep '^version' pyproject.toml                   # version = "1.4.2"
   cat config/supported-versions.json               # ["1.4.2"]
   git ls-remote --tags origin 'v*'                 # nada
   ```

5. **Prepare o ambiente** com o [docs/preparacao.md](preparacao.md), seções 1 a 9: ferramentas, trial da JFrog, Terraform, variáveis e ambientes do GitHub, chart, relay do webhook e as quatro cenas da demonstração. Volte aqui quando o checklist da seção 9 estiver completo.

## Bloco 1. Caso de uso (5 min)

Slides: riscos que a demonstração ataca, a mesma versão do app em três imagens, os três artefatos ligados entre si.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `pyproject.toml` | Versão do app (1.4.2) e dependências por faixa |
| `requirements.lock` | Cada dependência fixada, com o hash de cada pacote |
| `src/pyapp/app.py` | Rotas `/health` e `/version`; `/version` mostra a versão do app e a da imagem |
| `Dockerfile` | Base `python:3.13-slim` fixada por digest e dois estágios |
| `ci/publish-image.sh` | Propriedades de rastreio gravadas na imagem (`app.version`, `image.rev`, `base.digest`, `lock.sha256`, `vcs.commit`, `rebuild.reason`) |

## Bloco 2. Fundação (10 min)

Slides: tudo passa pelo Artifactory; projeto, repositórios por maturidade, CI sem senha fixa, papéis e tags imutáveis.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `platform/terraform/repositories.tf` | Remotes, virtuais e locais por estágio (DEV, QA e PROD) |
| `platform/terraform/oidc.tf` | Uma identidade OIDC por grupo de workflows, com o mínimo de permissão |
| `platform/terraform/xray.tf` | Políticas e watches |
| `.github/workflows/release.yml` | Login por OIDC, sem senha guardada (`oidc-provider-name`) |

Comandos (só leitura):

```bash
terraform -chdir=platform/terraform output     # repositórios, mapeamentos OIDC e Cleanup Policies
```

Telas: Projects, Repositories, Manage Integrations, Global Roles e Packages Settings.

## Bloco 3. Build ao vivo (15 min)

Slides: uma tag gera wheel, lock, imagem e build info; o build sai enxuto, rápido e reproduzível.

O commit da 1.5.0 já está em `main`, sem tag (preparação, seção 8, passo 7). Os arquivos editados nesse commit foram:

| Arquivo | Mudança |
| --- | --- |
| `src/pyapp/app.py` | Uma mudança visível no app |
| `pyproject.toml` | `version = "1.5.0"` |
| `requirements.lock` e `requirements-dev.lock` | Refeitos com `--upgrade` |
| `config/supported-versions.json` | `["1.4.2", "1.5.0"]` |

Ao vivo, crie a tag **(muda o ambiente)** e acompanhe o workflow `pyapp`:

```bash
git pull origin main
git tag v1.5.0 && git push origin v1.5.0
gh run list --workflow release.yml --limit 1
gh run watch                                   # escolha a execução da tag v1.5.0
```

Depois do build, confira no Artifactory (só leitura):

```bash
jf rt search "pyapp-docker-dev-local/pyapp/1.5.0-1/manifest.json"      # imagem e propriedades
jf rt search "pyapp-generic-dev-local/pyapp/1.5.0/1/"                  # lock, relatórios e sbom.cdx.json
```

O número do build é o número da execução do workflow. Anote-o para o bloco 6:

```bash
gh run list --workflow release.yml --json number,headBranch -q '.[] | "\(.headBranch) \(.number)"'
```

Telas: Builds (commit, dependências e artefatos com checksum), Packages e Artifacts.

## Bloco 4. Segurança (20 min)

Slides: as mesmas políticas agem do editor ao cluster; quatro políticas; como o Xray decide.

**Editor:** varredura local das dependências pelo Xray (só leitura):

```bash
jf audit --project=pyapp
```

**Pull request barrado:** o PR com a biblioteca vulnerável já está aberto (preparação, seção 8, passo 8). Mostre o comentário do Frogbot e o job `candidate-image`, que constrói a imagem do PR sem publicar e falha no Xray. Para rodar de novo ao vivo **(muda o ambiente)**:

```bash
gh pr list
gh pr checks <número do PR>
gh run rerun <id da execução> --failed        # id em: gh run list --workflow pr.yml
```

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `.github/workflows/pr.yml` | Jobs `checks`, `candidate-image` e `frogbot` |
| `ci/build-image.sh` | `CACHE_EXPORT=0`: o PR lê o cache sem gravar |
| `requirements.lock` no PR | A versão vulnerável da biblioteca |

**Build barrado:** em `ci/publish-image.sh`, a varredura `jf docker scan --project=pyapp` roda antes do push. Se a política barrar, nada é publicado.

**SBOM da imagem em produção** (só leitura):

```bash
jf rt download "pyapp-generic-prod-local/pyapp/1.4.2/1/sbom.cdx.json" ./ --flat
jq '.components | length' sbom.cdx.json
```

Telas: Scans List, Watches & Policies e Reports. O pacote malicioso aparece na imagem de exemplo que o trial oferece.

## Bloco 5. Cadeia e atestação (10 min)

Slides: cada versão em produção tem prova de origem e de conteúdo.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `ci/finalize-build.sh` | Publica o build info, varre o build e cria o Release Bundle assinado com a chave `pyapp-rb` |
| `requirements.lock` publicado em `pyapp-generic-*-local` | O lock que acompanha cada imagem |

Telas: Builds, Release Lifecycle e aba Evidence dos pacotes. Se o trial não criar evidência assinada (preparação, seção 6), mostre o build info e o Release Bundle.

## Bloco 6. Promoção e deploy (15 min)

Slides: a mesma imagem sobe de DEV para PROD, sem novo build.

Os números de build das tags `v1.4.3` e `v1.5.0` saem do mesmo comando do bloco 3:

```bash
gh run list --workflow release.yml --json number,headBranch -q '.[] | "\(.headBranch) \(.number)"'
```

**Promoção barrada:** tente levar a `1.4.3-1` de QA para PROD **(muda o ambiente)**. O `jf build-scan` reprova e nada é promovido:

```bash
gh workflow run pyapp-promote -f build_name=pyapp -f build_number=<número do build da v1.4.3> -f alvo=prod
gh run watch
```

**Promoção aprovada:** leve a `1.5.0-1`, que o lançamento já deixou em QA, para PROD **(muda o ambiente)**. O ambiente `prod` do GitHub pede aprovação; aprove na tela da execução:

```bash
gh workflow run pyapp-promote -f build_name=pyapp -f build_number=<número do build da v1.5.0> -f alvo=prod
gh run watch
```

O job promove, cria um cluster kind, implanta pelo digest e testa `/health` e `/version`.

**Volta de versão:** implante a versão anterior, que continua em PROD, sem novo build nem nova promoção **(muda o ambiente)**:

```bash
gh workflow run pyapp-deploy -f ambiente=prod -f tag=1.4.2-1
gh run watch
```

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `ci/promote.sh` | Portão do Xray e promoção repositório por repositório |
| `ci/deploy.sh` | Digest lido no repositório do ambiente; o deploy nunca usa a tag |
| `deploy/helm/pyapp/values.yaml` | Só `image.repository` e `image.digest`, sem campo de tag |

Telas: Builds (histórico de promoção) e GitHub Actions.

## Bloco 7. Rebuild automático (15 min)

Slides: uma CVE nova gera a próxima imagem, sem tocar no código; `1.4.2-1` e `1.4.2-2` lado a lado.

Ligue o rebuild e a watch de PROD **(muda o ambiente)**:

```bash
gh workflow enable pyapp-image-rebuild
terraform -chdir=platform/terraform apply -var prod_watch_active=true
```

Na tela da watch `pyapp-prod`, aplique a watch ao conteúdo existente ("Apply on existing content"). A violação na `1.4.2-1` dispara o webhook, o relay e o workflow `pyapp-image-rebuild`:

```bash
gh run list --workflow rebuild.yml --limit 1
gh run watch
```

Reserva, se o webhook não chegar **(muda o ambiente)**:

```bash
gh workflow run pyapp-image-rebuild -f upgrade_package=<biblioteca>
```

Depois do rebuild, compare as duas imagens (só leitura):

```bash
jf rt download "pyapp-generic-dev-local/pyapp/1.4.2/2/mudancas.txt" ./ --flat
cat mudancas.txt                                  # pacotes Debian, Python e bibliotecas que mudaram
```

A `1.5.0`, em dia, não ganha imagem nova. A `1.4.2-2` segue para QA pelos mesmos portões.

Arquivos para abrir:

| Arquivo | O que mostrar |
| --- | --- |
| `.github/workflows/rebuild.yml` | Gatilhos: webhook, agenda semanal, merge do Frogbot e disparo manual |
| `ci/rebuild.sh` | Lock refeito, imagem candidata, comparação de pacotes, testes e fumaça |
| `tools/xray-webhook-relay/relay/server.py` | O relay que converte o webhook do Xray em `repository_dispatch` |

Telas: Watch Violations, Threat Hub e Builds.

## Bloco 8. Operação e IA (5 min)

Slides: a plataforma responde o que roda onde, por consulta ou por IA.

**Consulta de rastreio:** as consultas AQL estão em [docs/consultas.md](consultas.md). Salve uma delas num arquivo `consulta.aql` e rode (só leitura):

```bash
jf rt curl -XPOST /api/search/aql -H "Content-Type: text/plain" -d @consulta.aql
```

**IA:** com o MCP Server da JFrog configurado no Claude Code (preparação, seção 3), pergunte: "quais imagens usam esta versão do urllib3?".

**Retenção:** `platform/terraform/cleanup.tf` mostra as Cleanup Policies, só em DEV e no cache do build.

Telas: OneModel GraphQL, Integrations e Cleanup Policies.

## Bloco 9. Evolução e perguntas (5 min)

Sem comandos. As telas de Advanced Security, Curation, AppTrust e Runtime aparecem bloqueadas no trial.

## Depois da demonstração

- Desligue o rebuild e a watch de PROD **(muda o ambiente)**: `gh workflow disable pyapp-image-rebuild` e `terraform -chdir=platform/terraform apply -var prod_watch_active=false`.
- Para repetir do zero, apague o fork e crie outro, com um trial novo, ou volte o trial a um estado limpo com `terraform destroy` e `apply` e refaça a seção 8 da preparação.
