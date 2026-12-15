![Loonar · Plataforma JFrog na prática: do commit à produção, com segurança](banner-loonar-jfrog-usecases.png)

# Especificação: pyapp na Plataforma JFrog

Esta especificação detalha o projeto que o `CLAUDE.md` manda construir por fases. Ela vem da proposta de demonstração de 11/12/2026, ajustada para implementação. Os fatos do trial foram conferidos em 11/12/2026, só por leitura de telas e APIs de consulta.

Os modelos de código dos anexos passaram por hadolint, shellcheck e actionlint, mas ainda não rodaram contra o trial. Teste cada um na sua fase e confira as flags com `jf <comando> --help`.

| Seção | Assunto | Fases |
| --- | --- | --- |
| §1 | Caso de uso, regra de versões e app | 1 |
| §2 | O que o trial libera | todas |
| §3 | Arquitetura no Artifactory e plataforma como código | 2 |
| §4 | Build: boas práticas e otimização | 3 e 4 |
| §5 | Testes de segurança | 2 e 4 |
| §6 | Cadeia de fornecimento e atestação | 2 e 4 |
| §7 | Rebuild automático da imagem | 6 |
| §8 | Promoção e implantação | 5 |
| §9 | Operação, governança e IA | 7 |
| §10 | Dados da demo e roteiro | 7 |
| §11 | Preparação, riscos e critérios de sucesso | 7 |
| §12 | Limites do trial e caminho de evolução | consulta |
| Anexos A a H | Modelos de código | 3 a 6 |

## Resumo

O projeto leva um app Python do commit ao deploy dentro da Plataforma JFrog, com segurança e rastreio em cada etapa, usando só o que o trial Enterprise X libera. O caso gera três artefatos ligados entre si: o wheel `pyapp-1.4.2-py3-none-any.whl`, o `requirements.lock` com hashes e a imagem `pyapp:1.4.2-1`. A imagem ganha nova versão (`1.4.2-2`, `1.4.2-3` e assim por diante) sempre que o sistema operacional ou uma biblioteca Python receber correção de segurança, mesmo sem mudança no código.

O que o projeto precisa demonstrar:

- **Build confiável e rápido:** dependências entram só pelo Artifactory, com cache de PyPI, Docker Hub e Debian. O build info liga commit, dependências e artefatos por checksum.
- **Segurança em quatro gates:** o Xray barra pull request, build, download e promoção quando acha CVE grave com correção, pacote malicioso ou licença proibida.
- **Cadeia de fornecimento atestada:** SBOM em SPDX ou CycloneDX acompanha cada imagem, e o Release Bundle assinado registra cada versão. A evidência assinada entra se o teste no trial passar.
- **Rebuild automático:** um CVE novo no Debian ou numa biblioteca Python gera a próxima versão da imagem, que passa pelos mesmos gates.
- **Implantação controlada:** a imagem sobe de DEV para QA e PROD por promoção de build, e o deploy usa o digest aprovado.

Limites: o trial vale até 24/12/2026 e é do plano Enterprise X. Advanced Security, Curation, Catalog, Runtime, AppTrust, AI Catalog e Connect aparecem bloqueados e entram só como caminho de evolução. A promoção de Release Bundle entre estágios acabou em 31/07/2026; o projeto usa o bundle só como registro assinado e promove por build. O sucessor é o AppTrust.

## 1. Caso de uso e regra de versões

O app de exemplo se chama `pyapp` e está na versão 1.4.2. A versão do app só muda com código novo; a versão da imagem muda também quando o sistema operacional ou as bibliotecas Python precisam de correção.

| Artefato | Nome | Repositório no Artifactory | Quando muda |
| --- | --- | --- | --- |
| Wheel | `pyapp-1.4.2-py3-none-any.whl` | `pyapp-pypi-dev-local`, depois QA e `pyapp-pypi-release-local` | Só com nova versão do app |
| Lock de dependências | `requirements.lock`, com hash de cada pacote | `pyapp-generic-dev-local`, em `pyapp/1.4.2/<N>/` | Quando uma dependência Python muda, inclusive por segurança |
| Imagem Docker | `pyapp:1.4.2-<N>` | `pyapp-docker-dev-local`, depois QA e PROD | Quando o app, o lock ou a imagem base mudam |

Regras:

1. A versão do app segue o formato X.Y.Z, compatível com a PEP 440. "Versão Apache" foi tratada como esse formato semântico; ajuste se a regra da equipe for outra.
2. O nome do wheel inclui as tags de Python, ABI e plataforma, exigidas pela PEP 427. Por isso `<app>-<versão>` vira `pyapp-1.4.2-py3-none-any.whl`.
3. A imagem usa o nome `pyapp` e a tag `<versão do app>-<N>`. N começa em 1 a cada versão nova do app e sobe 1 a cada rebuild. Nenhuma tag é reaproveitada ou sobrescrita.
4. O wheel é gerado uma vez por versão do app. Todo rebuild de imagem baixa o mesmo wheel de `pyapp-pypi-release-local` e muda só o lock ou a base.
5. O `manifest.json` de cada imagem recebe as propriedades `app.version`, `image.rev`, `base.digest`, `lock.sha256`, `vcs.commit` e `rebuild.reason` (`lancamento` ou `dependencias`). Elas respondem por consulta (AQL ou GraphQL) quais imagens usam uma base ou uma biblioteca.

Exemplo de histórico de uma mesma versão do app:

| Imagem | Wheel | Lock | Base | Motivo |
| --- | --- | --- | --- | --- |
| `pyapp:1.4.2-1` | 1.4.2 | revisão 1 | digest A | Lançamento do app |
| `pyapp:1.4.2-2` | 1.4.2 | revisão 1 | digest B | Correção de segurança no Debian da base |
| `pyapp:1.4.2-3` | 1.4.2 | revisão 2 | digest B | Correção de segurança numa biblioteca Python |
| `pyapp:1.5.0-1` | 1.5.0 | nova | atual | Nova versão do app |

### O app

- Python 3.13, layout `src/pyapp`, backend de build hatchling e versão fixa no `pyproject.toml`.
- FastAPI com duas rotas: `GET /health` devolve `{"status": "ok"}`; `GET /version` devolve `{"app": "<versão do pacote>", "image": "<PYAPP_IMAGE_VERSION ou dev>"}`. A rota `/version` mostra na demo que o rebuild muda a imagem sem mudar o app.
- Console script `pyapp`, que sobe o uvicorn. Host e porta vêm de `PYAPP_HOST` (padrão `0.0.0.0`, com justificativa para o Bandit) e `PYAPP_PORT` (padrão `8080`).
- Dependências com faixas, sem versão exata, no `pyproject.toml`: `fastapi`, `uvicorn` e `requests`. O `requests` atende um cliente HTTP simples do app (por exemplo, uma consulta opcional a um serviço em `PYAPP_UPSTREAM_URL`) e traz o urllib3, a biblioteca da demo de CVE.
- Extra `dev`: pytest, pytest-cov, httpx (para o TestClient), ruff, bandit, pip-tools, build e hatchling.
- Testes cobrem as duas rotas, as variáveis de ambiente e o cliente HTTP, com a rede simulada.

Locks, gerados pelo pip-tools a partir do `pyproject.toml`:

- `requirements.lock`, de execução: `pip-compile --generate-hashes --no-emit-index-url -o requirements.lock pyproject.toml`.
- `requirements-dev.lock`, de desenvolvimento e CI: mesmo comando com `--extra dev`. Ele contém o de execução.
- `ci/check-lock.sh` copia cada lock para um arquivo temporário e roda o pip-compile sobre a cópia, sem `--upgrade`. O pip-compile mantém as versões já fixadas que ainda atendem às faixas, então a cópia só muda se o `pyproject.toml` mudou; nesse caso, o script falha. Ele também falha se os pacotes em comum tiverem versões diferentes nos dois locks. Resolve pelo `pyapp-pypi`, com a URL de `pypi_index_url` (anexo C).

## 2. O que o trial libera

A instância de avaliação mostra a assinatura "Enterprise X Trial", com 1 site e validade até 24/12/2026. A conferência de 11/12/2026 confirmou o quadro abaixo.

| Área | Liberado no trial | Uso no projeto |
| --- | --- | --- |
| Artifactory | Repositórios local, remote e virtual; 42 tipos de pacote, entre eles PyPI, Docker, OCI, Debian, Helm e Generic; Set Me Up e Pre-Built Setup | Cache de PyPI, Docker Hub e Debian; publicação de wheel, lock e imagem |
| Build e release | Build info, webhooks, REST API, AQL, OneModel GraphQL, Release Lifecycle (Release Bundles v2), Stages & Lifecycle e aba Evidence | Rastreio do build, Release Bundle como registro assinado e evidências |
| Xray | SCA de binários e contêineres, licenças, pacotes maliciosos, base de vulnerabilidades enriquecida pela JFrog, SBOM em SPDX e CycloneDX, políticas e watches, Ignore Rules, relatórios, On-Demand Scanning, Frogbot, Impact Search e Threat Hub | gates de PR, build, download e promoção; gatilho do rebuild |
| Identidade e acesso | Projects, papéis globais, permissões, tokens, SSO (SAML, OAuth e Crowd), SCIM, LDAP, integrações OIDC e GitHub App, Keys Management e conector HashiCorp Vault | CI sem token fixo e chaves de assinatura |
| Operação | Cleanup Policies, Log Analytics com Sumo Logic, monitor de storage, MCP Server, JFrog Agent Plugin e assistente Ask AI | Retenção de imagens e consultas por IA |
| Multi-site | Modos Federation e Replication na configuração do repositório | Só mostrar a tela, porque o trial tem 1 site |

Fica fora do trial:

| Recurso | Situação no trial | Efeito no projeto |
| --- | --- | --- |
| Advanced Security: contextual analysis, segredos, SAST, IaC, serviços e aplicações | Bloqueado, com botão "Contact Us" | SAST e segredos rodam com ferramentas abertas, e o resultado vai junto do build |
| Curation e Catalog | "Premium Feature – Contact us for activation" | A entrada de pacotes fica controlada por repositório remoto e políticas do Xray |
| AppTrust | Mesmo aviso | A promoção usa promoção de build, já que o Release Lifecycle não promove mais entre estágios |
| Runtime, AI Catalog e Connect | Mesmo aviso | Fora do caso |
| JFrog ML, Workers, Distribution, Edge e topologia multi-site | Ausentes | O rebuild roda no CI e o deploy sai do repositório PROD |
| Smart Archiving | Erro de licença ao abrir | Só limpeza por Cleanup Policies |

Pendência: o Launcher pede a verificação do e-mail da conta "para liberar acesso total". Fazer isso antes da fase 2.

## 3. Arquitetura no Artifactory

Tudo fica num projeto `pyapp`, com repositórios separados por tecnologia e maturidade, no padrão `<projeto>-<tecnologia>-<maturidade>-<locator>` que a JFrog recomenda.

