from datetime import datetime, timedelta, timezone
import json
from typing import Any

from fastapi.testclient import TestClient
import httpx
import jwt
import pytest

from app.api.v1.saves import get_metadata_extractor, get_persistence_service
from app.core.config import Settings, get_settings
from app.core.security import validate_public_http_url
from app.main import create_app
from app.services.metadata_extractor import CompliantMetadataExtractor
from app.services.supabase_persistence import SupabasePersistenceService

_JWT_SECRET = "test-savebox-secret-at-least-32-chars-long"


def _make_token(user_id: str = "user-uuid-1") -> str:
    return jwt.encode(
        {
            "sub": user_id,
            "email": "user@savebox.app",
            "exp": datetime.now(timezone.utc) + timedelta(minutes=10),
        },
        _JWT_SECRET,
        algorithm="HS256",
    )


def test_health_endpoint() -> None:
    client = TestClient(create_app())
    resp = client.get("/health")
    assert resp.status_code == 200
    assert resp.json()["status"] == "ok"


def test_ingest_requires_authentication() -> None:
    client = TestClient(create_app())
    resp = client.post("/api/v1/saves/ingest", json={"shared_text": "https://example.com"})
    assert resp.status_code == 401


def test_ingest_rejects_ssrf_url() -> None:
    settings = Settings(supabase_jwt_secret=_JWT_SECRET)
    app = create_app()
    app.dependency_overrides[get_settings] = lambda: settings
    client = TestClient(app)

    resp = client.post(
        "/api/v1/saves/ingest",
        headers={"Authorization": f"Bearer {_make_token()}"},
        json={"shared_text": "http://127.0.0.1:8080/internal"},
    )
    assert resp.status_code == 422


def test_ingest_persists_new_item_with_thumbnail_and_preserves_duplicates(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        "app.api.v1.saves.validate_public_http_url",
        lambda url, **_: url,
    )
    monkeypatch.setattr(
        "app.services.metadata_extractor.validate_public_http_url",
        lambda url, **_: url,
    )
    monkeypatch.setattr(
        "app.services.supabase_persistence.validate_public_http_url",
        lambda url, **_: url,
    )

    stored_rows: list[dict[str, Any]] = []
    uploaded_objects: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        url_str = str(request.url)

        if request.url.host == "example.com" and request.url.path == "/article":
            return httpx.Response(
                200,
                headers={"content-type": "text/html"},
                text="""
                <html><head>
                  <meta property="og:title" content="Deep Dive #Backend" />
                  <meta property="og:image" content="https://cdn.example.com/thumb.png" />
                </head></html>
                """,
            )
        if request.url.host == "cdn.example.com" and request.url.path == "/thumb.png":
            return httpx.Response(
                200,
                headers={"content-type": "image/png"},
                content=b"\x89PNG\r\n\x1a\nfake",
            )
        if url_str.startswith("https://test.supabase.co/rest/v1/saved_items"):
            if request.method == "GET":
                target_hash = request.url.params.get("canonical_url_hash", "")
                target_id = request.url.params.get("id", "")
                if target_hash:
                    hash_val = target_hash.removeprefix("eq.")
                    matches = [r for r in stored_rows if r["canonical_url_hash"] == hash_val]
                elif target_id:
                    id_val = target_id.removeprefix("eq.")
                    matches = [r for r in stored_rows if r["id"] == id_val]
                else:
                    matches = stored_rows
                return httpx.Response(200, json=matches)
            if request.method == "POST":
                body = json.loads(request.content.decode("utf-8"))
                row = {
                    **body,
                    "created_at": body["saved_at"],
                    "updated_at": body["saved_at"],
                }
                stored_rows.append(row)
                return httpx.Response(201, json=[row])
        if url_str.startswith("https://test.supabase.co/storage/v1/object/thumbnails/"):
            uploaded_objects.append(request.url.path)
            return httpx.Response(200, json={"Key": request.url.path})
        if url_str.startswith("https://test.supabase.co/storage/v1/object/sign/thumbnails/"):
            return httpx.Response(200, json={"signedURL": "/object/sign/thumbnails/ok?token=abc"})
        return httpx.Response(404)

    settings = Settings(
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        supabase_jwt_secret=_JWT_SECRET,
    )
    mock_http = httpx.AsyncClient(transport=httpx.MockTransport(handler))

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
    headers = {"Authorization": f"Bearer {_make_token('user-uuid-1')}"}

    # 1. First save creates item and uploads thumbnail
    first_resp = client.post(
        "/api/v1/saves/ingest",
        headers=headers,
        json={"shared_text": "Read this https://example.com/article?utm_source=x"},
    )
    assert first_resp.status_code == 200
    first_data = first_resp.json()
    assert first_data["is_duplicate"] is False
    assert first_data["extraction_status"] == "complete"
    assert first_data["item"]["title"] == "Deep Dive #Backend"
    assert first_data["item"]["hashtags"] == ["backend"]
    assert first_data["item"]["thumbnail_storage_path"].startswith("user-uuid-1/")
    assert len(uploaded_objects) == 1

    # Simulate user editing the title locally/remotely before a duplicate share arrives
    stored_rows[0]["title"] = "My Custom Edited Title"
    stored_rows[0]["edited_fields"] = {"title": True}

    # 2. Duplicate URL save returns existing record without overwriting user edit
    dup_resp = client.post(
        "/api/v1/saves/ingest",
        headers=headers,
        json={"shared_text": "https://example.com/article?fbclid=999"},
    )
    assert dup_resp.status_code == 200
    dup_data = dup_resp.json()
    assert dup_data["is_duplicate"] is True
    assert dup_data["extraction_status"] == "duplicate"
    assert dup_data["item"]["id"] == first_data["item"]["id"]
    assert dup_data["item"]["title"] == "My Custom Edited Title"
    assert dup_data["item"]["edited_fields"] == {"title": True}

    # 3. Signed thumbnail endpoint returns URL
    sign_resp = client.get(
        f"/api/v1/saves/{first_data['item']['id']}/thumbnail-url",
        headers=headers,
    )
    assert sign_resp.status_code == 200
    assert "signed_url" in sign_resp.json()
