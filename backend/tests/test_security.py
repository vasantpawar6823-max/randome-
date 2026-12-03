from datetime import datetime, timedelta, timezone
import socket

from fastapi import HTTPException
import jwt
import pytest

from app.core.config import Settings
from app.core.security import UnsafeUrlError, decode_supabase_jwt, validate_public_http_url


@pytest.mark.parametrize(
    "bad_url",
    [
        "ftp://example.com/file",
        "file:///etc/passwd",
        "http://localhost:8000/secret",
        "https://127.0.0.1/admin",
        "http://169.254.169.254/latest/meta-data/",
        "http://10.0.0.1/internal",
        "https://user:pass@example.com/",
        "https://db.internal/query",
    ],
)
def test_validate_public_http_url_blocks_unsafe_targets(bad_url: str) -> None:
    with pytest.raises(UnsafeUrlError):
        validate_public_http_url(bad_url)


def test_validate_public_http_url_blocks_dns_resolving_to_private_ip() -> None:
    def fake_resolver(*_: object, **__: object):
        return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("192.168.1.50", 0))]

    with pytest.raises(UnsafeUrlError, match="non-public IP"):
        validate_public_http_url("https://rebind.example.com", resolver=fake_resolver)


def test_validate_public_http_url_allows_public_ip() -> None:
    def fake_resolver(*_: object, **__: object):
        return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("93.184.216.34", 0))]

    assert (
        validate_public_http_url("https://example.com/article", resolver=fake_resolver)
        == "https://example.com/article"
    )


def test_decode_supabase_jwt_hs256_valid_and_expired() -> None:
    secret = "test-super-secret-jwt-key-with-at-least-32-bytes"
    settings = Settings(supabase_jwt_secret=secret)

    now = datetime.now(timezone.utc)
    valid_token = jwt.encode(
        {"sub": "user-123", "email": "u@example.com", "exp": now + timedelta(minutes=5)},
        secret,
        algorithm="HS256",
    )
    claims = decode_supabase_jwt(valid_token, settings)
    assert claims["sub"] == "user-123"

    expired_token = jwt.encode(
        {"sub": "user-123", "exp": now - timedelta(minutes=5)},
        secret,
        algorithm="HS256",
    )
    with pytest.raises(HTTPException) as exc_info:
        decode_supabase_jwt(expired_token, settings)
    assert exc_info.value.status_code == 401
