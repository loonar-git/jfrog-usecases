# Roteiro da demonstração: pyapp na Plataforma JFrog

> **RASCUNHO para revisão humana.** Material para cliente: revise conteúdo, nomes de produto e planos antes de usar. Os planos citados no bloco 9 seguem o mapa de ofertas de dezembro de 2026 e precisam de confirmação da JFrog.

Duração: 100 minutos. A demonstração acompanha a vida de um app Python, do commit à nova versão da imagem gerada por uma correção de segurança. Os pipelines rodam ao vivo; os passos lentos têm uma execução gravada de reserva.

## Antes de começar

- Caches dos remotes aquecidos na véspera.
- Relay do webhook no ar e `relay_url` atualizado no Terraform.
- Abas abertas: Projects, Builds, Packages, Scans List, Watches & Policies, Release Lifecycle, GitHub Actions.
- Execução gravada de reserva à mão.

## Bloco 1. Caso de uso (5 min)

**Mensagem:** uma imagem envelhece mesmo sem mudança no código.

- O app `pyapp` gera três artefatos ligados: o wheel `pyapp-1.4.2-py3-none-any.whl`, o `requirements.lock` com hashes e a imagem `pyapp:1.4.2-N`.
- A versão do app só muda com código novo. A imagem ganha `1.4.2-2`, `1.4.2-3` quando o sistema operacional ou uma biblioteca recebe correção.
- Tela: Get Started.

## Bloco 2. Fundação (10 min)

**Mensagem:** tudo entra e sai por um lugar controlado, e a configuração é código.

- Projeto `pyapp` e repositórios por tecnologia e maturidade (DEV, QA, PROD).
- Remotes de PyPI, Docker Hub e Debian: a única porta de entrada de pacotes.
- CI sem senha fixa: GitHub Actions entra por OIDC, com uma identidade por tipo de workflow.
- Tags imutáveis e PROD só por promoção.
- Mostrar `platform/terraform`: o mesmo ambiente pode ser recriado em minutos.
- Telas: Projects, Repositories, Manage Integrations, Global Roles, Packages Settings.

## Bloco 3. Build ao vivo (15 min)

**Mensagem:** cada artefato tem origem rastreável.

- Criar a tag `v1.4.2` (ou mostrar a execução gravada).
- Acompanhar o workflow: dependências pelo Artifactory, testes, wheel, imagem com cache no Artifactory, varredura antes do push.
- No Artifactory: build info com commit, dependências e checksums; propriedades da imagem (`app.version`, `base.digest`, `lock.sha256`).
- Telas: Builds, Packages, Artifacts.

## Bloco 4. Segurança (20 min)

**Mensagem:** o mesmo critério de segurança vale do pull request à produção.

- Pull request com biblioteca vulnerável: o Frogbot comenta e reprova.
- Build reprovado pelo Xray antes de publicar a imagem.
- Pacote malicioso detectado na imagem de exemplo do trial.
- Exportação do SBOM da imagem em CycloneDX ou SPDX.
- SAST, segredos e lint do Dockerfile com ferramentas abertas (Bandit, gitleaks, Hadolint), com relatórios guardados junto do build.
- Telas: Scans List, Watches & Policies, Reports.

## Bloco 5. Cadeia de fornecimento e atestação (10 min)

**Mensagem:** cada versão que chega à produção tem registro imutável e assinado.

- Build info e Release Bundle assinado com a chave da plataforma.
- Evidências assinadas, se o teste do trial confirmar o recurso. Caso contrário, relatórios como artefatos do build e evidência apresentada como recurso do Enterprise+.
- Telas: Release Lifecycle, aba Evidence.

## Bloco 6. Promoção e deploy (15 min)

**Mensagem:** a produção recebe exatamente o que foi aprovado.

- Promoção barrada pelo Xray.
- Promoção liberada com aprovação do Release Manager no GitHub.
- Deploy por digest num cluster Kubernetes efêmero (kind) e teste de saúde e versão.
- Rollback: novo deploy do digest anterior, que continua em PROD.
- Telas: Builds (histórico de promoção), GitHub Actions.

## Bloco 7. Rebuild automático (15 min)

**Mensagem:** a correção de segurança vira nova versão da imagem sem mudar o código.

- Ligar a watch de PROD: o Xray encontra a CVE na `1.4.2-1`.
- O webhook dispara o rebuild, que gera `1.4.2-2` só se algum pacote mudou.
- Comparar pacotes e SBOM das duas imagens; mostrar menos vulnerabilidades na `1.4.2-2`.
- A nova versão passa pelos mesmos portões e é promovida para QA.
- Telas: Watch Violations, Threat Hub, Builds.

## Bloco 8. Operação e IA (5 min)

**Mensagem:** a plataforma responde perguntas sobre o que está em produção.

- Consulta de rastreio: quais imagens em PROD usam uma base antiga.
- Pergunta ao MCP Server da JFrog pelo Claude Code: "quais imagens usam esta versão do urllib3?"
- Telas: OneModel GraphQL, Integrations.

## Bloco 9. Evolução e perguntas (5 min)

**Mensagem:** o mesmo fluxo ganha mais controle com recursos que não fazem parte do trial.

- Advanced Security: análise de alcance, SAST e segredos da própria JFrog; menos rebuilds desnecessários.
- Curation: bloqueio de pacote de risco na entrada.
- AppTrust: portões por estágio e evidência contínua.
- Runtime: confirmação do que roda no cluster.

## Plano de contingência

| Problema | Saída |
| --- | --- |
| Pipeline lento | Execução gravada de reserva |
| Webhook não chega | Disparo manual do `pyapp-image-rebuild` |
| Recurso recusado pelo trial | Mostrar a tela e explicar o plano B |
