#!/usr/bin/env bash
# tools/xray-webhook-relay/run-demo.sh [log|dispatch] — runs the relay in a container and exposes it
# through a temporary Cloudflare quick tunnel, only during the demo.
# Reads RELAY_SECRET, GH_REPO and GH_TOKEN (dispatch) from the environment; never from a file in Git.
# Prints the public URL: use it as relay_url (Terraform) with the path /xray.
set -euo pipefail
cd "$(dirname "$0")"
MODE="${1:-log}"
CLOUDFLARED="cloudflare/cloudflared:2026.12.0@sha256:cfe98613e211b393c5dd7dfd7adc4d302a16d87d7601b5f193edf343cc1e0254"
: "${RELAY_SECRET:?Exporte RELAY_SECRET com pelo menos 24 caracteres e o mesmo valor de TF_VAR_relay_secret.}"
if [ "$MODE" = "dispatch" ]; then : "${GH_REPO:?Exporte GH_REPO.}" "${GH_TOKEN:?Exporte GH_TOKEN.}"; fi

docker network create pyapp-relay > /dev/null 2>&1 || true
docker build -t pyapp-xray-relay:local .
mkdir -p captures
docker rm -f pyapp-xray-relay pyapp-relay-tunnel > /dev/null 2>&1 || true
# Variables passed by name: values do not appear in the command line
RELAY_MODE="$MODE" docker run -d --name pyapp-xray-relay --network pyapp-relay --user "$(id -u):$(id -g)" \
  -e RELAY_SECRET -e RELAY_MODE -e GH_REPO -e GH_TOKEN \
  -v "$PWD/captures:/captures" --read-only --tmpfs /tmp --cap-drop ALL \
  pyapp-xray-relay:local > /dev/null
docker run -d --name pyapp-relay-tunnel --network pyapp-relay "$CLOUDFLARED" \
  tunnel --no-autoupdate --url http://pyapp-xray-relay:8080 > /dev/null

for _ in $(seq 30); do
  url=$(docker logs pyapp-relay-tunnel 2>&1 | grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' | head -1 || true)
  [ -n "$url" ] && break
  sleep 1
done
[ -n "${url:-}" ] || { echo "URL do túnel não encontrada. Execute: docker logs pyapp-relay-tunnel" >&2; exit 1; }
echo "Modo do relay: $MODE"
echo "relay_url = \"$url/xray\""
echo "Capturas (modo log): $PWD/captures — anonimize os dados antes de usá-los nos testes."
echo "Para encerrar, execute: docker rm -f pyapp-xray-relay pyapp-relay-tunnel"
