# syntax=docker/dockerfile:1
ARG REGISTRY
ARG BASE_DIGEST

# Base python:3.13-slim through the project's Docker virtual, pinned by digest
FROM ${REGISTRY}/pyapp-docker/python:3.13-slim@${BASE_DIGEST} AS base
ARG REGISTRY
# apt uses the Artifactory Debian remotes (security first)
RUN sed -i \
      -e "s|http://deb.debian.org/debian-security|https://${REGISTRY}/artifactory/pyapp-debian-security-remote|" \
      -e "s|http://deb.debian.org/debian|https://${REGISTRY}/artifactory/pyapp-debian-remote|" \
      /etc/apt/sources.list.d/debian.sources
# Debian fixes; the credential only enters as a BuildKit secret
RUN --mount=type=secret,id=aptauth,target=/etc/apt/auth.conf.d/artifactory.conf \
    apt-get update && apt-get -y upgrade && rm -rf /var/lib/apt/lists/*

# Dependencies in a virtual environment, only from the lock with hashes
FROM base AS deps
COPY requirements.lock /tmp/requirements.lock
RUN --mount=type=secret,id=pipconf,target=/etc/pip.conf \
    --mount=type=cache,target=/root/.cache/pip \
    python -m venv /opt/venv && \
    /opt/venv/bin/pip install --require-hashes --no-deps -r /tmp/requirements.lock
# App wheel: built on release or downloaded from Artifactory on rebuild
COPY dist/*.whl /tmp/
RUN /opt/venv/bin/pip install --no-cache-dir --no-deps --no-index /tmp/*.whl

# Final image: no build tools, no root
FROM base AS runtime
ARG APP_VERSION
ARG IMAGE_REV
ARG VCS_REF
ARG BASE_DIGEST
LABEL org.opencontainers.image.title="pyapp" \
      org.opencontainers.image.version="${APP_VERSION}-${IMAGE_REV}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.base.name="python:3.13-slim" \
      org.opencontainers.image.base.digest="${BASE_DIGEST}"
RUN useradd --system --uid 10001 --no-create-home app
COPY --from=deps /opt/venv /opt/venv
ENV PATH="/opt/venv/bin:${PATH}" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYAPP_IMAGE_VERSION="${APP_VERSION}-${IMAGE_REV}"
USER 10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2)"]
ENTRYPOINT ["pyapp"]
