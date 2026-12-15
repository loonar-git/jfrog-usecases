![Loonar · Plataforma JFrog na prática: do commit à produção, com segurança](banner-loonar-jfrog-usecases.png)

# Preparar a sua máquina

Faça este guia **antes do exercício**, de preferência um dia antes. Ele leva de 30 a 60 minutos e termina com uma conferência que mostra se está tudo pronto. Depois, siga o [docs/demo.md](demo.md), seção "Antes de começar".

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
~/jfrog-usecases-original/scripts/install-prerequisites.sh --check   # "all prerequisites present"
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