> **Instância compartilhada.** `pyapp` é a chave padrão do projeto. Para vários participantes na mesma instância, cada fork usa a própria chave (`project_key` no Terraform, `JFROG_CLI_BUILD_PROJECT` nos scripts e a variável `PYAPP_PROJECT` no CI), e todo nome `pyapp-*` desta especificação que nomeia repositório, política, watch, grupo ou mapeamento OIDC passa a ser `<chave>-*`. Builds, Release Bundles, imagem e workflows mantêm o nome `pyapp`. A indexação do Xray é feita por repositório (`xray_index`), sem a lista global `xray_binary_manager_repos`, que tiraria da indexação os repositórios dos outros projetos. Passo a passo em `docs/preparacao.md`, seção 0.1. O CI resolve dependências só pelo Artifactory (virtuais para PyPI e Docker, remotes para Debian) e publica só em repositórios locais.

```mermaid
flowchart LR
  subgraph net["Internet"]
    hub["Docker Hub"]
    pypi["pypi.org"]
    deb["deb.debian.org"]
  end
  subgraph entrada["Artifactory: entrada"]
    rpy["pyapp-pypi-remote"] --> vpy["pyapp-pypi (virtual)"]
    rdk["pyapp-docker-remote"] --> vdk["pyapp-docker (virtual)"]
    rdb["pyapp-debian-remote<br/>pyapp-debian-security-remote"]
  end
  ci["GitHub Actions<br/>OIDC e JFrog CLI"]
  subgraph estagios["Artifactory: estágios"]
    cache["pyapp-docker-cache-local"]
    dev["DEV<br/>*-dev-local"] -->|promoção de build| qa["QA<br/>*-qa-local"]
    qa -->|promoção de build| prod["PROD<br/>*-prod-local e<br/>pyapp-pypi-release-local"]
  end
  k8s["Cluster"]
  xray{{"Xray: remotes, locais,<br/>builds e bundles"}}
  pypi --> rpy
  hub --> rdk
  deb --> rdb
  vpy --> ci
  vdk --> ci
  rdb --> ci
  ci -->|cache do BuildKit| cache
  ci -->|publica| dev
  prod -->|imagem pelo digest| k8s
  xray -.- entrada
  xray -.- estagios
```

| Repositório | Tipo | Função |
| --- | --- | --- |
| `pyapp-pypi-remote` | Remote de pypi.org | Cache e controle dos pacotes Python públicos |
| `pyapp-pypi-dev-local`, `pyapp-pypi-qa-local` | Local, estágios DEV e QA | Wheels em teste |
| `pyapp-pypi-release-local` | Local, estágio PROD | Wheel aprovado, reaproveitado em todo rebuild |
| `pyapp-pypi` | Virtual: `pyapp-pypi-dev-local` + remote | Endereço único de resolução para pip e pip-tools |
| `pyapp-debian-remote`, `pyapp-debian-security-remote` | Remotes de deb.debian.org/debian e /debian-security | Pacotes e correções de segurança do sistema operacional |
| `pyapp-docker-remote` | Remote do Docker Hub | Cache da imagem base `python:3.13-slim` |
| `pyapp-docker` | Virtual: `pyapp-docker-dev-local` + remote | Endereço da base no build Docker |
| `pyapp-docker-cache-local` | Local Docker | Cache do BuildKit; único repositório Docker que aceita sobrescrita |
| `pyapp-docker-dev-local`, `-qa-local`, `-prod-local` | Local, um por estágio | Imagens por ambiente; QA e PROD só recebem por promoção |
| `pyapp-generic-dev-local`, `-qa-local`, `-prod-local` | Local, um por estágio | `requirements.lock`, relatórios, SBOM e lista de mudanças, que acompanham a imagem na promoção |
| `pyapp-helm-local` | Local Helm OCI | Chart de implantação |

### Acesso e governança

- **CI sem segredo fixo:** o GitHub Actions troca o token OIDC do job por um token curto da JFrog, pela integração OIDC do trial.
- **Identidade por workflow:** um mapeamento OIDC para cada grupo de workflows, com o mínimo de permissão. Separe pelas claims do token do GitHub (`repository`, `workflow_ref` ou `job_workflow_ref`); confira as claims num token real antes de fixar o mapeamento.

  | Workflows | Pode |
  | --- | --- |
  | PR e Frogbot | Ler os virtuais e o cache do build e varrer no Xray |
  | Lançamento e rebuild | Ler; publicar em `*-dev-local` e `pyapp-docker-cache-local`; publicar build info; criar Release Bundle |
  | Promoção | Promover builds; é a única identidade com escrita em `*-qa-local`, `*-prod-local` e `pyapp-pypi-release-local` |
  | Deploy manual (`deploy.yml`) | Ler imagens de QA e PROD e o chart |

- **Papéis por projeto:** Developer lê e publica em DEV; Release Manager promove; Security Manager cuida de políticas e exceções. Esses papéis já vêm prontos no trial.
- **PROD só por promoção:** ninguém publica direto em QA e PROD; a promoção precisa de permissão de deploy no destino, que só a identidade de promoção tem.
- **Tags imutáveis:** ligar "Enforce Strict Tag Overwrite" em Packages Settings e não dar permissão Delete/Overwrite nos repositórios de estágio. O `pyapp-docker-cache-local` é a exceção, porque o cache do BuildKit regrava a tag `buildcache` a cada build.
- **Estágios:** ciclo DEV → QA → PROD em Stages & Lifecycle. DEV e PROD são estágios globais; o ambiente customizado `pyapp-QA` já é um estágio. Eles servem de registro; quem move artefatos é a promoção de build.
- **Xray em tudo:** indexar os repositórios locais, os caches remotos, os builds `pyapp*` e os Release Bundles.
- **Usuários:** login por SAML ou OAuth e provisionamento por SCIM aparecem só como tela na demo.

### Plataforma como código

- Terraform em `platform/terraform`, com os providers oficiais da JFrog (artifactory, project, xray e platform). Confira nomes de recursos e atributos na documentação de cada provider.
- O código cobre: projeto `pyapp`, repositórios ligados ao projeto, indexação do Xray, políticas e watches (§5), webhook do Xray para o relay (§7), integração OIDC com mapeamentos, permissões por identidade e Cleanup Policies (§9). O que o provider não cobrir vira passo manual.
- Duas variáveis servem à preparação da demo (§10): `xray_block`, que liga as ações que barram (Fail Build e Fail Pull Request) da política de segurança, e `prod_watch_active`, que liga a watch das imagens de PROD.
- O provider lê `JFROG_URL` e `JFROG_ACCESS_TOKEN` do ambiente. O estado fica local e fora do Git, porque pode guardar dados sensíveis.
- Fica manual, com passo a passo em `docs/preparacao.md`: verificação do e-mail do trial; "Enforce Strict Tag Overwrite"; chave `pyapp-rb` gerada em Keys Management (a privada não sai da plataforma); estágios, se o provider não cobrir; variáveis e ambientes do GitHub; hospedagem do relay; configuração do MCP Server no Claude Code.
- Variáveis do repositório GitHub (Settings → Variables, sem segredo): `JF_URL`, `JF_HOST`, `JF_OIDC_PROVIDER`, `PYAPP_CHART_VERSION` (versão do chart em `pyapp-helm-local`) e `PYAPP_BASE_DIGEST` (ausente, exceto na preparação da demo: o GitHub não aceita variável vazia). Ambientes: `qa`, sem aprovação, e `prod`, com revisores do papel Release Manager. Confira se o plano do GitHub permite revisores obrigatórios em repositório privado.

## 4. Build: boas práticas e otimização

O build roda no GitHub Actions com a JFrog CLI e gera um único build info com wheel, lock e imagem. O Artifactory é a única fonte de pacotes e também guarda o cache do build. Modelos nos anexos A, B e C.

Passos do lançamento, disparado por tag `vX.Y.Z`:

1. **Autenticar sem segredo:** `jfrog/setup-jfrog-cli` com `oidc-provider-name` troca o token OIDC do GitHub por um token curto da JFrog. A action também define nome (o do workflow) e número (o da execução) do build. O workflow define `JFROG_CLI_BUILD_PROJECT=pyapp` para todos os comandos usarem o mesmo projeto.
2. **Conferir a versão:** a tag precisa bater com a versão do `pyproject.toml`.
3. **Apontar o pip para o Artifactory:** `jf pip-config --repo-resolve=pyapp-pypi --repo-deploy=pyapp-pypi-dev-local`.
4. **Instalar e registrar dependências:** `jf pip install --require-hashes -r requirements-dev.lock`. O build info registra também as ferramentas de dev; o inventário de execução é o SBOM da imagem.
5. **Testar e analisar:** pytest com relatório JUnit e Bandit com saída JSON, em `reports/`.
6. **Gerar o wheel:** `python -m build --wheel --no-isolation`, com `SOURCE_DATE_EPOCH` do último commit para o wheel ser reproduzível.
7. **Gerar a imagem:** `ci/build-image.sh`, com `jf docker buildx build`, base fixada por digest e cache no Artifactory.
8. **Varrer antes de publicar:** `jf docker scan --project=pyapp` na imagem local. Se a política barrar, nada é publicado: nem imagem, nem wheel, nem lock.
9. **Publicar a imagem:** `ci/publish-image.sh` faz o push, grava as propriedades da regra de versões e publica o SBOM CycloneDX da imagem.
10. **Publicar wheel, lock e relatórios:** `jf rt upload` do wheel para `pyapp-pypi-dev-local/pyapp/X.Y.Z/` e do lock e dos relatórios para `pyapp-generic-dev-local/pyapp/X.Y.Z/<N>/`.
11. **Fechar o build:** `ci/finalize-build.sh` coleta ambiente e Git, publica o build info, roda `jf build-scan` e cria o Release Bundle assinado.
12. **Promover para QA e implantar:** o lançamento chama o workflow reutilizável `promote.yml` (§8), que promove e implanta pelo digest.

Boas práticas do Dockerfile (anexo A):

- Dois estágios: o primeiro instala dependências num ambiente virtual; o segundo copia só o ambiente e roda sem ferramentas de build.
- Base `python:3.13-slim` fixada por digest e trazida pelo virtual `pyapp-docker`.
- `apt-get upgrade` pelos remotes Debian, para a imagem nascer com as correções do dia.
- Usuário sem privilégio (UID 10001), `HEALTHCHECK` e rótulos OCI com versão, commit e digest da base.
- Credencial do Artifactory só por `--mount=type=secret`, nunca em `ARG`, `ENV` ou `COPY`.
- `pip install --require-hashes` e `.dockerignore` em lista de permissão:

  ```text
  *
  !requirements.lock
  !dist/*.whl
  ```

Otimização do build:

| Técnica | Ganho |
| --- | --- |
| Remotes de PyPI, Debian e Docker Hub como cache | Downloads repetidos saem do Artifactory, não da internet |
| Cache do BuildKit no Artifactory (`--cache-to` e `--cache-from type=registry`), em `pyapp-docker-cache-local` | Camadas sem mudança não são refeitas entre execuções; a JFrog documenta o uso com Artifactory |
| `--mount=type=cache` para o cache do pip | Reinstalação mais rápida no mesmo runner |
| Lock copiado antes do wheel no Dockerfile | Mudança de código não invalida a camada de dependências |
| Wheel gerado uma vez por versão | O rebuild da imagem pula empacotamento do app |
| Um build info para vários comandos | O mesmo nome e número juntam pip, upload e Docker num registro só |

