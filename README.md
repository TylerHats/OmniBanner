# OmniBanner

<p align="center">
  <img src="service/static/brand/logo.png" alt="OmniBanner Logo" width="140" height="140" style="border-radius: 12px;" />
</p>

<p align="center">
  <a href="https://github.com/TylerHats/OmniBanner/releases/latest"><img src="https://img.shields.io/github/v/release/TylerHats/OmniBanner?style=flat-square&labelColor=11161F&label=Release&color=10B981&logo=github" alt="Latest release" /></a>
  <a href="https://github.com/TylerHats/OmniBanner/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/TylerHats/OmniBanner/ci.yml?branch=main&style=flat-square&labelColor=11161F&label=Build&logo=github" alt="Build status" /></a>
  <a href="https://hub.docker.com/r/tylerhats/omnibanner"><img src="https://img.shields.io/docker/pulls/tylerhats/omnibanner?style=flat-square&labelColor=11161F&label=Docker%20pulls&color=2563EB&logo=docker" alt="Docker Hub pulls" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/TylerHats/OmniBanner?style=flat-square&labelColor=11161F&label=License&color=F59E0B" alt="License" /></a>
</p>

OmniBanner is a self-hosted notice banner control plane (Python / FastAPI) with a companion **WordPress plugin** and **universal JS embed**. Schedule announcements, maintenance windows, and outage alerts centrally across all connected sites without breaking full-page caching.

---

## Highlights

- **Customizable White-Label Web UI:** Custom app name, uploaded logo & favicon, primary/secondary colors, Light/Dark/System theme toggle, login subtitle, footer text, custom CSS, banner preset templates, CTA buttons, live countdowns, and a 3-channel live preview (Website Banner + Desktop/Mobile + Email + Uptime Kuma Markdown).
- **Per-Site Controls & Fleet Management:** Register sites via single-use **Onboarding Links** (or WordPress deep links), organize sites into groups/tags, override placement/mount selectors/z-index/paths/device/WP-role rules per site, and toggle a master kill-switch per site.
- **OIDC Single Sign-On (Authentik & Others):** Multi-provider OIDC with PKCE (`S256`), `state`/`nonce` validation, JWKS ID-token signature verification, live `.well-known/openid-configuration` tester, Authentik group-to-role mapping (`admin` / `editor` / `viewer`), optional Forward-Auth proxy headers, and break-glass local admin + TOTP MFA with backup codes.
- **Integrations:**
  - **Uptime Kuma:** Push monitors, Socket.IO Direct API (auto-creating/updating scheduled maintenance windows or pausing monitors with a live monitor picker), plus **inbound alert webhooks** to automatically publish incident banners when a monitor goes down.
  - **SMTP Campaigns:** Multipart HTML + plain-text emails, tag filtering, CSV import/export, and signed one-click unsubscribe links.
  - **Outbound Webhooks & ChatOps:** Signed HMAC-SHA256 JSON webhooks, Slack, Discord, Microsoft Teams, and ntfy.
- **Cache-Safe Performance:** Read-only cached public banner endpoints (`Cache-Control` + `ETag`) paired with `sendBeacon` buffered analytics and SQLite WAL mode (or PostgreSQL via `OMNIBANNER_DATABASE_URL`).

---

## Quick Start

### Option 1: Docker Hub / Docker Compose

Pull the prebuilt image from Docker Hub or build locally with Compose:

```bash
docker run -d --name omnibanner \
  -p 8000:8000 \
  -e OMNIBANNER_PUBLIC_URL=http://localhost:8000 \
  -v omnibanner_data:/app/data \
  -v omnibanner_uploads:/app/static/uploads \
  tylerhats/omnibanner:latest
```

> **Release automation:** publishing a GitHub Release builds the multi-arch (`linux/amd64` + `linux/arm64`) image with GitHub Actions and pushes it to Docker Hub (`tylerhats/omnibanner`) and GitHub Container Registry (`ghcr.io/tylerhats/omnibanner`) with the same tags: `:X.Y.Z`, `:X.Y`, `:X` and `:latest` (stable releases only; pre-releases only get their exact tag).

Or using Docker Compose:

```bash
cp .env.example .env
# Edit .env with your OMNIBANNER_PUBLIC_URL and optional OMNIBANNER_SECRET_KEY
docker compose up -d
```

### Option 2: Standalone Linux / Local Run

```bash
cd service
./run.sh
```

Or deploy on a fresh Linux host via the installer script:

```bash
curl -sSL https://raw.githubusercontent.com/TylerHats/OmniBanner/main/install.sh | bash
```

Visit `http://localhost:8000` to run the 4-step **Onboarding Setup Wizard** (`/setup`).

