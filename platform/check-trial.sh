#!/usr/bin/env bash
# platform/check-trial.sh — testa no trial o que decide o plano B (seção 6 da especificação).
# GRAVA NO TRIAL: build pyapp-check e caminho check/ dos repositórios DEV e QA do
# projeto em JFROG_CLI_BUILD_PROJECT (padrão pyapp).
# Precisa de: jf configurado (jf login) com token de admin ou project-admin, Terraform da fase 2
# aplicado e a chave de assinatura pyapp-rb criada no Keys Management.
# Resultado: reports/check-trial-<timestamp>.md (ignorado pelo Git); copie para docs/progresso.md.
# Uso: platform/check-trial.sh            versões, limitações conhecidas e depois os testes (pergunta antes)
#      platform/check-trial.sh --info     só versões e limitações conhecidas (só leitura)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
# shellcheck source=ci/lib.sh
source ci/lib.sh

B=pyapp-check
N="$(date +%Y%m%d%H%M%S)"
mkdir -p reports
OUT="reports/check-trial-$N.md"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

INFO_ONLY=false
case "${1:-}" in
  --info) INFO_ONLY=true ;;
  "") ;;
  *) die "opção desconhecida: $1 (use --info para gerar o relatório sem alterar o trial)" ;;
esac

# --- 0. Plataforma encontrada e limitações conhecidas (só leitura) -------------------------
# As versões vêm da plataforma; a API de uma instância SaaS não expõe o nome da assinatura
# (/api/system/licenses responde "Artifactory Online does not require license").
rt_version=$(jf rt curl -s /api/system/version 2>/dev/null | jq -r '.version // "indisponível"' 2>/dev/null || echo indisponível)
xr_version=$(jf xr curl -s /api/v1/system/version 2>/dev/null | jq -r '.xray_version // "indisponível"' 2>/dev/null || echo indisponível)
evd_version=$(jf api /evidence/api/v1/system/version 2>/dev/null || echo indisponível)
cli_version=$(jf --version 2>/dev/null | awk '{print $NF}')
# Evidências já presas aos Release Bundles do projeto (o Xray cria um VEX CycloneDX
# para cada Release Bundle v2 escaneado, mesmo quando o jf evd create é recusado)
q=$(jq -nc --arg r "$P-release-bundles-v2" '{query: "{ evidence { searchEvidence(where: {hasSubjectWith: {repositoryKey: \"\($r)\"}}, first: 100) { totalCount edges { node { predicateSlug createdBy } } } } }"}')
evd_rb=$(jf api /onemodel/api/v1/graphql -X POST -H 'Content-Type: application/json' -d "$q" 2>/dev/null \
  | jq -r '.data.evidence.searchEvidence | "\(.totalCount) (\([.edges[].node | "\(.predicateSlug) por \(.createdBy | split("@")[0])"] | unique | join(", ")))"' 2>/dev/null || echo indisponível)

{
  printf '# Verificação do trial %s\n\n## Plataforma encontrada\n\n| Item | Valor |\n| --- | --- |\n' "$N"
  printf '| Projeto JFrog | %s |\n' "$P"
  printf '| Artifactory | %s |\n| Xray | %s |\n| Serviço de evidências | %s |\n| JFrog CLI | %s |\n' \
    "$rt_version" "$xr_version" "$evd_version" "$cli_version"
  printf '| Assinatura | A API não informa a assinatura. Confira em Administration → Subscription (esperada: Enterprise X Trial). |\n'
  printf '| Evidências em %s-release-bundles-v2 | %s |\n' "$P" "$evd_rb"
  cat <<'MD'

## Limitações conhecidas do trial Enterprise X (testes de 11 a 15/12/2026)

| Recurso | Comportamento no trial | O que o projeto faz |
| --- | --- | --- |
| Evidências (`jf evd create`) | A publicação de evidências exige licença Enterprise+. A aba Evidence aparece nos pacotes e builds, mas fica vazia. A única evidência no Content Graph é o documento CycloneDX VEX que o Xray anexa automaticamente a cada Release Bundle v2 analisado. | Plano B: publica os relatórios como artefatos do build info com propriedades. O Release Bundle fornece a assinatura. |
| Promoção de Release Bundle v2 | Encerrada em 31/07/2026. O AppTrust a substitui apenas no Enterprise+. | Promove por cópia e registra o status do build (`ci/promote.sh`). O bundle serve apenas como registro assinado. |
| `jf rt build-promote --source-repo` | O comando falha porque não encontra os artefatos do build. | Executa `jf rt copy --build` por repositório e depois registra o status do build. |
| Advanced Security (análise contextual, SAST, segredos, IaC) | Bloqueado | Usa Bandit, gitleaks e Hadolint no CI. |
| Curation e Catalog | Bloqueados | Usa políticas e watches do Xray. O envio dos resultados do Frogbot retorna 403 por exigir Catalog Admin, por isso o CI emite apenas um aviso. |
| AppTrust, Runtime, Distribution, Edge, Workers, Connect, JFrog ML, múltiplos sites, Smart Archiving | Bloqueados ou ausentes | Fora do escopo da demonstração. São apresentados como possibilidades de evolução. |
| `TRIGGER_SECURITY` em uma função personalizada do projeto | Recusado por ser uma ação administrativa | As funções do CI não usam essa permissão. |
| Cleanup Policies | A API cria as políticas desativadas. | Executa `terraform apply -var cleanup_enabled=true` em uma segunda etapa. |
| Varredura e status do build apenas com funções do projeto | 403 | Faz uma segunda troca de token OIDC com o grupo `<projeto>-ci-build-scan` (`build_ops_token`). |
| Validade do trial | Termina na data exibida no Launcher. O acesso total exige verificação de e-mail. | Confira antes da demonstração. |
MD
} > "$OUT"
tail -n +3 "$OUT"

