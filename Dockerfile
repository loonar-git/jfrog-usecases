# syntax=docker/dockerfile:1
ARG REGISTRY
ARG BASE_DIGEST

# Base python:3.13-slim pelo virtual Docker do projeto, fixada por digest
FROM ${REGISTRY}/pyapp-docker/python:3.13-slim@${BASE_DIGEST} AS base
ARG REGISTRY
# O apt usa os remotes Debian do Artifactory (security primeiro)
RUN sed -i \
      -e "s|http://deb.debian.org/debian-security|https://${REGISTRY}/artifactory/pyapp-debian-security-remote|" \
      -e "s|http://deb.debian.org/debian|https://${REGISTRY}/artifactory/pyapp-debian-remote|" \
      /etc/apt/sources.list.d/debian.sources
# Correções do Debian; a credencial só entra como secret do BuildKit
RUN --mount=type=secret,id=aptauth,target=/etc/apt/auth.conf.d/artifactory.conf \
    apt-get update && apt-get -y upgrade && rm -rf /var/lib/apt/lists/*

# Dependências num ambiente virtual, só a partir do lock com hashes
FROM base AS deps
COPY requirements.lock /tmp/requirements.lock
RUN --mount=type=secret,id=pipconf,target=/etc/pip.conf \
    --mount=type=cache,target=/root/.cache/pip \
    python -m venv /opt/venv && \
    /opt/venv/bin/pip install --require-hashes --no-deps -r /tmp/requirements.lock
# Wheel do app: gerado no release ou baixado do Artifactory no rebuild
COPY dist/*.whl /tmp/
# O pip sai do venv: o app não precisa dele, e as bibliotecas que ele embute têm CVEs
RUN /opt/venv/bin/pip install --no-cache-dir --no-deps --no-index /tmp/*.whl && \
    /opt/venv/bin/python -m pip uninstall -y pip

# Sistema de arquivos de execução: base sem o pip do sistema e sem o wheel do pip do ensurepip
# (o scanner lê os dois), mais o usuário e o venv
FROM base AS rootfs
RUN python -m pip uninstall -y pip && \
    rm -f /usr/local/lib/python3.13/ensurepip/_bundled/*.whl && \
    useradd --system --uid 10001 --no-create-home app
COPY --from=deps /opt/venv /opt/venv

# Imagem final: sem ferramentas de build e sem root. Uma só camada, porque o scanner lê
# todas as camadas: um arquivo removido numa camada posterior ainda contaria como presente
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
# scratch não tem ambiente: PATH e LANG repetem os do python:3.13-slim
ENV PATH="/opt/venv/bin:/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin" \
    LANG=C.UTF-8 \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYAPP_IMAGE_VERSION="${APP_VERSION}-${IMAGE_REV}"
# Por último, para uma data nova não invalidar o cache das camadas acima
ARG BUILD_DATE
LABEL org.opencontainers.image.created="${BUILD_DATE}"
ENV PYAPP_BUILD_DATE="${BUILD_DATE}"
USER 10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2)"]
ENTRYPOINT ["pyapp"]