> **Security warning - complete setup immediately.** `POST /api/setup` is intentionally
> unauthenticated until the first setup finishes (it creates the first admin). Anyone who can
> reach a fresh instance can claim it. Run the wizard right after the first start, and do not
> expose a new instance to the internet (or keep it behind your proxy's access control) until
> setup is complete. After setup, the endpoint returns `400 Setup already completed`.

> **Upgrading from an older Docker image?** The container now runs as the unprivileged user
> `omnibanner` (uid/gid `10001`). Existing volumes created by older root-running images must be
> re-owned once:
> `docker run --rm -v omnibanner_data:/data -v omnibanner_uploads:/uploads alpine chown -R 10001:10001 /data /uploads`
> (the container prints this hint and exits if the volumes are not writable).

---

## Configuration (environment variables)

| Variable | Default | Description |
|---|---|---|
| `OMNIBANNER_PUBLIC_URL` | derived from request | Canonical external URL (OIDC redirect URIs, onboarding links). |
| `OMNIBANNER_SECRET_KEY` | auto-generated in `data/.secret_key` | 64-hex-char signing & encryption key. |
| `OMNIBANNER_DATA_DIR` | `./data` (`/app/data` in Docker) | Directory for the SQLite DB, secret key and scheduler lock. |
| `OMNIBANNER_DB_PATH` | `$OMNIBANNER_DATA_DIR/omnibanner.db` | Explicit SQLite file path. Ignored when `OMNIBANNER_DATABASE_URL` is set. |
| `OMNIBANNER_DATABASE_URL` | SQLite | SQLAlchemy URL override, e.g. `postgresql+psycopg://user:pass@host:5432/omnibanner` (the `psycopg` v3 driver is included in the image and `requirements.txt`). |
| `OMNIBANNER_DISABLE_SCHEDULER` | unset | Set to `1` to not run the background notification scheduler in this process. By default one process per data directory elects itself via `.scheduler.lock`. |
| `OMNIBANNER_TRUSTED_PROXIES` | `127.0.0.1,::1` | Comma-separated IPs/CIDRs of reverse proxies whose `X-Forwarded-For`/`-Proto`/`-Host` headers are trusted. See below. |
| `OMNIBANNER_RELOAD` | `0` | `run.sh` only: `1` enables uvicorn auto-reload for development. |
| `PORT` | `8000` | Listen port. |

### Reverse proxies & trusted proxies

OmniBanner decides the client IP (used for the login, pairing-claim and public-event rate limits) and
the external scheme/host from the **direct TCP peer**. `X-Forwarded-For`, `X-Forwarded-Proto` and
`X-Forwarded-Host` are honoured **only** when that peer matches `OMNIBANNER_TRUSTED_PROXIES`;
for any other peer they are ignored, so clients cannot spoof them. uvicorn is started with
`--no-proxy-headers` so the peer address is never rewritten from request headers.

- Default is loopback only. If your reverse proxy reaches OmniBanner from another address (the usual
  case with Docker), set `OMNIBANNER_TRUSTED_PROXIES` to the proxy's IP or network, e.g.
  `OMNIBANNER_TRUSTED_PROXIES=172.18.0.0/16`. Otherwise every request appears to come from the proxy
  and all users share one rate-limit bucket, and `https` detection falls back to `OMNIBANNER_PUBLIC_URL`.
- Set `OMNIBANNER_PUBLIC_URL` to your external URL when running behind TLS termination.
- Avoid `*`; it is only safe when the app port is reachable exclusively through your proxy.
  Bind the published port to loopback (`127.0.0.1:8000:8000`) when the proxy runs on the same host.

### Forward-Auth proxy login (Authentik proxy provider, etc.)

Header-based login (`allow_proxy_auth`, **Auth & OIDC** tab) is **off by default**. When enabled,
the identity headers (default `X-authentik-username` / `X-authentik-groups`) are accepted only if the
direct TCP peer matches that setting's **Trusted Proxy IPs** list. The default list is now loopback only
(`127.0.0.1,::1`); previous versions also pre-trusted the RFC1918 private ranges. Existing installs keep
the list already saved in their database - review it, and prefer the exact address of your auth proxy
over broad ranges. Make sure your proxy strips client-supplied copies of these headers and that
OmniBanner's port is not reachable except through that proxy.

---

## WordPress Quick Connect Onboarding

1. Download [omnibanner.zip](omnibanner.zip) directly from the repo or GitHub Releases (or click **Download WP Plugin (.zip)** inside your OmniBanner dashboard under **Sites & Onboarding**).
2. In WordPress, install and activate it via **Plugins -> Add New -> Upload Plugin**.
3. In your **OmniBanner** dashboard, open **Sites & Onboarding** and click **Create One-Time Onboarding Link** (optionally enter your WordPress URL to generate a direct setup deep link).
4. Paste the onboarding link into WordPress under **Settings -> OmniBanner -> Quick Connect via Onboarding Link** and click **Connect Site** (or click the deep link and confirm).
5. Branding, site ID, per-site site key, and per-site display controls sync automatically in one step.

### Self-Hosted WordPress Auto-Updates

- Connected WordPress sites automatically check your OmniBanner server (`/api/public/plugin/manifest.json`) for plugin updates, verify package SHA-256 checksums (`/api/public/plugin/download`), display native **View version details** changelogs, and support WordPress's built-in **Enable auto-updates** toggle on **Plugins -> Installed Plugins**.
- When an OmniBanner server upgrade bundles a newer plugin version, any connected site running an older version shows an **Update** badge in **Sites & Onboarding** until upgraded.

### Public Status Page & Calendar Feed
- Enable or customize the built-in public maintenance page at `/status` and iCalendar feed at `/status.ics` under **Branding**.

### Non-WordPress Websites (Universal JS Embed)

Copy the `<script src="https://banners.example.com/embed.js" data-api="https://banners.example.com" async></script>` snippet from the **Sites & Onboarding** tab into any HTML page.

---

## Authentik OIDC Setup

1. Create an **OAuth2/OpenID Provider** in Authentik (Confidential client, scopes `openid`, `profile`, `email`, `groups`).
2. Copy the **Callback Redirect URI** shown in OmniBanner (**Auth & OIDC** tab, e.g., `https://banners.example.com/auth/oidc/authentik/callback`) into Authentik's Redirect URIs.
3. Paste Authentik's **Issuer URL**, **Client ID**, and **Client Secret** into OmniBanner, optionally map `omnibanner-admins` / `omnibanner-editors` / `omnibanner-viewers`, and click **Test Discovery**.

---

## Development & Tests

```bash
pip install -r service/requirements.txt   # the tests import the app's dependencies
python3 -m py_compile service/*.py
python3 -m unittest discover -s service/tests -v
php -l wp-plugin/omnibanner.php
```