if $INFO_ONLY; then echo; echo "Resultados: $OUT"; exit 0; fi

confirm() {
  local answer
  read -r -p "$1 [s/N] " answer && [[ "${answer,,}" == s || "${answer,,}" == sim ]]
}

echo
echo "Este script grava dados no trial da JFrog (build $B/$N, caminho check/ em DEV e QA)."
confirm "Deseja continuar?" || { echo "Operação cancelada."; exit 1; }

printf '\n## Testes\n\n| Etapa | Resultado | Detalhes |\n| --- | --- | --- |\n' >> "$OUT"
record() { printf '| %s | %s | %s |\n' "$1" "$2" "${3//|/\/}" >> "$OUT"; echo "[$2] $1: $3"; }
# Linha útil do erro: o "message" da API quando a saída termina em erro JSON; senão, a última linha
why() {
  local m
  m=$(grep -o '"message"[[:space:]]*:[[:space:]]*"[^"]*"' <<<"$1" | tail -1 | sed -E 's/^"message"[[:space:]]*:[[:space:]]*"//; s/"$//')
  if [ -n "$m" ]; then printf '%s' "$m"; else tail -1 <<<"$1"; fi
}

# --- 1. Evidência: criar e conferir --------------------------------------------------------
step1() {
  jf_require_flags "evd create" --predicate --predicate-type --subject-repo-path --key || return 1
  jf_require_flags "evd verify" --subject-repo-path --public-keys || return 1
  openssl ecparam -name prime256v1 -genkey -noout -out "$tmp/evd.key" 2>/dev/null
  openssl ec -in "$tmp/evd.key" -pubout -out "$tmp/evd.pub" 2>/dev/null
  echo "check $N" > "$tmp/evidence-subject.txt"
  jf rt upload "$tmp/evidence-subject.txt" "$P-generic-dev-local/check/$N/" --flat --project="$P" || return 1
  printf '{"check":"%s","result":"passed"}\n' "$N" > "$tmp/predicate.json"
  jf evd create --predicate "$tmp/predicate.json" \
    --predicate-type "https://in-toto.io/attestation/test-result/v0.1" \
    --subject-repo-path "$P-generic-dev-local/check/$N/evidence-subject.txt" \
    --key "$tmp/evd.key" --project="$P" || return 1
  jf evd verify --subject-repo-path "$P-generic-dev-local/check/$N/evidence-subject.txt" \
    --public-keys "$tmp/evd.pub" --project="$P"
}
if out=$(step1 2>&1); then record "1. jf evd create e jf evd verify" SUCESSO "evidência criada e verificada"
else record "1. jf evd create e jf evd verify" FALHA "$(why "$out") → adote o plano B (a publicação de evidências exige Enterprise+; só aparece o VEX do Xray nos Release Bundles)"; fi

