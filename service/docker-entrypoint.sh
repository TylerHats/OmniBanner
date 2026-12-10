#!/bin/sh
# OmniBanner container entrypoint (runs as the unprivileged "omnibanner" user).
# Fails early with an actionable message when a pre-existing volume is not writable
# (e.g. a volume created by an older, root-running image).
set -e

DATA_DIR="${OMNIBANNER_DATA_DIR:-/app/data}"
UPLOADS_DIR="/app/static/uploads"

fail=0
for d in "$DATA_DIR" "$UPLOADS_DIR"; do
    mkdir -p "$d" 2>/dev/null || true
    if [ ! -w "$d" ]; then
        echo "ERROR: $d is not writable by uid $(id -u) (omnibanner)." >&2
        fail=1
    fi
done

if [ "$fail" -ne 0 ]; then
    cat >&2 <<MSG

OmniBanner now runs as a non-root user (uid 10001). Volumes created by older
(root-running) images must be re-owned once, e.g.:

  docker run --rm -v omnibanner_data:/data -v omnibanner_uploads:/uploads \\
      alpine chown -R 10001:10001 /data /uploads

(adjust the volume names; for bind mounts run: chown -R 10001:10001 <host dir>).
MSG
    exit 1
fi

exec "$@"
