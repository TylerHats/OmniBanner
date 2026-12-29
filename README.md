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
| `OMNIBANNER_TRUSTED_PROXIES` | DB `trusted_proxy_ips` (`127.0.0.1,::1`) | Optional env override for trusted proxy IPs/CIDRs or presets (`loopback`, `uniquelocal`, `linklocal`). When set, locks/overrides the Setup Wizard & **Auth & OIDC** DB setting. |
| `OMNIBANNER_RELOAD` | `0` | `run.sh` only: `1` enables uvicorn auto-reload for development. |
| `PORT` | `8000` | Listen port. |

### Reverse proxies, Setup Wizard tester & HTTPS cookies

OmniBanner determines the client IP (used for login, pairing-claim, and public-event rate limits) and
external scheme/host from the **direct TCP peer**. `X-Forwarded-For`, `X-Forwarded-Proto`, and
`X-Forwarded-Host` are honored **only** when that peer matches the active trusted proxy list
(`OMNIBANNER_TRUSTED_PROXIES` when set, otherwise the database-backed `trusted_proxy_ips` setting).
`uvicorn` starts with `--no-proxy-headers` so the peer address is never rewritten from request headers.

- **Proxy Setup Wizard (`/setup` & Auth & OIDC):** During initial onboarding, use **Reverse Proxy & Forwarded Headers** to choose **Direct access** (`127.0.0.1,::1`) or **Behind Reverse Proxy** (supports IPs, CIDRs, and named presets `loopback`, `uniquelocal`, `linklocal` — hop counts like `1` or `2` are rejected). Click **Use Detected Proxy Subnet** or **Test Proxy Setup** (`/api/setup/proxy-check`, locked with `403` once setup finishes) to verify peer trust, forwarded scheme/host, and a spoofed `X-Forwarded-For` canary probe. Admins can re-test any time under **Auth & OIDC** (`/api/admin/proxy-check`).
- **Environment lock & secret redaction:** Setting `OMNIBANNER_TRUSTED_PROXIES` overrides the database value at runtime. Non-admin/anonymous callers to `/api/brand` do not receive proxy-auth or trusted-proxy settings.
- **HTTPS & `Secure` cookies:** Session (`access_token`) and OIDC (`oidc_tx`) cookies automatically set the `Secure` attribute when the direct connection is HTTPS, when a trusted proxy sends `X-Forwarded-Proto: https`, **or** when `public_base_url` / `OMNIBANNER_PUBLIC_URL` starts with `https://`. If you configure an `https://` public URL, make sure you access OmniBanner over HTTPS (or terminate TLS in your proxy) so browsers send the `Secure` cookie back.
- **Safety notes:** Default trust is loopback only (`127.0.0.1,::1`); if your proxy reaches OmniBanner over a Docker bridge or LAN, configure its exact IP/CIDR or `uniquelocal`. Avoid `*` unless the app port is reachable exclusively through your proxy (e.g., bind `127.0.0.1:8000:8000` when the proxy runs on the same host).

### Forward-Auth proxy login (Authentik proxy provider, etc.)

Header-based login (`allow_proxy_auth`, **Auth & OIDC** tab) is **off by default**. When enabled,
the identity headers (default `X-authentik-username` / `X-authentik-groups`) are accepted only if the
direct TCP peer matches the active **Trusted Proxy IPs** list (`127.0.0.1,::1` by default). Existing
installs keep the list saved in their database — review it, and prefer the exact IP/CIDR of your auth
proxy over broad ranges. Make sure your proxy strips client-supplied copies of these headers and that
OmniBanner's port is not reachable except through that proxy.

---

## WordPress Quick Connect Onboarding

1. Download [omnibanner.zip](omnibanner.zip) directly from the repo or GitHub Releases (or click **Download WP Plugin (.zip)** inside your OmniBanner dashboard under **Sites & Onboarding**).
2. In WordPress, install and activate it via **Plugins -> Add New -> Upload Plugin**.
3. In your **OmniBanner** dashboard, open **Sites & Onboarding** and click **Create One-Time Onboarding Link** (optionally enter your WordPress URL to generate a direct setup deep link).
4. Paste the onboarding link into WordPress under **Settings -> OmniBanner -> Quick Connect via Onboarding Link** and click **Connect Site** (or click the deep link and confirm).
5. Branding, site ID, per-site site key, and per-site display controls sync automatically in one step.

### Full-Page Caching & Visitor Context

- Inline `OmniBannerConf` contains only cache-invariant site-wide settings (`api_url`, `domain`, `site_id`, `site_config`, `ajax_url`) — per-user `is_logged_in` and `user_roles` are **never** baked into cached HTML.
- When no audience or WordPress role targeting applies and no login signal is present, anonymous visitors fetch notices straight from `/api/public/banners` with **zero** WordPress AJAX requests.
- On WordPress login, a lightweight `omnibanner_logged_in=1` indicator cookie (`SameSite=Lax`, cleared on logout) is set. If that cookie (or an audience/role rule in `site_config` or `audience_aware: true` from `/api/public/banners`) is detected, `banner.js` queries an uncached same-origin AJAX endpoint (`omnibanner_visitor_context`, `Cache-Control: no-store, private`, `Vary: Cookie`) to resolve live auth and WordPress roles without ever leaking cached admin/member state to guests.

### Periodic WP-Cron Heartbeat

- Paired WordPress sites automatically schedule a 6-hour WP-Cron heartbeat (`omnibanner_scheduled_heartbeat` -> `POST /api/sites/heartbeat`) so active sites remain **Online** (within OmniBanner's 24-hour liveness window) and keep cached branding and per-site display settings in sync without manual dashboard visits.
- The scheduled cron event is automatically cleaned up when disconnecting a site, deactivating the plugin, or uninstalling it.

### Self-Hosted WordPress Auto-Updates

- Connected WordPress sites automatically check your OmniBanner server (`/api/public/plugin/manifest.json`) for plugin updates, verify package SHA-256 checksums (`/api/public/plugin/download`), display native **View version details** changelogs, and support WordPress's built-in **Enable auto-updates** toggle on **Plugins -> Installed Plugins**.
- Package downloads require HTTPS by default (define `OMNIBANNER_ALLOW_INSECURE_UPDATES` as `true` in `wp-config.php` only for local HTTP testing), and optionally verify detached Ed25519 signatures when `OMNIBANNER_UPDATE_PUBLIC_KEY` is configured.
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

---

## License

Copyright (C) 2026 Tyler Hatfield.

OmniBanner uses split licensing so the WordPress plugin stays fully compatible with the WordPress ecosystem:

- **Server (`service/`) & Docker image:** **GNU Affero General Public License v3.0 or later (`AGPL-3.0-or-later`)** — see [LICENSE](LICENSE).
- **WordPress plugin (`wp-plugin/`):** **GNU General Public License v3.0 or later (`GPL-3.0-or-later`)** — see [wp-plugin/LICENSE](wp-plugin/LICENSE).

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for third-party dependency licenses.

---

### How this project is built:
_I'm not a classically trained developer. I'm more of a project architect and manager. I work with several AI agents to build out code bases, fix bugs and maintain my projects. I take great care in their design, testing and hardening, though my lack of a traditional software background may show from time to time, so I appreciate all feedback! Everything I post in issues, PRs, emails or chat messages is written directly by me, never an agent._