# --- 2. Promoção como o ci/promote.sh faz: cópia por build e depois status ---------------
# (o trial recusa build-promote --source-repo: "Unable to find artifacts of build ...")
step2() {
  jf_require_flags "rt copy" --build --project --fail-no-op || return 1
  echo "generic $N" > "$tmp/check.txt"
  python3 - "$tmp" <<'PY' || return 1
import sys, zipfile, pathlib
d = pathlib.Path(sys.argv[1])
name = "pyapp_check-0.0.1"
with zipfile.ZipFile(d / f"{name}-py3-none-any.whl", "w") as z:
    z.writestr("pyapp_check/__init__.py", "")
    z.writestr(f"{name}.dist-info/METADATA", "Metadata-Version: 2.1\nName: pyapp-check\nVersion: 0.0.1\n")
    z.writestr(f"{name}.dist-info/WHEEL", "Wheel-Version: 1.0\nGenerator: check\nRoot-Is-Purelib: true\nTag: py3-none-any\n")
    z.writestr(f"{name}.dist-info/RECORD", "")
PY
  jf rt upload "$tmp/check.txt" "$P-generic-dev-local/check/$N/" --flat --build-name=$B --build-number="$N" --project="$P" || return 1
  jf rt upload "$tmp/pyapp_check-0.0.1-py3-none-any.whl" "$P-pypi-dev-local/check/$N/" --flat \
    --build-name=$B --build-number="$N" --project="$P" || return 1
  jf rt build-publish $B "$N" --project="$P" || return 1
  for t in generic pypi; do
    jf rt copy "$P-$t-dev-local/(*)" "$P-$t-qa-local/{1}" --build="$B/$N" --project="$P" --fail-no-op || return 1
  done
  jf rt curl -sS --fail -XPOST -H "Content-Type: application/json" \
    "/api/build/promote/$B/$N?project=$P" -d '{"status":"QA","comment":"check-trial"}' > /dev/null || return 1
  g=$(jf rt search "$P-generic-qa-local/check/$N/*" | jq -r '.[].path')
  w=$(jf rt search "$P-pypi-qa-local/check/$N/*" | jq -r '.[].path')
  [ "$g" = "$P-generic-qa-local/check/$N/check.txt" ] || { echo "conteúdo do repositório Generic de QA: $g"; return 1; }
  [ "$w" = "$P-pypi-qa-local/check/$N/pyapp_check-0.0.1-py3-none-any.whl" ] || { echo "conteúdo do repositório PyPI de QA: $w"; return 1; }
  st=$(jf rt curl -sS "/api/build/$B/$N?project=$P" | jq -r '[.buildInfo.statuses[]?.status] | join(",")')
  [[ ",$st," == *",QA,"* ]] || { echo "status do build: '$st', esperado: QA"; return 1; }
}
if out=$(step2 2>&1); then record "2. Promoção (cópia por build e registro do status)" SUCESSO "cada cópia incluiu apenas os arquivos do respectivo repositório; status do build: QA"
else record "2. Promoção (cópia por build e registro do status)" FALHA "$(why "$out") → ajuste ci/promote.sh"; fi

# --- 3. Release Bundle v2 assinado com pyapp-rb --------------------------------------------
step3() {
  jf_require_flags "release-bundle-create" --spec --signing-key --project || return 1
  printf '{"files":[{"build":"%s/%s","project":"%s"}]}\n' "$B" "$N" "$P" > "$tmp/rb-spec.json"
  jf release-bundle-create $B "0.0.1-$N" --spec="$tmp/rb-spec.json" --signing-key=pyapp-rb --project="$P"
}
if out=$(step3 2>&1); then record "3. release-bundle-create" SUCESSO "Release Bundle $B 0.0.1-$N assinado com pyapp-rb"
else record "3. release-bundle-create" FALHA "$(why "$out")"; fi

# --- 4. Scan do build ----------------------------------------------------------------------
step4() {
  jf_require_flags "build-scan" --project --fail || return 1
  jf build-scan $B "$N" --project="$P" --fail=false
}
if out=$(step4 2>&1); then record "4. build-scan" SUCESSO "varredura concluída"
else record "4. build-scan" FALHA "$(why "$out")"; fi

echo; echo "Resultados: $OUT"

# --- Limpeza, só com confirmação ----------------------------------------------------------
cat <<MSG

Dados de teste criados:
  - build $B/$N (projeto $P)
  - $P-generic-dev-local/check/$N/, $P-generic-qa-local/check/$N/
  - $P-pypi-dev-local/check/$N/,    $P-pypi-qa-local/check/$N/
  - Release Bundle $B 0.0.1-$N (se a etapa 3 passou)
MSG
if confirm "Deseja excluir esses dados de teste agora?"; then
  jf_require_flags "rt delete" --quiet
  jf_require_flags "rt build-discard" --max-builds --delete-artifacts --project
  for r in generic-dev generic-qa pypi-dev pypi-qa; do
    jf rt delete "$P-$r-local/check/$N/" --quiet || true
  done
  jf rt build-discard $B --max-builds=0 --delete-artifacts=false --project="$P" || true
  jf release-bundle-delete-local $B "0.0.1-$N" --quiet --project="$P" || true
  echo "Exclusão solicitada. Confira o resultado na interface da plataforma."
fi