Atenção:

- **Lock sem URL do índice:** sem `--no-emit-index-url`, o pip-compile grava no lock a URL do índice, com o token dentro.
- **Credencial na URL:** o usuário do OIDC pode ter `@`. Monte a URL com `pypi_index_url` (anexo C), que codifica usuário e token.
- **Manifesto simples:** `--provenance=false` faz a imagem subir como `manifest.json`. Com o atestado do BuildKit, ela sobe como índice (`list.manifest.json`), e propriedades e AQL apontam para o arquivo errado.
- **Cache em repositório próprio:** a tag `buildcache` é regravada a cada build e quebraria a imutabilidade dos repositórios de estágio.
- **Backend de build travado:** `--no-isolation`, com `build` e `hatchling` no lock de dev. Com isolamento, o build baixaria o backend sem hash.
- **Ambiente no build info:** `jf rt build-collect-env` grava as variáveis do passo. Rode-o em passo sem variável de credencial; a CLI tem lista padrão de exclusão (`JFROG_CLI_ENV_EXCLUDE`), mas não dependa só dela.
- **Projeto em todos os comandos:** `JFROG_CLI_BUILD_PROJECT=pyapp` no workflow e `--project=pyapp` onde a CLI aceitar, para o build info e o `jf build-scan` usarem o mesmo projeto.
- **Sem build info parcial:** todo `jfrog/setup-jfrog-cli` usa `disable-auto-build-publish: true`. Sem isso, a action pode publicar no fim do job o build info coletado, inclusive de um rebuild que não gerou versão nova.
- **Wheel no PyPI local:** depois do primeiro upload, confira se o Artifactory indexou o wheel (aba Packages). Se não indexou, publique com o comando de twine da JFrog CLI, se a versão instalada tiver.
- **Plataforma única:** a imagem é `linux/amd64`. Cluster arm64 exige build multiplataforma com `--push`, que muda o manifesto para índice; ajuste propriedades e AQL nesse caso.
- **Builder do buildx:** o cache em registro exige o driver docker-container. No CI a `docker/setup-buildx-action` cria esse builder; na máquina local, use `docker buildx create --use`.

## 5. Testes de segurança da aplicação e da imagem

O Xray aplica as mesmas políticas do editor ao cluster, em seis momentos. A JFrog recomenda essa sequência: código e manifestos no PR, binários antes do upload e build depois de publicado.

| Momento | O que roda | Ação que barra | Onde aparece |
| --- | --- | --- | --- |
| Editor | Plugin do Xray no VS Code ou JetBrains e `jf audit` | Nenhuma: só avisa | Máquina do dev |
| Pull request | Frogbot `scan-pull-request` sobre o lock e varredura da imagem candidata | Fail Pull Request e job reprovado | Comentário e checks do PR |
| Build | `jf docker scan` antes do push e `jf build-scan` depois | Fail Build | Scans List → Builds |
| Repositório | Indexação contínua de wheel e imagem | Block download (em descontinuação) | Scans List → Repositories |
| Promoção | `jf build-scan` antes de promover | Fail Build, que barra a promoção | Scans List → Builds e histórico de promoção |
| Depois do deploy | Reavaliação com CVE nova, Threat Hub e Impact Search | Webhook que dispara o rebuild | Watch Violations e Xray Overview |

### Workflows de PR

`pr.yml` roda em todo pull request para `main`:

- ruff (lint e formato) e pytest com cobertura;
- `ci/check-lock.sh`;
- Bandit (SAST), gitleaks e Hadolint, com relatórios guardados como artefato do workflow. Use o binário do gitleaks: a `gitleaks-action` pede licença em repositório de organização;
- `jf audit --project=pyapp --requirements-file=requirements-dev.lock` (SCA pelo Xray, a partir do lock; sem o `--requirements-file`, o `jf audit` resolve o `pyproject.toml` e pega as versões mais novas das faixas); a saída SARIF pode ir para a aba Security do GitHub;
- job **imagem candidata**: gera o wheel, constrói a imagem com `CACHE_EXPORT=0 IMAGE_REV=pr<número> ci/build-image.sh` e roda `jf docker scan --project=pyapp`. Nada é publicado. Se a política barrar, o job falha e o PR mostra a imagem reprovada pelo Xray;
- Frogbot `scan-pull-request`, que comenta o PR e o reprova pela ação Fail Pull Request.

`frogbot-scan.yml` roda o Frogbot `scan-repository` uma vez por dia e abre PR com a versão corrigida de cada dependência vulnerável. Siga a documentação do Frogbot para o evento do PR, a autenticação e as variáveis de projetos pip. Se o Frogbot não aceitar OIDC, use um token de escopo mínimo guardado como secret do GitHub.

### Políticas e watches

- **Segurança:** severidade mínima High, com "Except if a Fix Version is not available" ligado. Ações: Fail Pull Request e Fail Build (ligadas por `xray_block`) e Trigger webhook (só na watch de PROD).
- **Pacote malicioso:** regra do tipo Malicious Packages, com Fail Build.
- **Licença:** lista de licenças proibidas definida pelo jurídico do cliente, com Fail Build. Na demo, use uma lista de exemplo, marcada como tal no Terraform.
- **Risco operacional:** componente em fim de vida gera violação, sem bloquear.
- **Watches:** `pyapp-builds` para os builds `pyapp*`; `pyapp-prod` para os repositórios Docker e PyPI de PROD, com Trigger webhook e `active` controlado por `prod_watch_active`; `pyapp-release-bundles` para os Release Bundles.
- **Exceções:** Ignore Rules com prazo e justificativa, criadas só pelo papel Security Manager.

### O que cada artefato recebe

- **Código e dependências Python:** SCA, licenças, pacotes maliciosos e SBOM pelo `jf audit`, que também sai em CycloneDX e SARIF.
- **Imagem:** pacotes Debian e Python de todas as camadas, com severidade da pesquisa de segurança da JFrog e versão de correção. O `ci/publish-image.sh` gera o SBOM CycloneDX da imagem e o publica em `pyapp-generic-dev-local/pyapp/X.Y.Z/<N>/sbom.cdx.json`, que acompanha a imagem na promoção.
- **Lacunas do trial:** SAST, segredos e análise de alcance pertencem ao Advanced Security, bloqueado. Bandit, gitleaks e Hadolint cobrem a demo. São ferramentas abertas, fora da JFrog, e o resultado vai para o Artifactory junto do build.
- **Relatórios:** Xray Reports de vulnerabilidades, licenças e violações, mais exportação de SBOM em SPDX ou CycloneDX.

## 6. Cadeia de fornecimento e atestação

A cadeia fica fechada em três pontos: tudo entra pelos remotes do Artifactory, todo build gera um registro imutável e cada versão que chega à produção tem um Release Bundle assinado. A evidência assinada com `jf evd` é documentada como recurso do Enterprise+. No trial Enterprise X, a aba Evidence aparece nos pacotes, mas a criação precisa ser testada.

| Controle | Como funciona | Prova para auditoria |
| --- | --- | --- |
| Entrada controlada | pip, apt e Docker resolvem só por `pyapp-pypi`, remotes Debian e `pyapp-docker`; o runner pode ficar sem saída direta para a internet | Lista de dependências no build info |
| Lock com hashes | `--require-hashes` recusa pacote com hash diferente do lock | `requirements.lock` publicado com a imagem |
| Build info | Registro com commit, ambiente, dependências e artefatos com SHA-256 | Tela Builds e APIs |
| Imutabilidade | Tag Docker sem sobrescrita, repositório de release sem republicação e armazenamento por checksum | Propriedades e checksums de cada artefato |
| Release Bundle v2 | Conjunto imutável e assinado, com versão própria; chave em Keys Management | Assinatura e conteúdo de cada versão |
| SBOM | CycloneDX ou SPDX do Xray, guardado no Generic e ligado à imagem pelo caminho e pelas propriedades | Arquivo do SBOM por versão de imagem |
| Actions fixadas | Cada action do GitHub fixada pelo SHA do commit | Diff do workflow |
| Evidência assinada | `jf evd create` monta o predicado in-toto em envelope DSSE, e o Artifactory confere a assinatura com a chave pública cadastrada | `jf evd verify` antes do deploy |
| Chaves | `jf evd generate-key-pair` cria par ECDSA P-256 e envia a chave pública; a privada fica em secret do GitHub e nunca no repositório | Chave pública cadastrada na plataforma |

Evidências previstas, se a criação funcionar no trial. O comando aceita como alvo artefato, pacote, build ou Release Bundle. Nesse caso, crie `ci/evidence.sh` e chame-o depois do `finalize-build.sh`.

| Evidência | Alvo | Tipo de predicado |
| --- | --- | --- |
| Proveniência do build | Imagem | `https://slsa.dev/provenance/v1` |
| Resultado dos testes | Wheel | `https://in-toto.io/attestation/test-result/v0.1` |
| Varredura de vulnerabilidades | Imagem | `https://in-toto.io/attestation/vulns` |
| SBOM | Imagem | `https://cyclonedx.org/bom` |
| SAST, segredos e lint do Dockerfile | Release Bundle | Tipo próprio da empresa |
| Motivo do rebuild e mudanças de pacotes | Imagem | Tipo próprio da empresa |
| Aprovação de QA | Release Bundle | `https://jfrog.com/evidence/approval/v1` |

Plano B, se o trial recusar a criação de evidência: os mesmos relatórios sobem como artefatos do build info, com propriedades que os ligam à imagem. A assinatura fica por conta do Release Bundle, e a evidência entra no roteiro como recurso do Enterprise+.

A promoção de build apaga as evidências presas ao build. Por isso as evidências ficam na imagem, no wheel ou no Release Bundle.

### Teste no trial: `platform/check-trial.sh`

Roda na fase 2, com confirmação, porque grava no trial. Usa o build `pyapp-check` e o caminho `check/` dos repositórios de DEV e QA.

1. `jf evd create` num arquivo de teste e `jf evd verify` em seguida.
2. Build de teste com um arquivo em `pyapp-generic-dev-local` e um wheel mínimo em `pyapp-pypi-dev-local`, promovido como faz o `ci/promote.sh`: `jf rt copy --build` para cada destino de QA e status QA gravado no build. Confere se cada cópia levou só o artefato do seu repositório. (Em 14/12/2026, o trial recusou `jf rt build-promote --source-repo` com "Unable to find artifacts of build ... from pyapp-build-info repo".)
3. `jf release-bundle-create` do build de teste com a chave `pyapp-rb`.
4. `jf build-scan` do build de teste.

O resultado de cada passo vai para `docs/progresso.md`. Se o passo 1 falhar, adote o plano B. Se o passo 2 falhar, ajuste `ci/promote.sh` antes da fase 5. Ao final, proponha apagar os dados de teste e peça confirmação.

## 7. Rebuild automático da imagem

Uma rotina gera `pyapp:X.Y.Z-(N+1)` só quando o conteúdo da imagem muda e a nova versão passa nos testes e nas políticas do Xray. O wheel e o código não mudam: o Xray avisa, o CI decide e a promoção passa pelos mesmos gates do lançamento. Modelos nos anexos D e E.

