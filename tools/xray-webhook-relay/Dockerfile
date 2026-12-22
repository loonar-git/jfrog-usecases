# Relay do webhook do Xray. Só biblioteca padrão: nenhuma dependência de terceiros.
# Base fixada por digest (python:3.13-slim em 13/12/2026); atualize junto com a base do app.
FROM python:3.13-slim@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7
RUN useradd --system --uid 10001 --no-create-home relay
WORKDIR /app
COPY relay/ /app/relay/
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    RELAY_CAPTURE_DIR=/captures
USER 10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2)"]
ENTRYPOINT ["python", "-m", "relay.server"]
