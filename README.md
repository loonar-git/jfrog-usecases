![Loonar · Plataforma JFrog na prática: do commit à produção, com segurança](docs/banner-loonar-jfrog-usecases.png)

# pyapp na Plataforma JFrog

Projeto-base da demonstração **Plataforma JFrog na prática: do commit à produção, com segurança**. Um app Python, o `pyapp`, gera três artefatos ligados entre si: o wheel, o `requirements.lock` com hashes e a imagem Docker. Os três passam pelos controles do Artifactory e do Xray e chegam a um cluster Kubernetes pelo digest aprovado.

A imagem ganha versão nova quando o sistema operacional ou uma biblioteca Python recebe correção de segurança, mesmo sem mudança no código: `pyapp:1.4.2-1`, depois `1.4.2-2`, depois `1.4.2-3`.

```mermaid
flowchart LR
  gatilho(["Commit, PR<br/>ou tag"]) --> ci
  subgraph fontes["Fontes públicas"]
    pypi["PyPI"]
    hub["Docker Hub"]
    deb["Debian"]
  end
  subgraph art["Artifactory: projeto do participante"]
    rem["Remotes e virtuais<br/>cache e controle"]
    dev["DEV"] -->|"promoção, sem novo build"| qa["QA"]
    qa -->|"promoção, com aprovação"| prod["PROD"]
  end
  ci["GitHub Actions<br/>login por OIDC<br/>wheel, lock, imagem<br/>e build info"]
  k8s["Kubernetes<br/>imagem pelo digest"]
  xray{{"Xray<br/>barra PR, build<br/>e promoção"}}
  relay["Relay do webhook"]
  pypi --> rem
  hub --> rem
  deb --> rem
  rem --> ci
  ci -->|publica| dev
  qa -->|implanta| k8s
  prod -->|implanta| k8s
  xray -.->|vigia| art
  xray -.->|varre| ci
  xray -->|"CVE nova em PROD"| relay
  relay -->|"rebuild: X.Y.Z-N+1"| ci
```

Com este repositório você reproduz a demonstração no seu próprio ambiente: um fork no GitHub e um trial da JFrog.

## O que a demonstração cobre:

| Tema | O que você vê funcionando | Seções |
| --- | --- | --- |
| Build e entrega | Pacotes de PyPI, Docker Hub e Debian só pelo Artifactory, com cache; build info que liga commit, dependências e artefatos; promoção de DEV para QA e PROD sem novo build | 2, 3 e 6 |
| Segurança | O Xray barra o PR, o build e a promoção quando acha falha grave com correção, pacote malicioso ou licença proibida; SBOM CycloneDX de cada imagem; Release Bundle assinado | 4 e 5 |
| Operação contínua | Uma CVE nova gera a próxima imagem sozinha; consultas e o MCP Server da JFrog respondem o que roda onde | 7 e 8 |

## Implantação no Kubernetes

O app chega a um cluster Kubernetes, mas o cluster é **temporário**: um kind criado dentro do próprio job do GitHub Actions e apagado quando o job termina. Você não precisa de cluster, `kubectl` nem `kind` na sua máquina.

Dois workflows implantam:

| Workflow | Quando roda | O que faz |
| --- | --- | --- |
| `pyapp-promote` ([promote.yml](.github/workflows/promote.yml)) | Depois de cada lançamento e de cada rebuild, para QA; e manual, para QA ou PROD | Passa pelo gate do Xray, promove e implanta a imagem promovida |
| `pyapp-deploy` ([deploy.yml](.github/workflows/deploy.yml)) | Manual | Implanta uma imagem que já está no estágio; serve para voltar à versão anterior |

Os dois chamam o [ci/deploy.sh](ci/deploy.sh), que:

1. Lê o digest da imagem no repositório do estágio (`<projeto>-docker-qa-local` ou `<projeto>-docker-prod-local`). O deploy nunca usa a tag.
2. Cria o namespace `pyapp-qa` ou `pyapp-prod` e o segredo de pull, a partir do token OIDC do job, num arquivo temporário.
3. Instala o chart publicado em `<projeto>-helm-local` com `helm upgrade --install --wait`, passando só o repositório e o digest.
4. Testa o app pelo Service: `/health` responde e `/version` mostra a tag esperada.
5. Confere se o Deployment roda exatamente `<repositório>@<digest>`.

