![Loonar · Plataforma JFrog na prática: do commit à produção, com segurança](banner-loonar-jfrog-usecases.png)

# Preparar a sua máquina

Faça este guia **antes do exercício**, de preferência um dia antes. Ele leva de 30 a 60 minutos e termina com uma conferência que mostra se está tudo pronto. Depois, siga o [docs/demo.md](demo.md), seção "Antes de começar". Não quer instalar nada? Use o [GitHub Codespaces](#alternativa-sem-instalar-nada-github-codespaces), que já traz as ferramentas.

Todo o exercício roda num terminal **Linux (Ubuntu)**:

- **No Windows**, o Ubuntu roda dentro do WSL 2. O VS Code abre o projeto dentro do Ubuntu, e o Docker atende o Ubuntu.
- **No Linux**, você usa o seu Ubuntu ou Debian direto.

| | Windows 10 ou 11 | Ubuntu ou Debian |
| --- | --- | --- |
| Terminal Linux | WSL 2 com Ubuntu 24.04 | O do sistema |
| Docker | Docker Desktop com integração WSL, ou Docker Engine dentro do Ubuntu | Docker Engine |
| Editor | VS Code no Windows, com a extensão WSL | VS Code |
| Git, Python, Terraform, `gh`, `jf`, Helm | Dentro do Ubuntu, pelo script do projeto | Pelo script do projeto |

## Antes de começar

- **Computador:** 8 GB de memória, ou 16 GB para mais folga, e 20 GB livres em disco.
- **Permissão de administrador:** no Windows, para instalar o WSL e o Docker Desktop; no Linux, `sudo`.
- **Contas:** GitHub, como membro da organização da demonstração, e usuário administrador na instância da JFrog, com a URL `https://<servidor>.jfrog.io`. O organizador envia os dois acessos.
- **Rede:** a máquina precisa chegar aos endereços abaixo. Em rede corporativa com proxy ou inspeção de TLS, teste antes; se algum falhar, peça a liberação à equipe de rede.

| Endereço | Para quê |
| --- | --- |
| `github.com`, `api.github.com`, `*.githubusercontent.com`, `cli.github.com` | Repositório, `gh` e instaladores |
| `<servidor>.jfrog.io`, `releases.jfrog.io`, `install-cli.jfrog.io` | Instância da JFrog e JFrog CLI |
| `registry-1.docker.io`, `auth.docker.io`, `production.cloudflare.docker.com`, `download.docker.com` | Docker |
| `pypi.org`, `files.pythonhosted.org`, `astral.sh`, `github.com/astral-sh` | Python e uv |
| `apt.releases.hashicorp.com`, `get.helm.sh` | Terraform e Helm |
| `*.trycloudflare.com` | Túnel do relay do webhook, na seção 7 do `docs/demo.md` |

## Caminho A: Windows

### A1. Confira o Windows

- Windows 10 22H2 ou Windows 11, com as atualizações em dia (Configurações → Windows Update).
- Virtualização ligada: Gerenciador de Tarefas → Desempenho → CPU → "Virtualização: Habilitado". Se aparecer "Desabilitado", ligue-a na BIOS ou UEFI (Intel VT-x ou AMD-V). Em notebook da empresa, peça ao suporte.

### A2. Instale o WSL 2 com Ubuntu

No **PowerShell como administrador**:

```powershell
wsl --install -d Ubuntu-24.04
```

Reinicie o Windows quando pedir. Na primeira abertura, o Ubuntu pede um usuário e uma senha do Linux. Essa senha é a do `sudo`; anote-a.

Confira no PowerShell, sem ser administrador:

```powershell
wsl --update
wsl -l -v          # Ubuntu-24.04 com VERSION 2
```

Se aparecer `VERSION 1`, converta: `wsl --set-version Ubuntu-24.04 2`.

Recomendado: instale o **Windows Terminal** (Microsoft Store) e abra o Ubuntu por ele.

Opcional: limite a memória do WSL se a máquina tiver pouca. Crie `%UserProfile%\.wslconfig` com:

```ini
[wsl2]
memory=6GB
```

Depois rode `wsl --shutdown` e abra o Ubuntu de novo.

### A3. Instale o Docker

Escolha **uma** das opções.

**Opção 1: Docker Desktop.** É o caminho mais simples. O Docker Desktop é gratuito para uso pessoal, educação e empresas com menos de 250 funcionários **e** menos de US$ 10 milhões de faturamento anual; fora disso, exige assinatura paga. Confira com a sua empresa antes de instalar.

1. Baixe e instale o Docker Desktop em <https://docs.docker.com/desktop/setup/install/windows-install/>, com a opção "Use WSL 2" marcada.
2. Abra o Docker Desktop. Em Settings → General, confirme "Use the WSL 2 based engine".
3. Em Settings → Resources → WSL integration, ligue a integração com o **Ubuntu-24.04** e clique em "Apply & restart".

**Opção 2: Docker Engine dentro do Ubuntu.** Sem licença do Docker Desktop. Primeiro confira se o Ubuntu do WSL roda com systemd:

```bash
ps -p 1 -o comm=      # deve mostrar systemd
```

Se mostrar outra coisa, crie o arquivo e reinicie o WSL (`wsl --shutdown` no PowerShell):

```bash
printf '[boot]\nsystemd=true\n' | sudo tee /etc/wsl.conf
```

Depois siga o passo **B2** do caminho Linux, dentro do Ubuntu. Não instale as duas opções ao mesmo tempo.

Teste no terminal do **Ubuntu**:

```bash
docker version                 # mostra Client e Server
docker buildx version
docker run --rm hello-world    # "Hello from Docker!"
```

### A4. Instale o VS Code com a extensão WSL

1. Instale o VS Code **no Windows**: <https://code.visualstudio.com/>. Na instalação, marque "Adicionar ao PATH".
2. No VS Code, instale a extensão **WSL** (`ms-vscode-remote.remote-wsl`).
3. Abra projetos sempre **a partir do Ubuntu**, com `code .` dentro da pasta. Na primeira vez, o VS Code instala o seu servidor no Ubuntu. No canto inferior esquerdo aparece "WSL: Ubuntu-24.04".

### A5. Regras do Windows para este exercício

- **Guarde o projeto no disco do Ubuntu** (`~`, por exemplo `/home/<usuário>/jfrog-usecases-ana`), nunca em `/mnt/c/...`. Em `/mnt/c`, o Git, o Docker e os scripts ficam lentos e perdem as permissões de execução.
- **Use o Git do Ubuntu**, não o Git for Windows. Um clone feito pelo Windows troca o fim de linha dos scripts e causa o erro `$'\r': command not found`.
- **Rode todos os comandos no terminal do Ubuntu** (ou no terminal do VS Code conectado ao WSL), nunca no PowerShell, exceto os da seção A2.

Siga para a parte comum, seção C.

## Caminho B: Ubuntu ou Debian

O script do projeto atende Ubuntu e Debian com `apt`, como Ubuntu 22.04 e 24.04 e Debian 12, em máquina física, virtual ou no WSL.

### B1. Pacotes básicos

```bash
sudo apt-get update
sudo apt-get install -y git curl ca-certificates
```

### B2. Instale o Docker Engine

Use o repositório oficial do Docker. **Não use o Docker do snap**: ele não acessa direito a pasta pessoal e os segredos do build.

No **Ubuntu** (no WSL também):

```bash
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```

No **Debian**, troque `linux/ubuntu` por `linux/debian` nas duas URLs e use `$VERSION_CODENAME`.

Deixe o seu usuário usar o Docker sem `sudo` e abra uma sessão nova (saia e entre de novo, ou rode `newgrp docker`):

```bash
sudo usermod -aG docker "$USER"
```

O grupo `docker` dá poder de administrador da máquina. Faça isso só na sua máquina de trabalho.

Teste:

```bash
docker version                 # mostra Client e Server
docker buildx version
docker run --rm hello-world    # "Hello from Docker!"
```

Referência: <https://docs.docker.com/engine/install/ubuntu/> e <https://docs.docker.com/engine/install/debian/>.

### B3. Instale o VS Code

Baixe o pacote `.deb` em <https://code.visualstudio.com/> e instale com `sudo apt-get install ./code_*.deb`, ou use `sudo snap install code --classic`. Abra o projeto com `code .` dentro da pasta.

Siga para a parte comum, seção C.

## C. Parte comum: ferramentas, contas e conferência

Todos os comandos desta seção rodam no terminal Linux: Ubuntu do WSL ou o seu Linux.

### C1. Instale as ferramentas do projeto

O projeto traz um script que instala o que falta: Python 3.13, uv, pre-commit, Terraform, GitHub CLI (`gh`), JFrog CLI (`jf`), Helm, jq e ShellCheck. Ele usa só instaladores oficiais, pula o que já existe e pede a senha do `sudo`. Baixe uma cópia do projeto original só para rodá-lo:

```bash
cd ~
git clone https://github.com/loonar-git/jfrog-usecases.git jfrog-usecases-original
jfrog-usecases-original/scripts/install-prerequisites.sh --no-hooks
```

Garanta que `~/.local/bin` está no PATH (uv, Python 3.13 e pre-commit ficam lá) e abra um terminal novo:

```bash
grep -q '.local/bin' ~/.bashrc || echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
```

Esta cópia serve só para instalar as ferramentas. O seu repositório de trabalho é criado no `docs/demo.md`; depois disso, apague esta pasta com `rm -rf ~/jfrog-usecases-original`.

### C2. Configure o Git

```bash
git config --global user.name "Seu Nome"
git config --global user.email "seu.email@empresa.com"
git config --global init.defaultBranch main
git config --global core.autocrlf input
```

### C3. Entre no GitHub e na JFrog

GitHub, pelo navegador, com o escopo `workflow`, que permite enviar os arquivos de `.github/workflows`:

```bash
gh auth login -h github.com -p https -w -s workflow
gh auth setup-git              # o git passa a usar o login do gh
gh auth status                 # Logged in, com os escopos repo e workflow
```

JFrog, também pelo navegador:

```bash
jf login                       # informe a URL https://<servidor>.jfrog.io e confirme no navegador
jf rt ping                     # OK
```

No WSL, se o navegador não abrir sozinho, copie o endereço que o comando mostra e cole no navegador do Windows.

### C4. Instale as extensões do VS Code

No VS Code (no Windows, com a janela conectada ao WSL):

| Extensão | Identificador |
| --- | --- |
| Python | `ms-python.python` |
| HashiCorp Terraform | `hashicorp.terraform` |
| GitHub Actions | `github.vscode-github-actions` |
| YAML | `redhat.vscode-yaml` |

### C5. Confira tudo

```bash
~/jfrog-usecases-original/scripts/install-prerequisites.sh --check   # "Todos os pré-requisitos estão disponíveis."
python3.13 --version             # Python 3.13.x
docker run --rm hello-world      # Hello from Docker!
docker buildx version
terraform version
gh auth status
jf rt ping                       # OK
helm version --short
pre-commit --version
```

Se tudo respondeu como esperado, a máquina está pronta. Siga para o [docs/demo.md](demo.md), seção "Antes de começar".

## Alternativa sem instalar nada: GitHub Codespaces

Em vez dos caminhos A e B e da seção C, você pode trabalhar num **GitHub Codespace**: um Ubuntu 24.04 na nuvem, aberto no navegador ou no VS Code, que já vem com as ferramentas deste guia. Você só precisa de uma conta do GitHub com Codespaces liberado. As credenciais continuam com você: o Codespace não traz login, `.env` nem segredo.

**O Codespace já está aberto?** Vá direto aos [próximos passos manuais](#próximos-passos-manuais).

### O que já vem pronto

O [.devcontainer/](../.devcontainer/devcontainer.json) monta o ambiente na criação:

| Item | Como chega |
| --- | --- |
| Python 3.13, uv, pre-commit, Terraform, `gh`, `jf`, Helm 4.3.3, jq e ShellCheck | `scripts/install-prerequisites.sh`, o mesmo da seção C1 |
| Docker com buildx | Feature Docker-in-Docker; a partida cria o builder `pyapp` (driver `docker-container`), que o cache do `ci/build-image.sh` exige |
| Node.js LTS e Claude Code | Features do devcontainer |
| kind, kubectl, gitleaks e Hadolint | Binários com versão fixada e SHA-256 conferido; são opcionais, porque a demonstração cria o cluster no GitHub Actions |
| `.venv`, app instalado e hook do pre-commit | `pip install --require-hashes -r requirements-dev.lock`, `pip install --no-deps --no-build-isolation .` e `pre-commit install`; o `.venv/bin` entra no início do `PATH` de todo terminal |
| Providers do Terraform | `terraform init -backend=false`, sem alterar o `.terraform.lock.hcl` |
| Extensões do VS Code | Python, Ruff, Terraform, GitHub Actions, YAML, ShellCheck, Hadolint, TOML, Kubernetes, Copilot e Copilot Chat |
| Pré-visualização deste guia na seção correspondente à configuração do Codespace | Extensão local `.devcontainer/codespace-guide`, empacotada e instalada pelo `.devcontainer/post-attach.sh` |

O Claude Code lê o `CLAUDE.md` e o `.claude/settings.json` do repositório, então as confirmações antes de comandos que mudam algo fora da pasta continuam valendo. O Copilot exige licença própria.

### Crie o Codespace

1. No GitHub, abra o **seu** repositório ou fork ([docs/demo.md](demo.md), "Antes de começar"), clique em **Code** → **Codespaces** → **New with options** e escolha a máquina de 4 núcleos e 16 GB. Docker, build de imagem e Terraform no mesmo Codespace pedem folga; a máquina de 2 núcleos não foi testada.
2. Não crie o Codespace em `loonar-git/jfrog-usecases`: a demonstração altera `main`, tags, variáveis e ambientes. Se já criou, o relatório da criação avisa, e o passo 2 do [docs/demo.md](demo.md) mostra como apontar o `origin` para o seu repositório.
3. Espere a criação terminar. O terminal mostra o relatório de verificação (`install-prerequisites.sh --check`), os avisos e os próximos passos.

A extensão Auto-Open Workspace abre automaticamente o [jfrog-usecases.code-workspace](../jfrog-usecases.code-workspace) no VS Code. Se o Codespace já existia antes dessa configuração, execute **Codespaces: Rebuild Container** na paleta de comandos para aplicá-la.

Sempre que você abre o Codespace no VS Code, este guia aparece na pré-visualização de Markdown. Sem `.env`, a prévia começa no início da seção do Codespaces. Depois, ela vai para o primeiro passo pendente: preencher o `.env`, entrar no GitHub, na JFrog ou no Docker. Quando a configuração está completa, a prévia abre em **[Rodar e editar o app](#rodar-e-editar-o-app)**. A extensão usa apenas informações locais, sem validar os logins pela rede.

Para atualizar a posição sem reabrir o Codespace, use **pyapp: Abrir o guia do Codespace** na paleta de comandos. A configuração `pyappGuide.openOnStartup` aceita `codespaces` (padrão), `always` (também em Dev Containers locais) ou `never` (só pelo comando).

O terminal abre na pasta do repositório, com o `.venv/bin` no início do `PATH`: `python`, `pytest`, `ruff`, `pyapp` e `pip-compile` funcionam sem ativar nada, mesmo que o prompt não mostre `(.venv)`.

### Próximos passos manuais

Ao criar o devcontainer, o [post-create.sh](../.devcontainer/post-create.sh) mostra estes oito passos no terminal. Eles ficam a seu cargo, conforme o [CLAUDE.md](../CLAUDE.md).

1. **[Configure o `.env`](#preencha-o-env).** Se o arquivo ainda não existir, rode `cp config/env.example .env`. Preencha `JF_URL`, `JF_HOST`, `JFROG_CLI_BUILD_PROJECT`, `JF_OIDC_PROVIDER` e `GH_REPO`.
2. **[Entre no GitHub](#entre-no-github).** Rode `unset GITHUB_TOKEN` em cada terminal novo: o token do Codespaces não permite enviar workflows nem criar repositórios. Para configurar o login e o Git, rode `gh auth login -h github.com -p https -w -s workflow && gh auth setup-git`.
3. **[Entre na JFrog](#entre-na-jfrog).** Rode `jf login`. Sem navegador, carregue o `.env` e siga o exemplo abaixo para fornecer o token pela entrada padrão de `jf c add <id> --url="$JF_URL" --access-token-stdin --interactive=false`. Substitua `<id>` por um nome, como `trial`.
4. **[Entre no Docker e confira o ambiente](#entre-no-docker-e-confira-tudo).** Rode `set -a; source .env; set +a; docker login "$JF_HOST"`.
5. **Trabalhe no seu próprio repositório ou fork**, nunca em `loonar-git/jfrog-usecases`. Confira o `origin` antes de enviar alterações, como explica o [guia da demonstração](demo.md).
6. **[Reinstale o app](#rodar-e-editar-o-app) depois de editar `src/`** com `.venv/bin/python -m pip install --no-deps --no-build-isolation .`.
7. **[Proteja o estado do Terraform](#limites-e-cuidados) antes de excluir o Codespace.** Faça backup de `platform/terraform/terraform.tfstate` fora do Codespace ou, se for remover os recursos, confira o plano e execute `terraform destroy`.
8. **Exclua o Codespace ao terminar.** Só pará-lo mantém as credenciais em `~/.config/gh`, `~/.jfrog` e `~/.docker/config.json`. Veja como [revogar os tokens e excluir o Codespace](#limites-e-cuidados).

### Preencha o `.env`

Se o `.env` já existir, edite-o sem repetir o `cp`. Depois de salvar, carregue as variáveis no terminal.

```bash
cp config/env.example .env        # preencha JF_URL, JF_HOST, JFROG_CLI_BUILD_PROJECT, JF_OIDC_PROVIDER e GH_REPO
set -a; source .env; set +a
```

O significado de cada variável e a escolha da chave de projeto estão no [docs/preparacao.md](preparacao.md), seção 0.1.

### Entre no GitHub

O token que o Codespace já traz (`GITHUB_TOKEN`) só alcança o repositório de origem: ele não cria repositórios nem envia `.github/workflows`. O `gh` e o git o usam antes de qualquer login seu, então limpe-o **no terminal em que for entrar**:

```bash
unset GITHUB_TOKEN                                    # só neste terminal; repita em cada terminal novo
gh auth login -h github.com -p https -w -s workflow   # abra o endereço mostrado e informe o código
gh auth setup-git                                     # o git passa a usar o login do gh
gh auth status                                        # a sua conta, com os escopos repo e workflow
```

Sem o `unset`, o `gh auth login` se recusa a guardar o login e avisa que o `GITHUB_TOKEN` está em uso. Envie com `git push` pelo terminal em que rodou o `unset`. Não remova o `GITHUB_TOKEN` do ambiente inteiro do Codespace: ele é o acesso ao repositório de origem. Referência: <https://docs.github.com/en/codespaces/troubleshooting/troubleshooting-authentication-to-a-repository>.

**Alternativa sem repetir o login:** crie em <https://github.com/settings/codespaces> um segredo de usuário chamado `GH_TOKEN`, com um token pessoal clássico (escopos `repo`, `workflow` e `read:org`), liberado só para o repositório em que você vai trabalhar. O `gh`, e o git depois do `gh auth setup-git`, usam o `GH_TOKEN` antes do `GITHUB_TOKEN`: você dispensa o `unset` e o login pelo navegador. Revogue o token quando terminar.

### Entre na JFrog

```bash
jf login                       # informe a URL https://<servidor>.jfrog.io; abra o endereço mostrado no navegador e confirme
jf rt ping                     # OK
```

Se estiver sem navegador ou o login não concluir, use um token de acesso (gere-o como no [docs/preparacao.md](preparacao.md), seção 0.1, "Token de administrador próprio"), sem gravá-lo em arquivo nem no histórico:

```bash
set -a; source .env; set +a
read -rsp 'Token de acesso da JFrog: ' JF_TOKEN; echo
printf '%s' "$JF_TOKEN" | jf c add trial --url="$JF_URL" --access-token-stdin --interactive=false
unset JF_TOKEN
jf rt ping                     # OK
```

### Entre no Docker e confira tudo

```bash
set -a; source .env; set +a
docker login "$JF_HOST"                         # usuário da plataforma e token; só para as seções 1 e 4 do docs/demo.md
docker buildx ls                                # o builder pyapp aparece na lista
bash scripts/install-prerequisites.sh --check   # "Todos os pré-requisitos estão disponíveis."
pytest                                          # testes do app, com cobertura mínima de 90%
gh auth status
jf rt ping                                      # OK
```

Se tudo respondeu como esperado, siga para o [docs/demo.md](demo.md), seção "Antes de começar". Nele, os comandos rodam no terminal do Codespace e `<dono>/<repo>` é o seu repositório.

### Rodar e editar o app

O `pyapp` sobe na porta 8080, que o Codespace encaminha: abra o endereço pela aba **Ports**.

```bash
pyapp                                           # API em http://localhost:8080: /health e /version
```

Depois de editar o código em `src/`, reinstale o app: os testes usam a cópia instalada, e o `pip install -e .` falha com o lock com hashes.

```bash
.venv/bin/python -m pip install --no-deps --no-build-isolation .
```

### Limites e cuidados

- **Estado do Terraform e `.env`.** O `.env`, o `platform/terraform/terraform.tfvars` e o `platform/terraform/terraform.tfstate` ficam fora do Git, então existem só no disco do Codespace. Apagar o Codespace os apaga, e sem o estado o Terraform deixa de enxergar o que criou na JFrog. Antes de apagar, rode o `terraform destroy` (depois de conferir no `plan` que só aparecem recursos com a sua chave, como no [docs/preparacao.md](preparacao.md), seção 0.1), ou copie o estado para a sua máquina, fora do Git:

  ```bash
  gh codespace cp -e 'remote:/workspaces/<repo>/platform/terraform/terraform.tfstate' .   # na sua máquina; <repo> é o nome do repositório
  ```

- **Credenciais no disco.** O `gh`, o `jf` e o `docker login` guardam o login em `~/.config/gh`, `~/.jfrog` e `~/.docker/config.json`. Quando terminar, revogue o token da JFrog (e o `GH_TOKEN`, se usou) e apague o Codespace: `gh codespace delete`, ou a página <https://github.com/codespaces>.
- **Parada, duração e retenção.** Por padrão, o Codespace para depois de 30 minutos sem atividade, roda no máximo 12 horas seguidas e é apagado depois de 30 dias parado. A organização dona do repositório pode encurtar esses prazos. Referências: <https://docs.github.com/en/codespaces/setting-your-user-preferences/setting-your-timeout-period-for-github-codespaces> e <https://docs.github.com/en/codespaces/setting-your-user-preferences/configuring-automatic-deletion-of-your-codespaces>.
- **Custo.** O Codespace consome horas de computação e armazenamento do plano de quem o criou. Pare-o (`gh codespace stop`) quando não estiver usando.
- **Prebuild (opcional).** Quem administra o repositório pode ativar um prebuild (Settings → Codespaces → Set up prebuild) para a criação ser mais rápida. Ele roda só os passos de criação e de atualização do conteúdo, não os avisos nem os logins, e consome minutos do Actions e armazenamento. Referência: <https://docs.github.com/en/codespaces/prebuilding-your-codespaces/about-github-codespaces-prebuilds>.
- **Relay do webhook.** O `tools/xray-webhook-relay/run-demo.sh` roda no Docker do Codespace e sai por um túnel `*.trycloudflare.com`: não há porta para encaminhar.

## Problemas comuns

| Sintoma | Causa provável | O que fazer |
| --- | --- | --- |
| `permission denied ... /var/run/docker.sock` | Usuário fora do grupo `docker`, ou sessão antiga | `sudo usermod -aG docker "$USER"` e abra uma sessão nova |
| `docker: command not found` no Ubuntu do WSL, com Docker Desktop | Integração WSL desligada | Docker Desktop → Settings → Resources → WSL integration → ligue o Ubuntu-24.04 |
| `Cannot connect to the Docker daemon` | Docker Desktop fechado, ou Docker Engine parado | Abra o Docker Desktop, ou rode `sudo systemctl start docker` |
| `$'\r': command not found` ao rodar um script | Projeto clonado pelo Windows | Apague a pasta e clone de novo dentro do Ubuntu, em `~` |
| Git e Docker muito lentos no WSL | Projeto em `/mnt/c/...` | Mova o projeto para `~` |
| `python3.13: command not found` ou `pre-commit: command not found` | `~/.local/bin` fora do PATH | Seção C1 e abra um terminal novo |
| `wsl --install` diz que a virtualização está desligada | Virtualização desligada na BIOS ou UEFI | Seção A1 |
| Erros de certificado (`x509`, `SSL`) no `docker pull`, `pip` ou `jf` | Proxy corporativo com inspeção de TLS | Peça à equipe de rede a liberação dos endereços da tabela "Rede", ou o certificado da empresa para instalar no Ubuntu |
| Sem internet no WSL com VPN ligada | A VPN não encaminha o tráfego do WSL | No Windows 11, acrescente `networkingMode=mirrored` à seção `[wsl2]` do `.wslconfig` e rode `wsl --shutdown` |
| Token recusado ou "expired" logo depois de suspender o notebook | Relógio do WSL atrasado | `wsl --shutdown` no PowerShell e abra o Ubuntu de novo |
| `gh` recusa enviar `.github/workflows` | Login sem o escopo `workflow` | `gh auth refresh -h github.com -s workflow` |
| No Codespace: `gh auth login` avisa que o `GITHUB_TOKEN` está em uso, ou `gh` e `git push` recusam com 403 | O `GITHUB_TOKEN` do Codespace só alcança o repositório de origem e vale antes do seu login | `unset GITHUB_TOKEN` no terminal, `gh auth login -h github.com -p https -w -s workflow` e `gh auth setup-git` |
| No Codespace: `pytest`, `ruff` ou `pyapp` não encontrado, ou `ModuleNotFoundError: pyapp` | O `.venv` não foi criado (um passo da criação falhou), ou o app não foi reinstalado depois de editar `src/` | `bash .devcontainer/update-content.sh` recria o `.venv` e reinstala o app; depois de editar `src/`, basta `python -m pip install --no-deps --no-build-isolation .` |
| No Codespace: aviso do Ruff "No Python environment extension is available" na primeira abertura | No primeiro boot, o VS Code instala as extensões em paralelo e o Ruff pode ser ativado antes da extensão Python. O aviso aparece só uma vez | Nada a fazer: o `devcontainer.json` fixa `ruff.path` em `.venv/bin/ruff`, a mesma versão do `requirements-dev.lock`. Para conferir, veja "Using 'path' setting: .../.venv/bin/ruff" na saída **Ruff** |
| No Codespace: o guia não abriu sozinho ou abriu no passo errado | A abertura automática pode estar desativada ou a configuração local pode estar incompleta | Confira `pyappGuide.openOnStartup` e use **pyapp: Abrir o guia do Codespace**. A saída **pyapp guide** mostra o passo detectado (`next step`). Se o comando não existir, rode `bash .devcontainer/post-attach.sh` |
| No Codespace: `Cannot connect to the Docker daemon` logo depois de abrir | O Docker-in-Docker ainda está subindo (a partida espera até 60 s) | Espere e rode `docker info`; se persistir, `bash .devcontainer/post-start.sh` |
| O Codespace abre em "recovery mode" | Um passo obrigatório do `.devcontainer/` falhou, por exemplo a rede caiu durante o `install-prerequisites.sh` | Paleta de comandos → "Codespaces: View Creation Log", corrija a causa e rode "Codespaces: Rebuild Container" |
| No Codespace: faltam `kind`, `kubectl`, `gitleaks` ou `hadolint` | Um instalador opcional falhou, e o relatório da criação avisou | `bash ci/install-scanners.sh ~/.local/bin` e `bash .devcontainer/install-k8s-tools.sh ~/.local/bin` |
