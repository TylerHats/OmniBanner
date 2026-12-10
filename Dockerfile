# Base image pinned by digest (Dependabot keeps the digest current).
FROM python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    OMNIBANNER_DATA_DIR=/app/data \
    PORT=8000

WORKDIR /app

# Pull in Debian security updates that land between upstream base-image rebuilds
# (e.g. openssl, glibc, zstd).
RUN apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/*

COPY service/requirements.txt /app/requirements.txt
RUN pip install --no-cache-dir -r /app/requirements.txt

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