```mermaid
flowchart TD
  t1["Violação do Xray<br/>webhook e relay"] --> wf
  t2["Agenda semanal"] --> wf
  t3["Merge de PR do Frogbot<br/>com o lock corrigido"] --> wf
  t4["Manual, após Threat Hub<br/>ou Impact Search"] --> wf
  wf["pyapp-image-rebuild<br/>uma versão do app por vez"] --> cand["Lock refeito e imagem candidata<br/>com a base atual"]
  cand --> d1{"Algum pacote mudou?"}
  d1 -->|não| fim1["Fim, sem versão nova"]
  d1 -->|sim| teste["Testes, fumaça e varredura do Xray"]
  teste --> d2{"Passou?"}
  d2 -->|não| fim2["Falha visível, nada publicado"]
  d2 -->|sim| pub["Publica X.Y.Z-N+1,<br/>build info e Release Bundle"]
  pub --> prom["Promoção para QA<br/>pelos mesmos gates"]
```

Gatilhos:

- **Violação do Xray:** o Xray reavalia o que já está indexado quando surge ameaça nova. A watch `pyapp-prod` usa a ação Trigger webhook, e o relay converte o aviso em `repository_dispatch` do tipo `xray-violation`.
- **Agenda semanal:** pega atualizações da base e do Debian que ainda não geraram violação.
- **Frogbot:** o `scan-repository` abre PR com a versão corrigida da biblioteca; o merge em `main` muda o `requirements.lock` e dispara o rebuild.
- **Manual:** o Threat Hub e o Impact Search mostram quais imagens uma CVE nova atinge, e o time dispara o workflow, com o pacote opcional em `upgrade_package`.

Lógica do workflow:

1. Ler as versões suportadas em `config/supported-versions.json` e rodar uma por vez.
2. Usar scripts e Dockerfile de `main` e trazer da tag `vX.Y.Z` o código, o `pyproject.toml` e os locks.
3. Achar a maior revisão N da versão em DEV, QA e PROD. A nova imagem recebe N+1 e é comparada com a imagem N.
4. Baixar o mesmo wheel de `pyapp-pypi-release-local`.
5. Refazer o lock com `pip-compile --upgrade`, sem mudar as faixas do `pyproject.toml`; com pacote apontado pelo gatilho, usar `--upgrade-package`. Se o lock mudou, rodar os testes do app contra ele.
6. Construir a candidata com o digest atual de `python:3.13-slim` e o `apt-get upgrade` pelo remote Debian.
7. Comparar as listas de pacotes das duas imagens: Debian (`dpkg-query`), versão do Python e bibliotecas (`importlib.metadata`, porque a imagem não tem pip). Se forem iguais, encerrar sem versão nova.
8. Rodar o teste de fumaça: subir o contêiner, esperar `/health` e conferir a imagem em `/version`.
9. Publicar com `rebuild.reason=dependencias`, depois do `jf docker scan`; subir o lock e a lista de mudanças para o Generic.
10. Fechar o build info, criar o Release Bundle e disparar a promoção para QA.
11. Se o lock mudou e `main` está na mesma versão do app, abrir PR com o lock novo.

Regras de controle:

- A versão do app nunca muda no rebuild; só N sobe.
- Só recebem rebuild as versões listadas em `config/supported-versions.json`.
- Um rebuild por vez, pela concorrência do workflow e `max-parallel: 1`.
- As versões anteriores ficam disponíveis para rollback; Cleanup Policies apagam só candidatas não promovidas.

Atenção:

- **N vem de todos os estágios:** calcular N só por PROD faz a nova tag colidir com uma candidata antiga em DEV.
- **Python fora do dpkg:** o Python da imagem oficial não é pacote Debian. Sem `python --version` na comparação, uma correção do CPython passa despercebida.
- **Build por versão:** na matriz, cada versão do app usa número de build próprio (`<execução>-<versão>`); senão, os builds se misturam.
- **Entrada do webhook:** valide o nome do pacote que chega pelo `repository_dispatch` antes de usar.
- **`set -e` com `&&`:** num script com `set -e`, uma falha no meio de `a && b` não encerra o script. Use `if` ou linhas separadas para passos que precisam parar o fluxo.

### Relay do webhook: `tools/xray-webhook-relay`

- Antes de escrever: confira se o webhook do Xray aceita corpo e cabeçalhos personalizados. Se aceitar, ele pode chamar o GitHub direto, e o relay deixa de existir.
- Python, uma rota `POST`, sem estado.
- Valida um segredo compartilhado num cabeçalho, com comparação em tempo constante.
- Extrai do payload do Xray o pacote, a CVE e o caminho da imagem, de onde sai a versão do app. Capture um payload real antes de escrever o parser, com o próprio relay em modo de registro, sem serviço de terceiros.
- Chama `POST /repos/{owner}/{repo}/dispatches` com `event_type: xray-violation` e `client_payload` `{app_version, package, cve}`, **um disparo por alerta**: um alerta traz todas as violações da watch (21 no payload real), e o rebuild refaz todas as versões suportadas a cada disparo. `app_version` e `cve` levam listas separadas por vírgula (até 5 CVEs). `package` só vem preenchido quando todas as violações são de um único pacote Python; com Debian, o interpretador ou mais de um pacote, vem vazio e o rebuild atualiza tudo. O Xray pode mandar o mesmo alerta duas vezes: o relay ignora o `alert_id` repetido.
- Lê segredo compartilhado, token do GitHub (fine-grained, com Contents: write só neste repositório) e `GH_REPO` do ambiente.
- Responde rápido (202) e registra só dados sem credencial.
- Testes com o payload capturado, anonimizado.
- Hospedagem: endereço HTTPS público, que o JFrog Cloud alcance. Pergunte onde hospedar (função serverless, contêiner ou túnel só para a demo).

## 8. Promoção e implantação

A imagem chega ao cluster por promoção, nunca por novo build: o mesmo digest aprovado em DEV vai para QA e PROD. A JFrog encerrou em 31/07/2026 a promoção de Release Bundle v2 entre estágios; criar o bundle e anexar propriedades e evidências continua possível. Por isso o projeto cria o Release Bundle como registro assinado e promove por build, com o Xray como gate. Modelos nos anexos G e H.

1. **Registrar a versão:** `ci/finalize-build.sh` cria o Release Bundle `pyapp` com a versão `X.Y.Z-N`, assinado com `pyapp-rb`.
2. **gate:** `ci/promote.sh` roda `jf build-scan` e para se a watch reprovar.
3. **Promover**, um repositório por vez, sempre por cópia: a imagem com `jf rt docker-promote --copy` da tag; o lock, os relatórios, o SBOM e o wheel com `jf rt copy --build=<build>/<número>`; e o status (QA ou PROD) com a promoção do build sem repositório de destino, que só grava o histórico. O trial recusa `jf rt build-promote --source-repo`, e a promoção sem ele copiaria todos os artefatos do build para um único repositório. Com a cópia, DEV guarda todas as imagens, o que o rebuild usa para numerar.
4. **Implantar:** o `promote.yml` chama `ci/deploy.sh <ambiente> <tag>`, que lê o digest da tag no repositório do ambiente e roda `helm upgrade --install` com o chart de `pyapp-helm-local`.
5. **Testar e aprovar:** testes de integração no ambiente. A ida para PROD exige aprovação no ambiente `prod` do GitHub, por quem tem o papel de Release Manager.
6. **Voltar versão:** o workflow manual `pyapp-deploy` (`deploy.yml`) roda o mesmo `ci/deploy.sh` com a tag anterior, que continua em PROD. Nada é reconstruído nem promovido de novo.

O `promote.yml` aceita `workflow_call` (o lançamento chama para QA) e `workflow_dispatch` (QA manual e PROD). O rebuild dispara o mesmo workflow para QA com `gh workflow run`.

| gate | Quem libera | Critério |
| --- | --- | --- |
| DEV → QA | Workflow, sem intervenção | Testes verdes e `jf build-scan` sem violação |
| QA → PROD | Release Manager, no ambiente `prod` do GitHub | Testes de QA verdes, aprovação registrada e `jf build-scan` sem violação |

### Chart Helm: `deploy/helm/pyapp`

- `image.repository` e `image.digest` obrigatórios. O template monta `repository@digest` e falha sem digest; não existe campo de tag.
- `livenessProbe` e `readinessProbe` em `/health`, porta 8080.
- `securityContext`: `runAsNonRoot`, `runAsUser: 10001`, `readOnlyRootFilesystem` (com `emptyDir` em `/tmp`), `allowPrivilegeEscalation: false`, capabilities `drop: [ALL]` e `seccompProfile: RuntimeDefault`.
- `resources` com requests e limits; Service ClusterIP da porta 80 para 8080.
- `imagePullSecrets` apontando para um secret criado fora do Git, com token de leitura do projeto.
- `helm lint` e `helm template` no PR. Publicação: `helm package` e `helm push` para `oci://<JF_HOST>/pyapp-helm-local`; a versão publicada vai na variável `PYAPP_CHART_VERSION`.

### Destino do deploy

Pergunte antes de escrever o passo de deploy. Opções:

| Destino | Vantagem | Custo |
| --- | --- | --- |
| kind dentro do job | Zero infraestrutura | Ambiente some no fim do job; não dá para mostrar o app depois |
| Runner self-hosted com kind ou k3d na máquina da demo | App visível ao vivo | Runner registrado no repositório |
| Cluster gerenciado | Mais próximo de produção | Credencial da nuvem, de preferência por OIDC |
| Docker Compose numa VM | Simples | Sem Kubernetes |

Webhooks de build avisam Slack ou Teams a cada promoção, se o cliente quiser. O AppTrust, sucessor do Release Lifecycle, devolve à plataforma os gates por estágio; no trial ele aparece bloqueado.

## 9. Operação, governança e IA

Depois do deploy, a plataforma responde quais imagens têm um pacote, quem liberou cada versão e o que precisa de rebuild. Todos os recursos abaixo apareceram liberados no trial.

- **Consultas de rastreio:** AQL (anexo F) e OneModel GraphQL encontram, por exemplo, as imagens que usam um digest de base ou uma versão de biblioteca, pelas propriedades da regra de versões. Guarde as consultas testadas em `docs/consultas.md`.
- **Impacto de CVE nova:** Threat Hub e Impact Search mostram as imagens atingidas e alimentam o gatilho manual do rebuild.
- **Relatórios de risco:** Xray Reports de vulnerabilidades, licenças, violações e risco operacional, por projeto.
- **Retenção:** Cleanup Policies só nos repositórios de DEV e no `pyapp-docker-cache-local`, com prazo e um mínimo de versões guardadas. Nunca em QA, PROD e `pyapp-pypi-release-local`, que guardam as versões de rollback. Confira no trial os critérios disponíveis (idade, último download e versões a manter). Apagar uma cópia em DEV não atrapalha o rebuild, que numera pelas imagens dos três estágios.
- **Avisos:** webhooks de build, promoção e Xray mandam eventos para Slack, Teams ou sistema de chamados; o Xray também abre ticket no Jira pela integração nativa.
- **Logs de acesso:** Log Analytics com Sumo Logic, para auditoria de downloads e acessos.
- **IA no dia a dia:** o MCP Server da JFrog (botão Set Up em Integrations) e o JFrog Agent Plugin deixam agentes como Claude Code, Cursor e Copilot consultarem pacotes, vulnerabilidades e builds. O assistente Ask AI responde dúvidas dentro da plataforma.
- **Configuração como código:** o Terraform da fase 2 recria o ambiente em outro cliente ou num trial novo.

