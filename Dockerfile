# Base image pinned by digest (Dependabot keeps the digest current).
FROM python:3.15-slim@sha256:0f67aa500f18586fe4e9bb124c4431661e28e5254fddab76027fc8b8fc751b8a

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    OMNIBANNER_DATA_DIR=/app/data \
    PORT=8000

WORKDIR /app
LABEL org.opencontainers.image.licenses="AGPL-3.0-or-later"

# Pull in Debian security updates that land between upstream base-image rebuilds
# (e.g. openssl, glibc, zstd).
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*

COPY service/requirements.txt /app/requirements.txt
# pip is only needed at build time. Removing it (and ensurepip) keeps pip's vendored
# setuptools/pkg_resources (CVE-2025-47273) out of the runtime image.
RUN pip install --no-cache-dir -r /app/requirements.txt \
    && pip uninstall -y pip \
    && rm -rf /usr/local/lib/python3.*/ensurepip

# Unprivileged runtime user (uid/gid 10001)
RUN groupadd --system --gid 10001 omnibanner \
    && useradd --system --uid 10001 --gid omnibanner --no-create-home --shell /usr/sbin/nologin omnibanner

COPY service/ /app/
COPY omnibanner.zip /app/omnibanner.zip
RUN mkdir -p /app/data /app/static/uploads \
    && chmod 0755 /app/docker-entrypoint.sh \
    && chown -R omnibanner:omnibanner /app/data /app/static/uploads

USER omnibanner

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD python -c "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:%s/api/health' % os.environ.get('PORT', '8000'), timeout=3)" || exit 1

ENTRYPOINT ["/app/docker-entrypoint.sh"]

# Forwarded headers (X-Forwarded-For/Proto/Host) are NOT processed by uvicorn. OmniBanner
# applies them itself, and only for peers listed in OMNIBANNER_TRUSTED_PROXIES.
# (default: loopback only). See README "Reverse proxies & trusted proxies".
CMD ["sh", "-c", "exec uvicorn main:app --host 0.0.0.0 --port \"${PORT}\" --no-proxy-headers"]
