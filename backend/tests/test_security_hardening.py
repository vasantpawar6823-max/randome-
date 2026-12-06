from datetime import datetime, timedelta, timezone
import json
import uuid

from fastapi.testclient import TestClient
import httpx
import jwt

from app.api.v1.saves import get_metadata_extractor, get_persistence_service
from app.core.config import Settings, get_settings
from app.main import create_app
from app.services.metadata_extractor import CompliantMetadataExtractor
from app.services.supabase_persistence import SupabasePersistenceService

_JWT_SECRET = "test-savebox-secret-at-least-32-chars-long"


def _make_token(user_id: str) -> str:
    return jwt.encode(
        {
            "sub": user_id,
            "email": f"{user_id}@savebox.app",
            "exp": datetime.now(timezone.utc) + timedelta(minutes=10),
        },
        _JWT_SECRET,
        algorithm="HS256",
    )


def test_security_headers_and_readiness_endpoint() -> None:
    prod_wildcard_settings = Settings(
        app_env="production",
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        cors_allow_origins=["*"],
    )
    app = create_app()
    app.dependency_overrides[get_settings] = lambda: prod_wildcard_settings
    client = TestClient(app)

    not_ready = client.get("/ready")
    assert not_ready.status_code == 503
    assert not_ready.headers["X-Content-Type-Options"] == "nosniff"
    assert not_ready.headers["X-Frame-Options"] == "DENY"
    assert not_ready.headers["Referrer-Policy"] == "no-referrer"
    assert any("CORS_ALLOW_ORIGINS" in issue for issue in not_ready.json()["issues"])

    prod_ready_settings = Settings(
        app_env="production",
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        cors_allow_origins=["https://app.savebox.app"],
    )
    app.dependency_overrides[get_settings] = lambda: prod_ready_settings
    ready = client.get("/ready")
    assert ready.status_code == 200
    assert ready.json()["status"] == "ready"
    assert ready.json()["env"] == "production"


def test_uuid_validation_rejects_malformed_ids_before_postgrest() -> None:
    settings = Settings(
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        supabase_jwt_secret=_JWT_SECRET,
    )
    app = create_app()
    app.dependency_overrides[get_settings] = lambda: settings
    client = TestClient(app)
    headers = {"Authorization": f"Bearer {_make_token('user-uuid-1')}"}

    bad_sign = client.get("/api/v1/saves/not-a-uuid/thumbnail-url", headers=headers)
    assert bad_sign.status_code == 422
    assert bad_sign.headers.get("Cache-Control") == "no-store"

    bad_enrich = client.post("/api/v1/ai/enrich/item-1;drop", headers=headers)
    assert bad_enrich.status_code == 422

    bad_ingest = client.post(
        "/api/v1/saves/ingest",
        headers=headers,
        json={"shared_text": "https://example.com", "collection_id": "bad-uuid"},
    )
    assert bad_ingest.status_code == 422

    bad_search = client.post(
        "/api/v1/search",
        headers=headers,
        json={"query": "flutter", "mode": "keyword", "collection_id": "invalid"},
    )
    assert bad_search.status_code == 422


def test_rate_limiter_enforces_per_user_quotas() -> None:
    settings = Settings(
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        supabase_jwt_secret=_JWT_SECRET,
        ai_rate_limit_requests_per_minute=2,
        rate_limit_requests_per_minute=2,
    )
    app = create_app()
    app.dependency_overrides[get_settings] = lambda: settings
    client = TestClient(app)

    headers_u1 = {"Authorization": f"Bearer {_make_token('rate-user-1')}"}
    headers_u2 = {"Authorization": f"Bearer {_make_token('rate-user-2')}"}

    # First two requests succeed/fail validation cleanly (limiter runs before body parse? No, after auth/body)
    for _ in range(2):
        resp = client.post(
            "/api/v1/saves/ingest",
            headers=headers_u1,
            json={"shared_text": "http://127.0.0.1/blocked"},
        )
        assert resp.status_code == 422

    # 3rd request from user 1 triggers 429
    throttled = client.post(
        "/api/v1/saves/ingest",
        headers=headers_u1,
        json={"shared_text": "http://127.0.0.1/blocked"},
    )
    assert throttled.status_code == 429
    assert int(throttled.headers["Retry-After"]) >= 1

    # Separate user 2 quota remains unaffected
    other_user = client.post(
        "/api/v1/saves/ingest",
        headers=headers_u2,
        json={"shared_text": "http://127.0.0.1/blocked"},
    )
    assert other_user.status_code == 422


def test_attach_collection_verifies_ownership_and_sanitizes_upstream_errors(
    monkeypatch,
) -> None:
    monkeypatch.setattr("app.api.v1.saves.validate_public_http_url", lambda url, **_: url)
    monkeypatch.setattr(
        "app.services.metadata_extractor.validate_public_http_url", lambda url, **_: url
    )

    foreign_col_id = str(uuid.uuid4())
    captured_auth_headers: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if request.url.host == "example.com":
            return httpx.Response(
                200,
                headers={"content-type": "text/html"},
                text="<html><head><title>Safe Page</title></head></html>",
            )
        if url.startswith("https://test.supabase.co/rest/v1/saved_items"):
            captured_auth_headers.append(request.headers.get("Authorization", ""))
            if request.method == "GET":
                return httpx.Response(200, json=[])
            if request.method == "POST":
                body = json.loads(request.content.decode("utf-8"))
                return httpx.Response(
                    201,
                    json=[{**body, "created_at": body["saved_at"], "updated_at": body["saved_at"]}],
                )
        if url.startswith("https://test.supabase.co/rest/v1/collections"):
            captured_auth_headers.append(request.headers.get("Authorization", ""))
            # Simulate target collection NOT owned by caller (RLS/filter returns [])
            return httpx.Response(200, json=[])
        return httpx.Response(
            500,
            text="FATAL: internal postgres stacktrace password=secret",
        )

    settings = Settings(
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        supabase_service_role_key="top-secret-service-role",
        supabase_jwt_secret=_JWT_SECRET,
    )
    mock_http = httpx.AsyncClient(transport=httpx.MockTransport(handler))
    user_token = _make_token("user-uuid-1")

    app = create_app()
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_metadata_extractor] = lambda: CompliantMetadataExtractor(
        settings=settings,
        http_client=mock_http,
    )
    app.dependency_overrides[get_persistence_service] = lambda: SupabasePersistenceService(
        settings=settings,
        http_client=mock_http,
    )

    client = TestClient(app)
    resp = client.post(
        "/api/v1/saves/ingest",
        headers={"Authorization": f"Bearer {user_token}"},
        json={
            "shared_text": "https://example.com/post",
            "collection_id": foreign_col_id,
        },
    )
    assert resp.status_code == 502
    assert "top-secret-service-role" not in resp.text
    assert all(auth == f"Bearer {user_token}" for auth in captured_auth_headers)