## 10. Dados da demo e roteiro

### Dados da demo

O roteiro precisa de quatro cenas prontas antes da demo:

| Cena | Seção | Como fica pronta |
| --- | --- | --- |
| Build ao vivo | 3 | Commit da 1.5.0 em `main`, sem a tag |
| PR barrado e imagem do PR reprovada | 4 | PR aberto com a biblioteca vulnerável |
| Promoção barrada | 6 | `1.4.3-1` em QA, com violação |
| Rebuild automático | 7 | `1.4.2-1` em PROD, com base antiga e biblioteca vulnerável |

Com o bloqueio ligado, os gates barrariam as versões vulneráveis. Por isso a preparação desliga o bloqueio de forma explícita e registrada, cria essas versões e religa o bloqueio antes da demo.

1. **Biblioteca:** rode `jf audit` com versões antigas do urllib3 (ou de outra dependência do app) e escolha uma com CVE de severidade High ou maior e versão de correção dentro das faixas do `pyproject.toml`.
2. **Base antiga:** escolha o digest de uma tag de patch antiga da mesma linha, como `python:3.13.<patch antigo>-slim`, puxada por `pyapp-docker`.
3. **gates em modo aviso e rebuild parado:** `terraform apply -var xray_block=false -var prod_watch_active=false` e `gh workflow disable pyapp-image-rebuild`, com confirmação. As políticas continuam gerando violações, mas não barram; a agenda e os merges em `main` não geram imagem nova antes da hora.
4. **1.4.2-1 em PROD:** gere os dois locks com `--upgrade-package '<biblioteca>==<versão vulnerável>'`, preencha a variável `PYAPP_BASE_DIGEST` do GitHub com o digest antigo e crie a tag `v1.4.2`. O lançamento gera a imagem e promove para QA; promova para PROD.
5. **1.4.3-1 em QA:** mude só a versão para 1.4.3 no `pyproject.toml`, com os mesmos locks vulneráveis, e crie a tag `v1.4.3`. O lançamento a deixa em QA. Não promova: ela é a promoção barrada da seção 6.
6. **Volta ao normal:** apague `PYAPP_BASE_DIGEST` e rode `terraform apply -var xray_block=true`. A watch de PROD e o rebuild continuam desligados.
7. **1.5.0 pronta para a seção 3:** em `main`, faça uma mudança visível no app, mude a versão para 1.5.0, refaça os locks com `--upgrade` (sem a versão vulnerável) e inclua 1.5.0 em `config/supported-versions.json`. Abra um PR: o job de imagem candidata confirma que ela passa no Xray. Faça o merge sem criar a tag; a tag `v1.5.0` sai ao vivo na seção 3.
8. **PR vulnerável:** num branch a partir de `main`, troque a biblioteca pela versão vulnerável nos dois locks e abra o PR. Com o bloqueio ligado, o Frogbot reprova o PR e o job de imagem candidata falha. Deixe o PR aberto, sem merge; na demo, rode os jobs de novo para mostrar ao vivo.
9. **Na demo, seção 7:** reative o rebuild (`gh api -X PUT 'repos/{owner}/{repo}/actions/workflows/rebuild.yml/enable'`; num fork, `gh workflow enable <nome>` não acha workflow no estado `disabled_fork`), ligue a watch `pyapp-prod` e aplique-a ao conteúdo existente (confira no trial a opção "Apply on existing content" ou a API equivalente). A violação dispara o webhook, o relay e o rebuild, que gera `1.4.2-2`; a 1.5.0, em dia, não ganha imagem nova. Reserva: disparo manual do `pyapp-image-rebuild`.

Registre em `docs/preparacao.md` cada passo, os valores escolhidos e a data.

### Roteiro da apresentação

A apresentação cabe em 100 minutos e segue a vida do app, do commit ao rebuild. Os pipelines rodam ao vivo; os passos lentos têm uma execução gravada de reserva. O `docs/roteiro-demo.md` é material para cliente: é rascunho e precisa de revisão humana antes do uso.

| Seção | Tempo | O que mostrar | Telas do JFrog |
| --- | --- | --- | --- |
| 1. Caso de uso | 5 min | App Python, três artefatos e a imagem que envelhece sem mudar o código | Get Started |
| 2. Fundação | 10 min | Projeto, repositórios por maturidade, remotes, OIDC, papéis e tags imutáveis | Projects, Repositories, Manage Integrations, Global Roles, Packages Settings |
| 3. Build ao vivo | 15 min | Tag `v1.5.0` gera wheel, lock, imagem, SBOM e build info | Builds, Packages, Artifacts |
| 4. Segurança | 20 min | PR com biblioteca vulnerável barrado pelo Frogbot e imagem do PR reprovada pelo Xray; pacote malicioso na imagem de exemplo do trial; SBOM da imagem | Scans List, Watches & Policies, Reports |
| 5. Cadeia e atestação | 10 min | Build info, Release Bundle assinado e evidências, ou o plano B | Release Lifecycle, aba Evidence |
| 6. Promoção e deploy | 15 min | Promoção da 1.4.3-1 barrada pelo Xray, promoção da 1.5.0-1 aprovada, deploy pelo digest e volta de versão | Builds, GitHub Actions |
| 7. Rebuild automático | 15 min | Violação gera `1.4.2-2` sem mudar o código; comparação de pacotes e SBOM; nova promoção | Watch Violations, Threat Hub, Builds |
| 8. Operação e IA | 5 min | Consulta GraphQL e pergunta ao MCP Server pelo Claude Code: "quais imagens usam esta versão do urllib3?"; retenção por Cleanup Policies | OneModel GraphQL, Integrations, Cleanup Policies |
| 9. Evolução e perguntas | 5 min | O que Advanced Security, Curation, AppTrust e Runtime acrescentam ao mesmo fluxo | Telas de recurso bloqueado |

## 11. Preparação, riscos e critérios de sucesso

A preparação tem um teste que decide o roteiro: criar evidência no trial (§6). O resto é configuração e ensaio.

- [ ] Verificar o e-mail da conta do trial, pedido no Launcher "para liberar acesso total".
- [ ] Confirmar a data da demo diante do fim do trial em 24/12/2026; se passar disso, pedir extensão à JFrog ou recriar o ambiente com o Terraform.
- [ ] Aplicar o Terraform da fase 2 e fazer os passos manuais de `docs/preparacao.md`.
- [ ] Rodar `platform/check-trial.sh` e registrar o resultado.
- [ ] Criar variáveis e ambientes do GitHub e confirmar os revisores do ambiente `prod`.
- [ ] Hospedar o relay e testar o webhook com payload real.
- [ ] Preparar o destino do deploy, publicar o chart em `pyapp-helm-local` e testar a volta de versão com o `pyapp-deploy` em QA.
- [ ] Deixar prontas as quatro cenas da §10: 1.4.2-1 em PROD, 1.4.3-1 em QA, commit da 1.5.0 em `main` sem tag e PR vulnerável aberto.
- [ ] Configurar o MCP Server da JFrog no Claude Code e testar a pergunta da seção 8.
- [ ] Aquecer os caches dos remotes na véspera e gravar uma execução completa de reserva.

| Risco | Efeito | Saída |
| --- | --- | --- |
| Trial vence antes da demo | Perda do ambiente | Pedir extensão e recriar com o Terraform |
| Criação de evidência recusada no Enterprise X | Seção 5 sem evidência assinada | Plano B e apresentação da evidência como recurso do Enterprise+ |
| Cliente espera promoção por estágio formal | Sem Release Lifecycle, o estágio é o repositório de cada ambiente | Apresentar o AppTrust como sucessor, bloqueado no trial |
| E-mail sem verificação limita recursos | Falhas sem explicação | Verificar antes da fase 2 |
| Plano do GitHub sem revisores em repositório privado | Aprovação de PROD sem trava | Repositório público de demo ou outro plano |
| Relay sem endereço público | Gatilho do Xray não chega ao GitHub | Disparo manual como reserva |
| Rede lenta no dia | Pipeline demorado ao vivo | Execução gravada de reserva |
| Pedido de SAST ou segredos da JFrog | Expectativa frustrada | Mostrar a tela bloqueada e explicar o Advanced Security |

Critérios de sucesso, vistos pela plateia:

1. Caminho rastreável do commit até o digest em PROD, com dependências e checksums.
2. Três bloqueios reais do Xray: no PR, no build e na promoção.
3. SBOM exportado da imagem que está em PROD.
4. `1.4.2-2` gerada sem mudança de código e com menos vulnerabilidades que `1.4.2-1`.
5. Deploy por digest e rollback para a versão anterior.
6. Pergunta respondida pelo MCP Server a partir dos dados do ambiente.

## 12. Limites do trial e caminho de evolução

Os recursos bloqueados completam o mesmo fluxo e entram como próximo passo, nunca como parte da demo. A coluna de plano segue o mapa de ofertas de dezembro de 2026 e precisa de confirmação da JFrog antes de ir para proposta comercial.

| Recurso | O que acrescenta a este caso | Plano |
| --- | --- | --- |
| Advanced Security | Análise de alcance para tratar só CVE que o app usa; SAST, segredos e IaC no código e na imagem; políticas passam a ignorar CVE não aplicável, o que corta rebuilds desnecessários | Add-on para Enterprise X e Enterprise+ |
| Curation e Catalog | Bloqueio de pacote de risco na entrada dos remotes e entrega da versão aprovada; substitui o bloqueio de download do Xray, em descontinuação | Add-on para Enterprise X e Enterprise+ |
| AppTrust | Sucessor do Release Lifecycle, que parou de promover entre estágios em 31/07/2026; traz aplicações, gates por estágio e evidência contínua | Add-on só para Enterprise+ |
| Evidência assinada | Atestação de testes, varreduras e aprovações presa ao build e ao Release Bundle | Documentada como Enterprise+ |
| Runtime | Confirma que o cluster roda a imagem aprovada e prioriza o rebuild pela CVE carregada em memória | Integrity: add-on para Enterprise X e Enterprise+; Impact: só Enterprise+ |
| Distribution e Edge | Leva o Release Bundle a sites remotos ou isolados | Enterprise+ |
| Workers | Roda a lógica do rebuild e do relay dentro da plataforma, sem depender do CI | Enterprise X, mas não apareceu no trial |
| Smart Archiving | Arquiva imagens antigas em vez de apagá-las | Add-on só para Enterprise+ |

## Anexos

Modelos de partida, já revisados por linters. O endereço do Artifactory vem de `JF_HOST` (variável do GitHub ou do `.env`), e as actions aparecem pela tag só para leitura: fixe cada uma pelo SHA do commit da versão atual.

