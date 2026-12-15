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
# pip leaves the venv: the app does not need it, and the libraries it vendors carry CVEs
RUN /opt/venv/bin/pip install --no-cache-dir --no-deps --no-index /tmp/*.whl && \
    /opt/venv/bin/python -m pip uninstall -y pip

# Runtime filesystem: base without the system pip and the pip wheel of ensurepip
# (the scanner reads both), plus the user and the venv
FROM base AS rootfs
RUN python -m pip uninstall -y pip && \
    rm -f /usr/local/lib/python3.13/ensurepip/_bundled/*.whl && \
    useradd --system --uid 10001 --no-create-home app
COPY --from=deps /opt/venv /opt/venv

# Final image: no build tools, no root. A single layer, because the scanner reads
# every layer: a file removed in a later layer would still count as present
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
# scratch has no environment: PATH and LANG repeat the ones of python:3.13-slim
ENV PATH="/opt/venv/bin:/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin" \
    LANG=C.UTF-8 \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYAPP_IMAGE_VERSION="${APP_VERSION}-${IMAGE_REV}"
# Last, so a new date does not invalidate the cache of the layers above
ARG BUILD_DATE
LABEL org.opencontainers.image.created="${BUILD_DATE}"
ENV PYAPP_BUILD_DATE="${BUILD_DATE}"
USER 10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s \
  CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/health', timeout=2)"]
ENTRYPOINT ["pyapp"]
