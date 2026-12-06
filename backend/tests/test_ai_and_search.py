from datetime import datetime, timedelta, timezone
import json
from typing import Any

from fastapi.testclient import TestClient
import httpx
import jwt
import pytest

from app.ai.enrichment_service import (
    AiEnrichmentResult,
    AiEnrichmentService,
    apply_ai_enrichment_preserving_edits,
)
from app.api.v1.saves import get_ai_service, get_metadata_extractor, get_persistence_service
from app.core.config import Settings, get_settings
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


def test_apply_ai_enrichment_preserves_user_edited_fields() -> None:
    enrichment = AiEnrichmentResult(
        ai_category="Technology",
        ai_summary="Concise AI summary of the video.",
        hashtags=["flutter", "dart", "ai"],
        embedding=[0.01] * 1536,
        ai_status="completed",
    )

    patch, preserved = apply_ai_enrichment_preserving_edits(
        existing_category="My Custom Folder",
        existing_hashtags=["mycustomtag"],
        edited_fields={"category": True, "hashtags": True, "title": True},
        enrichment=enrichment,
    )

    assert preserved == ["category", "hashtags"]
    assert patch["ai_category"] == "Technology"
    assert patch["ai_summary"] == "Concise AI summary of the video."
    assert patch["ai_status"] == "completed"
    assert "category" not in patch
    assert "hashtags" not in patch
    assert "title" not in patch
    assert "embedding" in patch


@pytest.mark.asyncio
async def test_gemini_enrichment_and_query_embedding() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if ":generateContent" in url:
            assert request.headers["x-goog-api-key"] == "gemini-secret"
            return httpx.Response(
                200,
                json={
                    "candidates": [
                        {
                            "content": {
                                "parts": [
                                    {
                                        "text": json.dumps(
                                            {
                                                "category": "Software Development",
                                                "summary": "Covers clean Flutter architecture patterns.",
                                                "hashtags": ["#Flutter", "Clean-Code", "dart"],
                                            }
                                        )
                                    }
                                ]
                            }
                        }
                    ]
                },
            )
        if ":embedContent" in url:
            body = json.loads(request.content.decode("utf-8"))
            assert body["output_dimensionality"] == 1536
            return httpx.Response(
                200,
                json={"embedding": {"values": [0.25] * 1536}},
            )
        return httpx.Response(404)

    settings = Settings(gemini_api_key="gemini-secret")
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        service = AiEnrichmentService(settings=settings, http_client=client)
        result = await service.enrich_content(
            title="Flutter Clean Architecture",
            platform="youtube",
            source_url="https://www.youtube.com/watch?v=123",
            existing_hashtags=["mobile"],
        )
        q_vec = await service.embed_query("clean architecture")

    assert result.ai_status == "completed"
    assert result.provider == "gemini"
    assert result.ai_category == "Software Development"
    assert result.ai_summary == "Covers clean Flutter architecture patterns."
    assert result.hashtags == ["mobile", "flutter", "cleancode", "dart"]
    assert result.embedding is not None and len(result.embedding) == 1536
    assert len(q_vec) == 1536


@pytest.mark.asyncio
async def test_openai_enrichment_and_unconfigured_skip() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/v1/chat/completions":
            return httpx.Response(
                200,
                json={
                    "choices": [
                        {
                            "message": {
                                "content": json.dumps(
                                    {
                                        "category": "Design & UI",
                                        "summary": "Material 3 layout tips.",
                                        "hashtags": ["material3", "ui"],
                                    }
                                )
                            }
                        }
                    ]
                },
            )
        if request.url.path == "/v1/embeddings":
            return httpx.Response(
                200,
                json={"data": [{"embedding": [0.5] * 1536}]},
            )
        return httpx.Response(404)

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        openai_service = AiEnrichmentService(
            settings=Settings(ai_provider="openai", openai_api_key="oa-secret"),
            http_client=client,
        )
        res = await openai_service.enrich_content(
            title="Material 3",
            platform="website",
            source_url="https://example.com",
        )
        assert res.ai_status == "completed"
        assert res.provider == "openai"

        skipped_service = AiEnrichmentService(settings=Settings(), http_client=client)
        skipped = await skipped_service.enrich_content(
            title="Material 3",
            platform="website",
            source_url="https://example.com",
        )
        assert skipped.ai_status == "skipped"