### A. Dockerfile

```dockerfile
# syntax=docker/dockerfile:1
ARG REGISTRY
ARG BASE_DIGEST

# Base python:3.13-slim pelo virtual Docker do projeto, fixada por digest
FROM ${REGISTRY}/pyapp-docker/python:3.13-slim@${BASE_DIGEST} AS base
ARG REGISTRY
# apt passa a usar os remotes Debian do Artifactory (security primeiro)
RUN sed -i \
      -e "s|http://deb.debian.org/debian-security|https://${REGISTRY}/artifactory/pyapp-debian-security-remote|" \
      -e "s|http://deb.debian.org/debian|https://${REGISTRY}/artifactory/pyapp-debian-remote|" \
      /etc/apt/sources.list.d/debian.sources
# Correções do Debian; a credencial entra só como segredo do BuildKit
RUN --mount=type=secret,id=aptauth,target=/etc/apt/auth.conf.d/artifactory.conf \
    apt-get update && apt-get -y upgrade && rm -rf /var/lib/apt/lists/*

# Dependências num ambiente virtual, só pelo lock com hashes
FROM base AS deps
COPY requirements.lock /tmp/requirements.lock
RUN --mount=type=secret,id=pipconf,target=/etc/pip.conf \
    --mount=type=cache,target=/root/.cache/pip \
    python -m venv /opt/venv && \
    /opt/venv/bin/pip install --require-hashes --no-deps -r /tmp/requirements.lock
# Wheel do app: gerado no lançamento ou baixado do Artifactory no rebuild
COPY dist/*.whl /tmp/
# O pip sai do venv: o app não precisa dele, e as bibliotecas que ele embute têm CVEs
RUN /opt/venv/bin/pip install --no-cache-dir --no-deps --no-index /tmp/*.whl && \
    /opt/venv/bin/python -m pip uninstall -y pip

# Sistema de arquivos final: base sem o pip do sistema e sem o wheel do pip do ensurepip
# (o scanner lê os dois), mais o usuário e o venv
FROM base AS rootfs
RUN python -m pip uninstall -y pip && \
    rm -f /usr/local/lib/python3.13/ensurepip/_bundled/*.whl && \
    useradd --system --uid 10001 --no-create-home app
COPY --from=deps /opt/venv /opt/venv

# Imagem final: sem ferramentas de build e sem root. Uma camada só, porque o scanner lê
# todas as camadas: um arquivo apagado numa camada posterior continuaria presente
FROM scratch AS runtime
# hadolint ignore=DL3067
COPY --from=rootfs / /
ARG APP_VERSION
ARG IMAGE_REV
ARG VCS_REF
ARG BASE_DIGEST
LABEL org.opencontainers.image.title="pyapp" \
      org.opencontainers.image.version="${APP_VERSION}-${IMAGE_REV}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.base.name="python:3.13-slim" \
      org.opencontainers.image.base.digest="${BASE_DIGEST}"
# scratch não tem ambiente: PATH e LANG repetem os da python:3.13-slim
ENV PATH="/opt/venv/bin:/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin" \
    LANG=C.UTF-8 \
    PYTHONUNBUFFERED=1 \
    PYAPP_IMAGE_VERSION="${APP_VERSION}-${IMAGE_REV}"
USER 10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2)"]
ENTRYPOINT ["pyapp"]
```

### B. Lançamento: `.github/workflows/release.yml`

```yaml
name: pyapp                                  # vira o nome do build no Artifactory
on:
  push:
    tags: ["v*"]
permissions:
  contents: read
  id-token: write                            # OIDC com a JFrog
env:
  JF_URL: ${{ vars.JF_URL }}
  JF_HOST: ${{ vars.JF_HOST }}
  JFROG_CLI_BUILD_PROJECT: pyapp
jobs:
  release:
    runs-on: ubuntu-latest
    outputs:
      build_number: ${{ steps.final.outputs.build_number }}
    steps:
      # Fixe cada action pelo SHA do commit da versão atual, com a tag em comentário
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.13"
      - id: jf
        uses: jfrog/setup-jfrog-cli@v4
        with:
          oidc-provider-name: ${{ vars.JF_OIDC_PROVIDER }}
          disable-auto-build-publish: true   # execução com falha não vira build info parcial
      - uses: docker/login-action@v3
        with:
          registry: ${{ vars.JF_HOST }}
          username: ${{ steps.jf.outputs.oidc-user }}
          password: ${{ steps.jf.outputs.oidc-token }}
      - uses: docker/setup-buildx-action@v3
      - name: Versões
        run: |
          V="${GITHUB_REF_NAME#v}"
          P=$(python -c 'import tomllib; print(tomllib.load(open("pyproject.toml", "rb"))["project"]["version"])')
          [ "$V" = "$P" ] || { echo "Tag v$V e pyproject.toml ($P) divergem" >&2; exit 1; }
          { echo "APP_VERSION=$V"; echo "IMAGE_REV=1"; } >> "$GITHUB_ENV"
      - name: Dependências, testes e wheel
        run: |
          jf pip-config --repo-resolve=pyapp-pypi --repo-deploy=pyapp-pypi-dev-local
          jf pip install --require-hashes -r requirements-dev.lock
          mkdir -p reports
          pytest --junitxml=reports/junit.xml
          bandit -r src -f json -o reports/bandit.json
          SOURCE_DATE_EPOCH=$(git log -1 --format=%ct) python -m build --wheel --no-isolation
      - name: Imagem (varredura, push, propriedades e SBOM)
        env:
          JF_USER: ${{ steps.jf.outputs.oidc-user }}
          JF_TOKEN: ${{ steps.jf.outputs.oidc-token }}
          BASE_DIGEST: ${{ vars.PYAPP_BASE_DIGEST }}   # vazio: usa o digest atual da base
        run: |
          IMG="$JF_HOST/pyapp-docker-dev-local/pyapp:${APP_VERSION}-${IMAGE_REV}"
          ./ci/build-image.sh "$IMG"
          ./ci/publish-image.sh "$IMG"
      - name: Wheel, lock e relatórios, só com a imagem aprovada
        run: |
          D="pyapp-generic-dev-local/pyapp/${APP_VERSION}/${IMAGE_REV}"
          jf rt upload "dist/*.whl" "pyapp-pypi-dev-local/pyapp/${APP_VERSION}/" --flat
          jf rt upload requirements.lock "$D/"
          jf rt upload "reports/*" "$D/reports/" --flat
      - id: final
        name: Build info, varredura e Release Bundle
        run: ./ci/finalize-build.sh
  promote-qa:
    needs: release
    uses: ./.github/workflows/promote.yml
    permissions:
      contents: read
      id-token: write
    with:
      build_name: pyapp
      build_number: ${{ needs.release.outputs.build_number }}
      alvo: qa
```

### C. Scripts de imagem e de build

`ci/lib.sh`:

```bash
#!/usr/bin/env bash
# ci/lib.sh — funções comuns dos scripts de CI. Uso: source "$(dirname "$0")/lib.sh"

# URL do pyapp-pypi com usuário e token codificados (o usuário do OIDC pode ter "@").
# Lê JF_USER, JF_TOKEN e JF_HOST do ambiente. Nunca imprima o resultado em log nem grave em arquivo versionado.
pypi_index_url() {
  python3 -c 'import os
from urllib.parse import quote
q = lambda k: quote(os.environ[k], safe="")
print("https://%s:%s@%s/artifactory/api/pypi/pyapp-pypi/simple" % (q("JF_USER"), q("JF_TOKEN"), os.environ["JF_HOST"]))'
}
```

`ci/build-image.sh`:

```bash
#!/usr/bin/env bash
# ci/build-image.sh <imagem:tag> — constrói a imagem e carrega no Docker local
# Precisa de JF_HOST, JF_USER, JF_TOKEN, APP_VERSION e IMAGE_REV.
# Opcionais: BASE_DIGEST (padrão: digest atual da base), VCS_REF (padrão: HEAD) e
# CACHE_EXPORT (padrão 1; o PR usa 0, porque só lê o cache).
set -euo pipefail
source "$(dirname "$0")/lib.sh"
IMG="$1"; REG="$JF_HOST"

# Digest da base, salvo para virar propriedade da imagem
if [ -z "${BASE_DIGEST:-}" ]; then
  BASE_DIGEST=$(docker buildx imagetools inspect "$REG/pyapp-docker/python:3.13-slim" \
    | awk '/^Digest:/{print $2; exit}')
fi
[ -n "$BASE_DIGEST" ] || { echo "Digest da base não encontrado" >&2; exit 1; }
echo "$BASE_DIGEST" > .base_digest

# Credenciais só como segredo do BuildKit, em arquivos temporários apagados na saída
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
umask 077
printf '[global]\nindex-url = %s\n' "$(pypi_index_url)" > "$tmp/pip.conf"
printf 'machine %s\nlogin %s\npassword %s\n' "$REG" "$JF_USER" "$JF_TOKEN" > "$tmp/apt.conf"

# Cache do BuildKit no Artifactory: sempre lê; grava só com CACHE_EXPORT=1
CACHE_REF="$REG/pyapp-docker-cache-local/pyapp:buildcache"
cache_to=()
if [ "${CACHE_EXPORT:-1}" = 1 ]; then
  cache_to=(--cache-to "type=registry,ref=$CACHE_REF,mode=max,image-manifest=true,oci-mediatypes=true")
fi

# --provenance=false: a imagem sobe como manifesto simples (manifest.json) e recebe as propriedades
jf docker buildx build --load --provenance=false -t "$IMG" \
  --build-arg REGISTRY="$REG" --build-arg BASE_DIGEST="$BASE_DIGEST" \
  --build-arg APP_VERSION --build-arg IMAGE_REV \
  --build-arg VCS_REF="${VCS_REF:-$(git rev-parse HEAD)}" \
  --secret id=pipconf,src="$tmp/pip.conf" \
  --secret id=aptauth,src="$tmp/apt.conf" \
  --cache-from "type=registry,ref=$CACHE_REF" \
  ${cache_to[@]+"${cache_to[@]}"} \
  .
```

`ci/publish-image.sh`:

```bash
#!/usr/bin/env bash
# ci/publish-image.sh <imagem:tag> — varre com as políticas, publica, grava propriedades e guarda o SBOM
# Precisa de APP_VERSION, IMAGE_REV e .base_digest; REBUILD_REASON e VCS_REF são opcionais.
set -euo pipefail
IMG="$1"; TAG="${IMG##*:}"
jf docker scan "$IMG" --project=pyapp        # gate: para aqui se a política bloquear
jf docker push "$IMG"
M="pyapp-docker-dev-local/pyapp/${TAG}/manifest.json"
jf rt search "$M" | jq -e 'length == 1' > /dev/null \
  || { echo "Manifesto não encontrado: $M" >&2; exit 1; }
props="app.version=${APP_VERSION};image.rev=${IMAGE_REV};base.digest=$(cat .base_digest)"
props+=";lock.sha256=$(sha256sum requirements.lock | cut -d' ' -f1)"
props+=";vcs.commit=${VCS_REF:-$(git rev-parse HEAD)};rebuild.reason=${REBUILD_REASON:-lancamento}"
jf rt set-props "$M" "$props"

# SBOM CycloneDX da imagem, ao lado do lock da mesma revisão (confira a opção em jf docker scan --help)
jf docker scan "$IMG" --format=cyclonedx > sbom.cdx.json
jf rt upload sbom.cdx.json "pyapp-generic-dev-local/pyapp/${APP_VERSION}/${IMAGE_REV}/"
```