Se qualquer passo falhar, o job falha. Como conferir o resultado: [docs/demo.md, seção 6](docs/demo.md#como-saber-se-o-deploy-deu-certo).

**O que essa escolha não mostra:**

- O app no ar depois do job. A prova do deploy é o log da execução, não um endereço aberto no navegador.
- Um `helm rollback` sobre a versão em execução. A volta de versão cria outro cluster e instala a versão anterior do zero. Ela prova que a imagem antiga continua no estágio e pode ser implantada pelo digest.
- O estado de produção no cluster. "1.4.2-1 em PROD" quer dizer que a imagem está em `<projeto>-docker-prod-local`; nenhum cluster guarda o que roda entre uma execução e outra.
- A confirmação, pela JFrog, do que roda no cluster. Isso é o JFrog Runtime, bloqueado no trial.

Para ter o app visível ao vivo, troque o kind do job por um cluster persistente, por exemplo um runner self-hosted com kind ou k3d. O `ci/deploy.sh` não muda: mudam o `runs-on` e o passo do kind em `promote.yml` e `deploy.yml`. A [especificação](docs/especificacao.md) compara as três opções de destino.

## Como preparar o seu ambiente

1. **Prepare a sua máquina** com o [docs/preparar-maquina.md](docs/preparar-maquina.md): Windows com WSL 2, Ubuntu, VS Code e Docker, ou Ubuntu e Debian com Docker Engine. Ele instala as ferramentas da seção abaixo e confere tudo. Sem querer instalar nada, abra um [GitHub Codespace](#rodar-no-github-codespaces): ele já traz as ferramentas.
2. **Crie o seu repositório e siga a demonstração** pelo [docs/demo.md](docs/demo.md). Ele começa pela criação do repositório e da sua chave de projeto, leva você ao [docs/preparacao.md](docs/preparacao.md) para montar o ambiente e depois traz os comandos e arquivos de cada seção da apresentação.

Você vai precisar de:

- Uma conta no GitHub, com GitHub Actions. Numa organização compartilhada, você precisa ser membro com permissão para criar repositórios.
- Acesso de administrador a uma instância **Enterprise X** da JFrog, só sua ou compartilhada.
- Uma máquina Linux (Ubuntu ou Debian, nativo ou WSL) com Docker, ou um GitHub Codespace.

### Vários participantes na mesma instância

Vários participantes podem usar a mesma instância da JFrog e a mesma organização do GitHub. Cada um escolhe uma **chave de projeto JFrog**, por exemplo `ana`, e cria o próprio repositório, por exemplo `<org>/jfrog-usecases-ana`. A chave vira o projeto JFrog e o prefixo de tudo o que o Terraform cria: repositórios (`ana-docker-dev-local`), políticas, watches, webhook e provedor OIDC (`github-ana`). Os scripts e workflows leem a chave de `JFROG_CLI_BUILD_PROJECT`, que vem do `.env` na sua máquina e da variável `PYAPP_PROJECT` no GitHub. A chave padrão é `pyapp`.

A chave entra em cinco valores, nenhum em arquivo versionado: `JFROG_CLI_BUILD_PROJECT` e `JF_OIDC_PROVIDER` no `.env`, `project_key` no `platform/terraform/terraform.tfvars` e as variáveis `PYAPP_PROJECT` e `JF_OIDC_PROVIDER` do seu repositório no GitHub. A lista completa está no [docs/preparacao.md](docs/preparacao.md), seção 0.1. Na mesma organização, use um repositório comum por participante, não um fork: o GitHub aceita só um fork do mesmo repositório por organização ([docs/demo.md](docs/demo.md), "Antes de começar").

## Ferramentas

| Ferramenta | Uso |
| --- | --- |
| Python 3.13 | App, testes e locks |
| Docker com buildx | Build da imagem |
| Terraform | Cria projeto, repositórios, políticas e OIDC no trial |
| GitHub CLI (`gh`) | Fork, variáveis, ambientes, workflows e PRs |
| JFrog CLI (`jf`) | Build info, varreduras e promoção |
| Helm | Chart do app |
| pre-commit | Lint e busca de segredos antes de cada commit |
| ShellCheck, jq, uv | Lint dos scripts, JSON e ambientes Python |

O script `scripts/install-prerequisites.sh` instala o que falta no Ubuntu ou Debian, nativo ou no WSL. Ele pula o que já existe, usa só instaladores oficiais e pede `sudo` para apt e `/usr/local/bin`. O Docker fica de fora: instale-o antes, como mostra o [docs/preparar-maquina.md](docs/preparar-maquina.md).

```bash
scripts/install-prerequisites.sh --check     # só lista o que falta
scripts/install-prerequisites.sh             # instala o que falta e roda pre-commit install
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

## Rodar no GitHub Codespaces

Se preferir não instalar nada, abra o repositório num **GitHub Codespace**. O [.devcontainer/](.devcontainer/devcontainer.json) monta um Ubuntu 24.04 com as ferramentas da tabela acima, Docker (Docker-in-Docker, com o builder `pyapp` do buildx), Node.js, Claude Code, GitHub Copilot, kind, kubectl, gitleaks e Hadolint. Na criação, ele também prepara o `.venv` com os locks e os hashes, instala o app, ativa o hook do pre-commit e baixa os providers do Terraform. No Codespace você não roda o `install-prerequisites.sh`: o `.devcontainer/` já o executa.

Abra o Codespace no **seu** repositório ou fork, nunca em `loonar-git/jfrog-usecases`: a demonstração altera `main`, tags, variáveis e ambientes. Escolha a máquina de 4 núcleos e 16 GB.

Ao abrir o Codespace, o VS Code mostra a pré-visualização do [guia de preparação](docs/preparar-maquina.md#alternativa-sem-instalar-nada-github-codespaces) no passo pendente ou, se a configuração já estiver completa, em [Rodar e editar o app](docs/preparar-maquina.md#rodar-e-editar-o-app).

Tudo o que envolve credencial fica com você, de propósito: entrar no GitHub (`gh`) e na JFrog (`jf`), fazer `docker login` e preencher o `.env`. Nenhum token entra no `devcontainer.json`. O guia também explica os limites do Codespace e o cuidado com o estado do Terraform.

## Rodar o app na sua máquina

Para conhecer o app antes da demonstração, sem JFrog:

```bash
python3.13 -m venv .venv && source .venv/bin/activate
pip install --require-hashes -r requirements-dev.lock
pip install --no-deps --no-build-isolation .
pytest
pyapp                                    # API em http://localhost:8080: /health e /version
```

## Segredos

Nenhum token, senha ou chave fica no repositório. O GitHub Actions entra na JFrog por OIDC, sem segredo guardado. Na sua máquina, use `jf login` ou o `.env`, criado a partir de `config/env.example` e ignorado pelo Git. O pre-commit roda o gitleaks antes de cada commit.

## Estrutura

```text
src/pyapp/                  app FastAPI: /health e /version
tests/                      testes do app
Dockerfile                  imagem em dois estágios, base fixada por digest
ci/                         scripts do pipeline: build, publicação, promoção, deploy e rebuild
.github/workflows/          pr, release, promote, deploy, rebuild e frogbot-scan
.devcontainer/              ambiente do GitHub Codespaces: devcontainer.json, lock das features e scripts de ciclo de vida
deploy/helm/pyapp/          chart do app, só por digest
platform/terraform/         projeto, repositórios, Xray, OIDC, papéis e Cleanup Policies
platform/check-trial.sh     testa evidência, promoção e Release Bundle no seu trial
tools/xray-webhook-relay/   converte o webhook do Xray no disparo do rebuild
config/                     modelo do .env e versões do app que recebem rebuild
scripts/                    instalação das ferramentas
docs/                       guias da demonstração
```

## Documentos

| Documento | Para quê |
| --- | --- |
| [docs/preparar-maquina.md](docs/preparar-maquina.md) | Preparar a máquina Windows (WSL 2) ou Linux antes do exercício, ou usar um GitHub Codespace |
| [docs/demo.md](docs/demo.md) | Fork do projeto e comandos e arquivos de cada seção da apresentação |
| [docs/preparacao.md](docs/preparacao.md) | Montar o ambiente no seu fork e no seu trial, depois do fork |
| [docs/consultas.md](docs/consultas.md) | Consultas de rastreio (AQL) sobre as imagens |
| [docs/especificacao.md](docs/especificacao.md) | Especificação técnica completa do projeto |

## Limites do trial

O trial Enterprise X libera Artifactory, Xray, build info, Release Bundle v2, OIDC, Cleanup Policies e MCP Server. Advanced Security, Curation, Catalog, AppTrust e Runtime aparecem bloqueados; por isso SAST, segredos e lint do Dockerfile rodam com ferramentas abertas (Bandit, gitleaks e Hadolint). O trial também não cria evidência assinada (`jf evd create` pede Enterprise+) e recusa o envio dos resultados do Frogbot V3, que pede Catalog Admin: o job do Frogbot só deixa um aviso, e os gates do PR são o `jf audit` e a imagem candidata. Valores de referência e problemas conhecidos estão na seção 11 do [docs/preparacao.md](docs/preparacao.md). Disponibilidade e licenciamento: confirme com a JFrog.

## Licença

Distribuído sob a licença MIT. Veja o arquivo [LICENSE](LICENSE).

© 2026 Loonar Tecnologia da Informação Ltda · CNPJ 35.831.986/0001-26 · Av. Paulista, 1499 - Sala 801, Bela Vista, São Paulo – SP, CEP 01311-928, Brasil
