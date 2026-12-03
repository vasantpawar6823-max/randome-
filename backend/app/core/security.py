from dataclasses import dataclass
from functools import lru_cache
import ipaddress
import socket
from typing import Any, Callable
from urllib.parse import urlparse

from fastapi import Depends, Header, HTTPException, status
import jwt

from app.core.config import Settings, get_settings

_BLOCKED_HOSTNAMES = frozenset(
    {
        "localhost",
        "localhost.localdomain",
        "metadata.google.internal",
        "metadata",
    }
)


class UnsafeUrlError(ValueError):
    """Raised when a URL fails scheme, hostname, or SSRF IP validation."""


@dataclass(frozen=True, slots=True)
class AuthenticatedUser:
    """Verified Supabase user identity extracted from a Bearer JWT."""

    user_id: str
    email: str | None
    access_token: str


def _is_public_ip(ip: ipaddress.IPv4Address | ipaddress.IPv6Address) -> bool:
    return (
        ip.is_global
        and not ip.is_private
        and not ip.is_loopback
        and not ip.is_link_local
        and not ip.is_multicast
        and not ip.is_reserved
        and not ip.is_unspecified
    )


def validate_public_http_url(
    raw_url: str,
    resolver: Callable[..., list[Any]] = socket.getaddrinfo,
) -> str:
    """Validates that [raw_url] is an HTTP(S) URL resolving strictly to public IPs."""
    parsed = urlparse(raw_url.strip())
    scheme = parsed.scheme.lower()
    if scheme not in {"http", "https"}:
        raise UnsafeUrlError("Only http and https URLs are supported.")
    if parsed.username or parsed.password:
        raise UnsafeUrlError("URLs containing embedded credentials are not allowed.")

    host = (parsed.hostname or "").strip().lower().rstrip(".")
    if not host:
        raise UnsafeUrlError("URL must include a valid hostname.")
    if (
        host in _BLOCKED_HOSTNAMES
        or host.endswith(".localhost")
        or host.endswith(".local")
        or host.endswith(".internal")
    ):
        raise UnsafeUrlError("Local or internal hostnames are not permitted.")

    try:
        ip_literal = ipaddress.ip_address(host)
    except ValueError:
        ip_literal = None

    if ip_literal is not None:
        if not _is_public_ip(ip_literal):
            raise UnsafeUrlError("Private or non-routable IP addresses are not permitted.")
        return raw_url.strip()

    try:
        records = resolver(host, None, type=socket.SOCK_STREAM)
    except OSError as exc:
        raise UnsafeUrlError(f"Could not resolve hostname '{host}'.") from exc

    if not records:
        raise UnsafeUrlError(f"Hostname '{host}' returned no DNS addresses.")

    for record in records:
        sockaddr = record[4]
        if not sockaddr:
            continue
        resolved_ip_raw = sockaddr[0].split("%")[0]
        resolved_ip = ipaddress.ip_address(resolved_ip_raw)
        if not _is_public_ip(resolved_ip):
            raise UnsafeUrlError(
                f"Hostname '{host}' resolved to a non-public IP address."
            )

    return raw_url.strip()


@lru_cache(maxsize=4)
def _get_jwk_client(jwks_url: str) -> jwt.PyJWKClient:
    return jwt.PyJWKClient(jwks_url, cache_keys=True)


def decode_supabase_jwt(token: str, settings: Settings) -> dict[str, Any]:
    """Verifies a Supabase access token via configured JWT secret or project JWKS."""
    if not token.strip():
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing bearer token.",
        )

    try:
        header = jwt.get_unverified_header(token)
    except jwt.PyJWTError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Malformed authentication token.",
        ) from exc

    alg = str(header.get("alg") or "")

    try:
        if alg.startswith("HS") and settings.supabase_jwt_secret:
            return jwt.decode(
                token,
                settings.supabase_jwt_secret,
                algorithms=[alg],
                options={"verify_aud": False},
            )

        if settings.supabase_jwks_url:
            signing_key = _get_jwk_client(settings.supabase_jwks_url).get_signing_key_from_jwt(
                token
            )
            return jwt.decode(
                token,
                signing_key.key,
                algorithms=["RS256", "ES256"],
                options={"verify_aud": False},
            )
    except jwt.PyJWTError as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired authentication token.",
        ) from exc

    raise HTTPException(
        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
        detail="Supabase JWT verification is not configured on the server.",
    )


async def get_current_user(
    authorization: str | None = Header(default=None),
    settings: Settings = Depends(get_settings),
) -> AuthenticatedUser:
    """FastAPI dependency authenticating the caller via Supabase Bearer JWT."""
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authorization header with Bearer token is required.",
        )

    token = authorization[7:].strip()
    claims = decode_supabase_jwt(token, settings)
    user_id = str(claims.get("sub") or "").strip()
    if not user_id:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token is missing subject claim.",
        )

    email = claims.get("email")
    return AuthenticatedUser(
        user_id=user_id,
        email=str(email) if email is not None else None,
        access_token=token,
    )