`ci/finalize-build.sh`:

```bash
#!/usr/bin/env bash
# ci/finalize-build.sh — fecha o build info, varre o build e registra o Release Bundle
# Precisa de JFROG_CLI_BUILD_NAME, JFROG_CLI_BUILD_NUMBER, APP_VERSION e IMAGE_REV.
# Rode num passo sem variável de credencial no ambiente: build-collect-env grava o ambiente no build info.
set -euo pipefail
B="$JFROG_CLI_BUILD_NAME"; N="$JFROG_CLI_BUILD_NUMBER"
jf rt build-collect-env "$B" "$N"
jf rt build-add-git "$B" "$N"
jf rt build-publish "$B" "$N" --project=pyapp
jf build-scan "$B" "$N" --project=pyapp      # gate: para aqui se a watch reprovar
spec=$(mktemp); trap 'rm -f "$spec"' EXIT
printf '{"files":[{"build":"%s/%s","project":"pyapp"}]}\n' "$B" "$N" > "$spec"
jf release-bundle-create pyapp "${APP_VERSION}-${IMAGE_REV}" \
  --spec="$spec" --signing-key=pyapp-rb --project=pyapp
if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "build_number=$N" >> "$GITHUB_OUTPUT"; fi
```

### D. Rebuild: `ci/rebuild.sh`

```bash
#!/usr/bin/env bash
# ci/rebuild.sh <versão do app> — gera a próxima imagem da versão se algum pacote mudou
# Roda com o código e os locks da tag v<versão> no diretório e os scripts de main.
# Precisa de JF_HOST, JF_USER e JF_TOKEN; UPGRADE_PACKAGE é opcional (pacote apontado pelo gatilho).
set -euo pipefail
source "$(dirname "$0")/lib.sh"
export APP_VERSION="$1" REBUILD_REASON=dependencias
REG="$JF_HOST"
if [ -n "${UPGRADE_PACKAGE:-}" ] && [[ ! "$UPGRADE_PACKAGE" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "Nome de pacote inválido: $UPGRADE_PACKAGE" >&2; exit 1
fi

# 1. Última imagem desta versão do app, em qualquer estágio; a nova recebe N+1
revs() {
  for r in dev qa prod; do
    jf rt search "pyapp-docker-$r-local/pyapp/${APP_VERSION}-*/manifest.json" | jq -r '.[].path'
  done | sed -E 's|^([^/]+)/pyapp/[^/]+-([0-9]+)/manifest\.json$|\2 \1|' | sort -n
}
read -r N REPO < <(revs | tail -1) || true
[ -n "${N:-}" ] || { echo "Nenhuma imagem de ${APP_VERSION} publicada" >&2; exit 1; }
REF="$REG/$REPO/pyapp:${APP_VERSION}-${N}"
export IMAGE_REV=$((N + 1))
CAND="$REG/pyapp-docker-dev-local/pyapp:${APP_VERSION}-${IMAGE_REV}"

# 2. Mesmo wheel do lançamento, do repositório de release, que não aceita republicação
rm -rf dist && mkdir dist
jf rt download "pyapp-pypi-release-local/pyapp/${APP_VERSION}/*.whl" dist/ --flat

# 3. Lock refeito pelo Artifactory, dentro das faixas do pyproject.toml
antes=$(sha256sum requirements.lock)
upg=(--upgrade)
if [ -n "${UPGRADE_PACKAGE:-}" ]; then upg=(--upgrade-package "$UPGRADE_PACKAGE"); fi
PIP_INDEX_URL=$(pypi_index_url); export PIP_INDEX_URL
pip-compile -q "${upg[@]}" --generate-hashes --no-emit-index-url -o requirements.lock pyproject.toml
if [ "$(sha256sum requirements.lock)" != "$antes" ]; then
  # O lock mudou: os testes do app rodam contra as versões novas antes da imagem
  pip-compile -q "${upg[@]}" --generate-hashes --no-emit-index-url --extra dev \
    -o requirements-dev.lock pyproject.toml
  pip install -q --require-hashes -r requirements-dev.lock
  pytest -q
fi
unset PIP_INDEX_URL

# 4. Candidata com a base atual e o apt upgrade pelo remote Debian
./ci/build-image.sh "$CAND"

# 5. Algum pacote mudou? Compara Debian, Python e bibliotecas dentro das duas imagens
# A imagem não tem pip: a lista do Python vem do importlib.metadata
PY_LIST='import importlib.metadata as m, platform
print("Python", platform.python_version())
for d in m.distributions(): print(f"{d.name}=={d.version}")'
pacotes() {
  {
    docker run --rm --entrypoint dpkg-query "$1" -W -f='${Package}=${Version}\n'
    docker run --rm --entrypoint python "$1" -c "$PY_LIST"
  } | sort
}
docker pull -q "$REF" > /dev/null
pacotes "$REF" > pacotes-ref.txt
pacotes "$CAND" > pacotes-cand.txt
if diff pacotes-ref.txt pacotes-cand.txt > mudancas.txt; then
  echo "Nada mudou em relação a ${APP_VERSION}-${N}: sem versão nova."; exit 0
fi

# 6. Teste de fumaça: saúde e versão da imagem
docker run -d --name pyapp-smoke -p 8080:8080 "$CAND" > /dev/null
trap 'docker rm -f pyapp-smoke > /dev/null 2>&1 || true' EXIT
for _ in $(seq 30); do curl -fsS -o /dev/null http://127.0.0.1:8080/health && break; sleep 1; done
versao=$(curl -fsS http://127.0.0.1:8080/version)
[[ "$versao" == *"${APP_VERSION}-${IMAGE_REV}"* ]] || { echo "Versão inesperada: $versao" >&2; exit 1; }

# 7. Políticas, push e propriedades, iguais ao lançamento; lock e mudanças no Generic
./ci/publish-image.sh "$CAND"
D="pyapp-generic-dev-local/pyapp/${APP_VERSION}/${IMAGE_REV}"
jf rt upload requirements.lock "$D/"
jf rt upload mudancas.txt "$D/"

# Passa a versão publicada aos passos seguintes do workflow (finalize-build e promoção)
if [ -n "${GITHUB_ENV:-}" ]; then
  { echo "APP_VERSION=$APP_VERSION"; echo "IMAGE_REV=$IMAGE_REV"; } >> "$GITHUB_ENV"
  echo "published=true" >> "$GITHUB_OUTPUT"
fi
```

### E. Rebuild: `.github/workflows/rebuild.yml`

```yaml
name: pyapp-image-rebuild                    # vira o nome do build no Artifactory
on:
  schedule:
    - cron: "17 9 * * 1"                     # segunda, 06:17 em São Paulo (09:17 UTC)
  workflow_dispatch:
    inputs:
      upgrade_package:
        description: Pacote Python a atualizar; vazio atualiza todos dentro das faixas
        required: false
  repository_dispatch:
    types: [xray-violation]                  # enviado pelo receptor do webhook do Xray
  push:
    branches: [main]
    paths: [requirements.lock]               # merge de PR de correção do Frogbot
permissions:
  contents: read
concurrency:
  group: pyapp-rebuild
  cancel-in-progress: false
env:
  JF_URL: ${{ vars.JF_URL }}
  JF_HOST: ${{ vars.JF_HOST }}
  JFROG_CLI_BUILD_PROJECT: pyapp
jobs:
  versions:
    runs-on: ubuntu-latest
    outputs:
      list: ${{ steps.v.outputs.list }}
    steps:
      - uses: actions/checkout@v4
      - id: v
        run: echo "list=$(jq -c . config/supported-versions.json)" >> "$GITHUB_OUTPUT"
  rebuild:
    needs: versions
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
      actions: write                         # dispara o pyapp-promote para QA
    strategy:
      max-parallel: 1
      fail-fast: false
      matrix:
        app_version: ${{ fromJSON(needs.versions.outputs.list) }}
    env:
      APP: ${{ matrix.app_version }}
      JFROG_CLI_BUILD_NUMBER: ${{ github.run_number }}-${{ matrix.app_version }}   # um build por versão
    steps:
      - uses: actions/checkout@v4            # main: scripts e Dockerfile atuais
        with:
          fetch-depth: 0
      - name: Código e locks da versão
        run: |
          git checkout "v$APP" -- pyproject.toml requirements.lock requirements-dev.lock src tests
          echo "VCS_REF=$(git rev-parse "v$APP^{commit}")" >> "$GITHUB_ENV"
      - uses: actions/setup-python@v5
        with:
          python-version: "3.13"
      - id: jf
        uses: jfrog/setup-jfrog-cli@v4
        with:
          oidc-provider-name: ${{ vars.JF_OIDC_PROVIDER }}
          disable-auto-build-publish: true   # sem versão nova, nada de build info vazio
      - uses: docker/login-action@v3
        with:
          registry: ${{ vars.JF_HOST }}
          username: ${{ steps.jf.outputs.oidc-user }}
          password: ${{ steps.jf.outputs.oidc-token }}
      - uses: docker/setup-buildx-action@v3
      - name: Ferramentas pelo lock da versão
        run: |
          jf pip-config --repo-resolve=pyapp-pypi
          jf pip install --require-hashes -r requirements-dev.lock
      - id: rebuild
        name: Rebuild
        env:
          JF_USER: ${{ steps.jf.outputs.oidc-user }}
          JF_TOKEN: ${{ steps.jf.outputs.oidc-token }}
          UPGRADE_PACKAGE: ${{ inputs.upgrade_package || github.event.client_payload.package }}
        run: ./ci/rebuild.sh "$APP"
      - name: Build info, varredura e Release Bundle
        if: steps.rebuild.outputs.published == 'true'
        run: ./ci/finalize-build.sh
      - name: Promoção para QA
        if: steps.rebuild.outputs.published == 'true'
        env:
          GH_TOKEN: ${{ github.token }}
        run: >-
          gh workflow run pyapp-promote --ref "$GITHUB_REF_NAME"
          -f build_name=pyapp-image-rebuild -f "build_number=$JFROG_CLI_BUILD_NUMBER" -f alvo=qa
      # Se o lock mudou e main está na mesma versão do app: PR com o lock novo
      # (precisa de contents: write e pull-requests: write)
```

### F. Consulta AQL: imagens em PROD com uma base antiga

```text
items.find({
  "repo": "pyapp-docker-prod-local",
  "name": "manifest.json",
  "@base.digest": "sha256:<digest-antigo>"
}).include("repo", "path", "name", "property")
```

### G. Promoção: `ci/promote.sh` e `.github/workflows/promote.yml`

