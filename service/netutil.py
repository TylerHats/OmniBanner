"""Client-IP / reverse-proxy helpers.

Forwarded headers (``X-Forwarded-For``, ``X-Forwarded-Proto``, ``X-Forwarded-Host``) are
attacker-controlled unless they come from a reverse proxy we trust. OmniBanner therefore
looks at the *real TCP peer* (``request.client.host``; uvicorn is started with
``--no-proxy-headers`` so this value is never rewritten from request headers) and only
honours forwarded headers when that peer is listed in ``OMNIBANNER_TRUSTED_PROXIES``.

``OMNIBANNER_TRUSTED_PROXIES`` is a comma-separated list of IPs / CIDRs, e.g.
``172.18.0.0/16,10.0.0.5``. Default: ``127.0.0.1,::1`` (loopback only). Use ``*`` to trust
every peer (only safe if the app port is reachable exclusively through your proxy).
"""

from __future__ import annotations

import ipaddress
import os
from typing import Optional

from fastapi import Request

DEFAULT_TRUSTED_PROXIES = "127.0.0.1,::1"


def trusted_proxies_setting() -> str:
    raw = os.environ.get("OMNIBANNER_TRUSTED_PROXIES")
    if raw is None:
        return DEFAULT_TRUSTED_PROXIES
    return raw.strip()


def is_trusted_proxy_ip(client_host: Optional[str], trusted_csv: str) -> bool:
    """True when ``client_host`` matches an entry (IP, CIDR, or ``*``) of ``trusted_csv``."""
    if not client_host:
        return False
    entries = [e.strip() for e in (trusted_csv or "").split(",") if e.strip()]
    if "*" in entries:
        return True
    if client_host == "testclient":
        return ("testclient" in entries) or ("127.0.0.1" in entries)
    try:
        addr = ipaddress.ip_address(client_host)
    except ValueError:
        return client_host in entries
    for entry in entries:
        try:
            if addr in ipaddress.ip_network(entry, strict=False):
                return True
        except ValueError:
            if client_host == entry:
                return True
    return False


def peer_host(request: Request) -> str:
    return request.client.host if request.client else ""


def peer_is_trusted_proxy(request: Request) -> bool:
    """Is the direct TCP peer a proxy listed in OMNIBANNER_TRUSTED_PROXIES?"""
    return is_trusted_proxy_ip(peer_host(request), trusted_proxies_setting())


def forwarded_header(request: Request, name: str) -> str:
    """Return a forwarded header value only if the direct peer is a trusted proxy."""
    if not peer_is_trusted_proxy(request):
        return ""
    return request.headers.get(name, "")


def client_ip(request: Request) -> str:
    """Best-effort real client IP.

    Untrusted peer  -> the socket peer (forwarded headers ignored).
    Trusted peer    -> right-most ``X-Forwarded-For`` entry that is not itself a trusted proxy.
    """
    peer = peer_host(request)
    if not peer:
        return "unknown"
    trusted = trusted_proxies_setting()
    if not is_trusted_proxy_ip(peer, trusted):
        return peer
    xff = request.headers.get("x-forwarded-for", "")
    hops = [h.strip() for h in xff.split(",") if h.strip()]
    for hop in reversed(hops):
        if not is_trusted_proxy_ip(hop, trusted):
            return hop
    return hops[0] if hops else peer