def test_ai_enrich_endpoint_preserves_user_edits_and_semantic_search_uses_user_jwt() -> None:
    row_state: dict[str, Any] = {
        "id": "11111111-1111-4111-8111-111111111111",
        "user_id": "user-uuid-1",
        "source_url": "https://example.com/post",
        "canonical_url": "https://example.com/post",
        "canonical_url_hash": "hash-1",
        "platform": "website",
        "title": "User Custom Title",
        "description": "Original description",
        "author_name": "Dash",
        "author_handle": None,
        "category": "User Chosen Category",
        "ai_category": None,
        "hashtags": ["user_tag"],
        "user_notes": "Keep this note",
        "ai_summary": None,
        "ai_status": "pending",
        "edited_fields": {"category": True, "title": True},
        "thumbnail_url": None,
        "thumbnail_storage_path": None,
        "is_favorite": False,
        "is_archived": False,
        "saved_at": "2026-12-03T00:00:00Z",
        "updated_at": "2026-12-03T00:00:00Z",
    }

    captured_search_auth: list[str] = []

    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if ":generateContent" in url:
            return httpx.Response(
                200,
                json={
                    "candidates": [
                        {
                            "content": {
                                "parts": [
                                    {
                                        "text": json.dumps(
                                            {
                                                "category": "AI Suggested Category",
                                                "summary": "AI generated summary.",
                                                "hashtags": ["ai_tag"],
                                            }
                                        )
                                    }
                                ]
                            }
                        }
                    ]
                },
            )
        if ":embedContent" in url:
            return httpx.Response(200, json={"embedding": {"values": [0.1] * 1536}})
        if url.startswith("https://test.supabase.co/rest/v1/saved_items"):
            if request.method == "GET":
                return httpx.Response(200, json=[row_state])
            if request.method == "PATCH":
                patch_body = json.loads(request.content.decode("utf-8"))
                row_state.update(patch_body)
                return httpx.Response(200, json=[row_state])
        if url.startswith("https://test.supabase.co/rest/v1/rpc/match_saved_items"):
            captured_search_auth.append(request.headers.get("Authorization", ""))
            return httpx.Response(
                200,
                json=[{**row_state, "similarity": 0.89}],
            )
        return httpx.Response(404)

    settings = Settings(
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        supabase_service_role_key="service-role-secret",
        supabase_jwt_secret=_JWT_SECRET,
        gemini_api_key="gemini-secret",
    )
    mock_http = httpx.AsyncClient(transport=httpx.MockTransport(handler))

    app = create_app()
    app.dependency_overrides[get_settings] = lambda: settings
    app.dependency_overrides[get_ai_service] = lambda: AiEnrichmentService(
        settings=settings,
        http_client=mock_http,
    )
    app.dependency_overrides[get_persistence_service] = lambda: SupabasePersistenceService(
        settings=settings,
        http_client=mock_http,
    )
    app.dependency_overrides[get_metadata_extractor] = lambda: CompliantMetadataExtractor(
        settings=settings,
        http_client=mock_http,
    )

    user_token = _make_token("user-uuid-1")
    client = TestClient(app)
    headers = {"Authorization": f"Bearer {user_token}"}

    enrich_resp = client.post(
        "/api/v1/ai/enrich/11111111-1111-4111-8111-111111111111",
        headers=headers,
    )
    assert enrich_resp.status_code == 200
    body = enrich_resp.json()
    assert body["preserved_user_fields"] == ["category"]
    assert body["item"]["category"] == "User Chosen Category"
    assert body["item"]["ai_category"] == "AI Suggested Category"
    assert body["item"]["ai_summary"] == "AI generated summary."
    assert body["item"]["hashtags"] == ["user_tag", "ai_tag"]
    assert body["item"]["title"] == "User Custom Title"

    search_resp = client.post(
        "/api/v1/search",
        headers=headers,
        json={"query": "saved post topic", "mode": "semantic", "limit": 10},
    )
    assert search_resp.status_code == 200
    search_data = search_resp.json()
    assert search_data["mode"] == "semantic"
    assert len(search_data["results"]) == 1
    assert search_data["results"][0]["score"] == pytest.approx(0.89)
    # Confirm RPC executed with caller's JWT (RLS enforced), never service_role!
    assert captured_search_auth == [f"Bearer {user_token}"]


def test_semantic_search_returns_503_when_ai_unconfigured() -> None:
    settings = Settings(
        supabase_url="https://test.supabase.co",
        supabase_anon_key="sb_publishable_test",
        supabase_jwt_secret=_JWT_SECRET,
    )
    app = create_app()
    app.dependency_overrides[get_settings] = lambda: settings
    client = TestClient(app)

    resp = client.post(
        "/api/v1/search",
        headers={"Authorization": f"Bearer {_make_token()}"},
        json={"query": "flutter architecture", "mode": "semantic"},
    )
    assert resp.status_code == 503