O modelo abaixo é o original, com `jf rt build-promote --source-repo`, que o trial recusou. A versão em uso está em `ci/promote.sh`: `docker-promote` da imagem, `jf rt copy --build` dos arquivos e status gravado sem repositório de destino.

```bash
#!/usr/bin/env bash
# ci/promote.sh <build> <número> <qa|prod> — gate do Xray e promoção por repositório
# Devolve a tag da imagem promovida (saída "tag" no GitHub Actions), para o deploy.
set -euo pipefail
B="$1"; N="$2"; ALVO="$3"
case "$ALVO" in
  qa)   DE=dev; PARA=qa;   PYPI_DE=pyapp-pypi-dev-local; PYPI_PARA=pyapp-pypi-qa-local;      STATUS=QA ;;
  prod) DE=qa;  PARA=prod; PYPI_DE=pyapp-pypi-qa-local;  PYPI_PARA=pyapp-pypi-release-local; STATUS=PROD ;;
  *) echo "Alvo inválido: $ALVO (use qa ou prod)" >&2; exit 1 ;;
esac
jf build-scan "$B" "$N" --project=pyapp      # gate: para aqui se a watch reprovar
pares=("pyapp-docker-${DE}-local:pyapp-docker-${PARA}-local"
       "pyapp-generic-${DE}-local:pyapp-generic-${PARA}-local")
# O build de rebuild não tem wheel: só promove PyPI se o build tiver artefato nesse repositório
if [ "$(jf rt search --build="$B/$N" "${PYPI_DE}/" | jq length)" -gt 0 ]; then
  pares+=("${PYPI_DE}:${PYPI_PARA}")
fi
for par in "${pares[@]}"; do
  jf rt build-promote "$B" "$N" "${par#*:}" --source-repo="${par%%:*}" \
    --status="$STATUS" --copy --project=pyapp
done

# Tag da imagem promovida, lida no repositório de destino
TAG=$(jf rt search --build="$B/$N" "pyapp-docker-${PARA}-local/pyapp/*/manifest.json" \
  | jq -r '.[0].path // empty' | awk -F/ '{print $(NF-1)}')
[ -n "$TAG" ] || { echo "Imagem do build $B/$N não encontrada em ${PARA}" >&2; exit 1; }
if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "tag=$TAG" >> "$GITHUB_OUTPUT"; fi
echo "Promovido para ${PARA}: pyapp:$TAG"
```

```yaml
name: pyapp-promote
on:
  workflow_call:                             # chamado pelo lançamento para QA
    inputs:
      build_name:
        type: string
        required: true
      build_number:
        type: string
        required: true
      alvo:
        type: string
        required: true
  workflow_dispatch:                         # QA manual e PROD
    inputs:
      build_name:
        description: pyapp ou pyapp-image-rebuild
        required: true
        default: pyapp
      build_number:
        required: true
      alvo:
        required: true
        type: choice
        options: [qa, prod]
permissions:
  contents: read
  id-token: write
env:
  JF_URL: ${{ vars.JF_URL }}
  JF_HOST: ${{ vars.JF_HOST }}
  JFROG_CLI_BUILD_PROJECT: pyapp
  CHART_VERSION: ${{ vars.PYAPP_CHART_VERSION }}
jobs:
  promote:
    runs-on: ubuntu-latest                   # ou o runner do destino escolhido na fase 5
    environment: ${{ inputs.alvo }}          # o ambiente prod pede aprovação do Release Manager
    steps:
      - uses: actions/checkout@v4
      - id: jf
        uses: jfrog/setup-jfrog-cli@v4
        with:
          oidc-provider-name: ${{ vars.JF_OIDC_PROVIDER }}
          disable-auto-build-publish: true
      - uses: docker/login-action@v3
        with:
          registry: ${{ vars.JF_HOST }}
          username: ${{ steps.jf.outputs.oidc-user }}
          password: ${{ steps.jf.outputs.oidc-token }}
      - id: promo
        name: gate do Xray e promoção
        env:
          B: ${{ inputs.build_name }}
          N: ${{ inputs.build_number }}
          ALVO: ${{ inputs.alvo }}
        run: ./ci/promote.sh "$B" "$N" "$ALVO"
      # Acesso ao cluster: depende do destino escolhido na fase 5
      - name: Deploy pelo digest
        env:
          JF_USER: ${{ steps.jf.outputs.oidc-user }}
          JF_TOKEN: ${{ steps.jf.outputs.oidc-token }}
          ALVO: ${{ inputs.alvo }}
          TAG: ${{ steps.promo.outputs.tag }}
        run: |
          echo "$JF_TOKEN" | helm registry login "$JF_HOST" -u "$JF_USER" --password-stdin
          ./ci/deploy.sh "$ALVO" "$TAG"
```

### H. Deploy e volta de versão: `ci/deploy.sh` e `.github/workflows/deploy.yml`

```bash
#!/usr/bin/env bash
# ci/deploy.sh <qa|prod> <tag da imagem> — implanta pelo digest; com a tag anterior, volta versão
# Precisa de JF_HOST, CHART_VERSION, docker e helm logados no Artifactory e acesso ao cluster.
set -euo pipefail
AMB="$1"; TAG="$2"
case "$AMB" in qa|prod) ;; *) echo "Ambiente inválido: $AMB (use qa ou prod)" >&2; exit 1 ;; esac
[[ "$TAG" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] || { echo "Tag inválida: $TAG (ex.: 1.5.0-1)" >&2; exit 1; }

# Só implanta o que está no repositório do ambiente, e sempre pelo digest
REPO="$JF_HOST/pyapp-docker-${AMB}-local/pyapp"
DIGEST=$(docker buildx imagetools inspect "$REPO:$TAG" | awk '/^Digest:/{print $2; exit}')
[ -n "$DIGEST" ] || { echo "Imagem $TAG não encontrada em ${AMB}" >&2; exit 1; }

helm upgrade --install pyapp "oci://$JF_HOST/pyapp-helm-local/pyapp" --version "$CHART_VERSION" \
  --namespace "pyapp-$AMB" --create-namespace \
  --set image.repository="$REPO" --set image.digest="$DIGEST" \
  --wait --timeout 5m
echo "Implantado em $AMB: $REPO@$DIGEST ($TAG)"
```

```yaml
name: pyapp-deploy                           # deploy manual e volta de versão, sem novo build
on:
  workflow_dispatch:
    inputs:
      ambiente:
        required: true
        type: choice
        options: [qa, prod]
      tag:
        description: Tag da imagem no ambiente (ex. 1.5.0-1); para voltar versão, a anterior
        required: true
permissions:
  contents: read
  id-token: write
env:
  JF_URL: ${{ vars.JF_URL }}
  JF_HOST: ${{ vars.JF_HOST }}
  CHART_VERSION: ${{ vars.PYAPP_CHART_VERSION }}
jobs:
  deploy:
    runs-on: ubuntu-latest                   # ou o runner do destino escolhido na fase 5
    environment: ${{ inputs.ambiente }}      # prod pede aprovação também para voltar versão
    steps:
      - uses: actions/checkout@v4
      - id: jf
        uses: jfrog/setup-jfrog-cli@v4
        with:
          oidc-provider-name: ${{ vars.JF_OIDC_PROVIDER }}
          disable-auto-build-publish: true
      - uses: docker/login-action@v3
        with:
          registry: ${{ vars.JF_HOST }}
          username: ${{ steps.jf.outputs.oidc-user }}
          password: ${{ steps.jf.outputs.oidc-token }}
      # Acesso ao cluster: depende do destino escolhido na fase 5
      - name: Deploy pelo digest
        env:
          JF_USER: ${{ steps.jf.outputs.oidc-user }}
          JF_TOKEN: ${{ steps.jf.outputs.oidc-token }}
          AMB: ${{ inputs.ambiente }}
          TAG: ${{ inputs.tag }}
        run: |
          echo "$JF_TOKEN" | helm registry login "$JF_HOST" -u "$JF_USER" --password-stdin
          ./ci/deploy.sh "$AMB" "$TAG"
```

## Fontes

Consulta em 11/12/2026 e 13/12/2026. Nomes, planos e disponibilidade mudam com frequência: confirme com a JFrog antes de usar em proposta comercial.

- Instância trial JFrog Cloud, conferida em 11/12/2026 por telas e APIs de consulta, sem alterações.
- Mapa de ofertas JFrog de dezembro de 2026, montado a partir de jfrog.com/pricing (página de 03/11/2026).
- Evidências: [Create Evidence](https://docs.jfrog.com/governance/docs/create-evidence), [Create Evidence CLI](https://docs.jfrog.com/governance/docs/create-evidence-cli), [Verify Evidence CLI](https://docs.jfrog.com/governance/docs/verify-evidence-cli), [Generate Evidence Key Pair CLI](https://docs.jfrog.com/governance/docs/generate-evidence-key-pair-cli).
- Release Lifecycle: [Release Lifecycle Management](https://docs.jfrog.com/governance/docs/release-lifecycle-management), [RLM Deprecation – End of Life](https://docs.jfrog.com/releases/docs/release-lifecycle-management-deprecation-end-of-life), [RLM CLI](https://docs.jfrog.com/governance/docs/release-lifecycle-management-cli), [Creating Release Bundles (v2)](https://docs.jfrog.com/governance/docs/create-release-bundles-v2).
- Build e promoção: [Build-Info Integration](https://docs.jfrog.com/artifactory/docs/build-integration), [Manage Builds](https://docs.jfrog.com/integrations/docs/manage-builds), [Build Promotion](https://docs.jfrog.com/artifactory/reference/promoteBuild), [Use pip with JFrog CLI](https://docs.jfrog.com/artifactory/docs/jf-pip), [Use Docker with JFrog CLI](https://docs.jfrog.com/artifactory/docs/jf-docker), [Buildx cache com Artifactory](https://jfrog.com/help/r/artifactory-using-docker-buildx-cache-to-and-cache-from-with-artifactory-and-why-max-unique-tags-does-not-apply).
- CI: [Authenticate GitHub Actions with OIDC](https://docs.jfrog.com/integrations/docs/github-actions-oidc-authentication), [GitHub Actions](https://docs.jfrog.com/integrations/docs/github-actions), [setup-jfrog-cli](https://github.com/jfrog/setup-jfrog-cli), [JFrog CLI Environment Variables](https://docs.jfrog.com/integrations/docs/jfrog-cli-environment-variables).
- Segurança: [JFrog Xray Scan Types](https://docs.jfrog.com/security/docs/scan-types), [Scan Binaries](https://docs.jfrog.com/security/docs/scan-binaries), [Scan Published Builds](https://docs.jfrog.com/security/docs/scan-published-builds), [Scan Your Source Code](https://docs.jfrog.com/security/docs/scan-your-source-code), [Frogbot: commits e pull requests](https://docs.jfrog.com/security/docs/how-to-commit-scan-and-pr-scan), [Create Policies](https://docs.jfrog.com/security/docs/create-policies), [Block Malicious Packages](https://docs.jfrog.com/security/docs/how-to-block-malicious-packages-in-your-sdlc).
- Repositórios: [Best Practices for Structuring and Naming Artifactory Repositories](https://jfrog.com/whitepaper/best-practices-structuring-naming-artifactory-repositories/).
