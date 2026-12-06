from datetime import datetime, timezone
import logging
import mimetypes
from typing import Any, NoReturn
from urllib.parse import urljoin
import uuid

import httpx

logger = logging.getLogger(__name__)


def _raise_upstream(operation: str, resp: httpx.Response) -> NoReturn:
    logger.warning(
        "Supabase upstream error during %s (status=%s)",
        operation,
        resp.status_code,
    )
    raise PersistenceUpstreamError(
        f"Supabase upstream error during {operation} (HTTP {resp.status_code})."
    )

from app.ai.enrichment_service import AiEnrichmentResult, apply_ai_enrichment_preserving_edits
from app.core.config import Settings
from app.core.security import AuthenticatedUser, UnsafeUrlError, validate_public_http_url
from app.domain.models import (
    ExtractedMetadata,
    ExtractionStatus,
    IngestSaveResponse,
    SavedItemDTO,
    SearchMode,
    SearchResultDTO,
    SocialPlatform,
    ThumbnailSignedUrlResponse,
)
from app.services.url_canonicalizer import CanonicalUrlResult

_ALLOWED_IMAGE_TYPES: dict[str, str] = {
    "image/jpeg": "jpg",
    "image/jpg": "jpg",
    "image/png": "png",
    "image/webp": "webp",
    "image/gif": "gif",
}


class PersistenceConfigurationError(RuntimeError):
    """Raised when Supabase backend credentials are missing."""


class PersistenceUpstreamError(RuntimeError):
    """Raised when Supabase PostgREST or Storage returns an unexpected error."""


def _parse_edited_fields(raw: Any) -> dict[str, bool]:
    if isinstance(raw, dict):
        return {str(k): bool(v) for k, v in raw.items() if bool(v)}
    if isinstance(raw, list):
        return {str(k): True for k in raw if str(k).strip()}
    return {}


def _row_to_dto(row: dict[str, Any]) -> SavedItemDTO:
    return SavedItemDTO(
        id=str(row["id"]),
        user_id=str(row["user_id"]),
        source_url=str(row["source_url"]),
        canonical_url=str(row["canonical_url"]),
        canonical_url_hash=str(row["canonical_url_hash"]),
        platform=SocialPlatform(str(row.get("platform") or "website")),
        title=str(row.get("title") or ""),
        description=row.get("description"),
        author_name=row.get("author_name"),
        author_handle=row.get("author_handle"),
        category=row.get("category"),
        ai_category=row.get("ai_category"),
        hashtags=[str(t) for t in (row.get("hashtags") or [])],
        user_notes=row.get("user_notes"),
        ai_summary=row.get("ai_summary"),
        ai_status=str(row.get("ai_status") or "pending"),
        edited_fields=_parse_edited_fields(row.get("edited_fields")),
        thumbnail_url=row.get("thumbnail_url"),
        thumbnail_storage_path=row.get("thumbnail_storage_path"),
        is_favorite=bool(row.get("is_favorite", False)),
        is_archived=bool(row.get("is_archived", False)),
        saved_at=row["saved_at"],
        updated_at=row.get("updated_at"),
    )


class SupabasePersistenceService:
    """Persists ingested saves, AI enrichments, searches, and thumbnails in Supabase."""

    def __init__(
        self,
        settings: Settings,
        http_client: httpx.AsyncClient | None = None,
    ) -> None:
        self._settings = settings
        self._injected_client = http_client

    def _base_url(self) -> str:
        url = self._settings.normalized_supabase_url
        if not url:
            raise PersistenceConfigurationError("SUPABASE_URL is not configured.")
        return url

    def _supabase_headers(
        self,
        user: AuthenticatedUser,
        *,
        use_user_jwt: bool = True,
    ) -> dict[str, str]:
        service_key = self._settings.supabase_service_role_key.strip()
        anon_key = self._settings.supabase_anon_key.strip()
        prefer_user_jwt = use_user_jwt and bool(user.access_token.strip())
        api_key = anon_key or service_key if prefer_user_jwt else (service_key or anon_key)
        if not api_key:
            raise PersistenceConfigurationError(
                "SUPABASE_SERVICE_ROLE_KEY or SUPABASE_ANON_KEY must be configured."
            )
        bearer = user.access_token if prefer_user_jwt else (service_key or user.access_token)
        return {
            "apikey": api_key,
            "Authorization": f"Bearer {bearer}",
        }

    async def find_duplicate(
        self,
        user: AuthenticatedUser,
        canonical_url_hash: str,
    ) -> SavedItemDTO | None:
        base = self._base_url()
        headers = self._supabase_headers(user, use_user_jwt=True)
        params = {
            "user_id": f"eq.{user.user_id}",
            "canonical_url_hash": f"eq.{canonical_url_hash}",
            "deleted_at": "is.null",
            "select": "*",
            "limit": "1",
        }
        async with self._client() as client:
            resp = await client.get(
                f"{base}/rest/v1/saved_items",
                headers=headers,
                params=params,
            )
        if resp.status_code >= 400:
            _raise_upstream("duplicate lookup", resp)
        rows = resp.json()
        if not rows:
            return None
        return _row_to_dto(rows[0])

    async def get_saved_item(
        self,
        user: AuthenticatedUser,
        item_id: str,
    ) -> SavedItemDTO | None:
        base = self._base_url()
        headers = self._supabase_headers(user, use_user_jwt=True)
        async with self._client() as client:
            resp = await client.get(
                f"{base}/rest/v1/saved_items",
                headers=headers,
                params={
                    "id": f"eq.{item_id}",
                    "user_id": f"eq.{user.user_id}",
                    "deleted_at": "is.null",
                    "select": "*",
                    "limit": "1",
                },
            )
        if resp.status_code >= 400:
            _raise_upstream("item lookup", resp)
        rows = resp.json()
        if not rows:
            return None
        return _row_to_dto(rows[0])

    async def persist_or_return_duplicate(
        self,
        user: AuthenticatedUser,
        canonical: CanonicalUrlResult,
        metadata: ExtractedMetadata,
        collection_id: str | None = None,
        user_notes: str | None = None,
        ai_enrichment: AiEnrichmentResult | None = None,
    ) -> IngestSaveResponse:
        existing = await self.find_duplicate(user, canonical.canonical_url_hash)
        if existing is not None:
            if collection_id:
                await self.attach_to_collection(user, existing.id, collection_id)
            return IngestSaveResponse(
                item=existing,
                is_duplicate=True,
                extraction_status=ExtractionStatus.DUPLICATE,
            )

        item_id = str(uuid.uuid4())
        storage_path: str | None = None
        if metadata.thumbnail_url:
            storage_path = await self._download_and_upload_thumbnail(
                user=user,
                item_id=item_id,
                thumbnail_url=metadata.thumbnail_url,
            )

        now_iso = datetime.now(timezone.utc).isoformat()
        edited_fields: dict[str, bool] = (
            {"user_notes": True} if user_notes and user_notes.strip() else {}
        )
        payload: dict[str, Any] = {
            "id": item_id,
            "user_id": user.user_id,
            "source_url": canonical.source_url,
            "canonical_url": canonical.canonical_url,
            "canonical_url_hash": canonical.canonical_url_hash,
            "platform": canonical.platform.value,
            "title": metadata.title,
            "description": metadata.description,
            "author_name": metadata.author_name,
            "author_handle": metadata.author_handle,
            "hashtags": metadata.hashtags,
            "user_notes": user_notes.strip() if user_notes and user_notes.strip() else None,
            "ai_status": "pending",
            "edited_fields": edited_fields,
            "thumbnail_url": metadata.thumbnail_url,
            "thumbnail_storage_path": storage_path,
            "metadata": metadata.raw_metadata,
            "saved_at": now_iso,
        }

        if ai_enrichment is not None:
            ai_patch, _ = apply_ai_enrichment_preserving_edits(
                existing_category=None,
                existing_hashtags=metadata.hashtags,
                edited_fields=edited_fields,
                enrichment=ai_enrichment,
            )
            payload.update(ai_patch)

        base = self._base_url()
        headers = {
            **self._supabase_headers(user),
            "Content-Type": "application/json",
            "Prefer": "return=representation",
        }
        async with self._client() as client:
            resp = await client.post(
                f"{base}/rest/v1/saved_items",
                headers=headers,
                json=payload,
            )

        if resp.status_code == 409:
            raced = await self.find_duplicate(user, canonical.canonical_url_hash)
            if raced is not None:
                if collection_id:
                    await self.attach_to_collection(user, raced.id, collection_id)
                return IngestSaveResponse(
                    item=raced,
                    is_duplicate=True,
                    extraction_status=ExtractionStatus.DUPLICATE,
                )

        if resp.status_code >= 400:
            _raise_upstream("saving item", resp)

        rows = resp.json()
        created_dto = _row_to_dto(rows[0] if isinstance(rows, list) else rows)
        if collection_id:
            await self.attach_to_collection(user, created_dto.id, collection_id)

        return IngestSaveResponse(
            item=created_dto,
            is_duplicate=False,
            extraction_status=metadata.extraction_status,
        )

    async def update_ai_enrichment(
        self,
        user: AuthenticatedUser,
        item_id: str,
        enrichment: AiEnrichmentResult,
    ) -> tuple[SavedItemDTO, list[str]] | None:
        """Applies AI metadata to [item_id] while preserving any user-edited fields."""
        current = await self.get_saved_item(user, item_id)
        if current is None:
            return None

        patch, preserved = apply_ai_enrichment_preserving_edits(
            existing_category=current.category,
            existing_hashtags=current.hashtags,
            edited_fields=current.edited_fields,
            enrichment=enrichment,
        )

        base = self._base_url()
        headers = {
            **self._supabase_headers(user),
            "Content-Type": "application/json",
            "Prefer": "return=representation",
        }
        async with self._client() as client:
            resp = await client.patch(
                f"{base}/rest/v1/saved_items",
                headers=headers,
                params={
                    "id": f"eq.{item_id}",
                    "user_id": f"eq.{user.user_id}",
                    "deleted_at": "is.null",
                },
                json=patch,
            )

        if resp.status_code >= 400:
            _raise_upstream("AI enrichment update", resp)

        rows = resp.json()
        if not rows:
            return None
        updated = _row_to_dto(rows[0] if isinstance(rows, list) else rows)
        return updated, preserved

    async def search_saved_items(
        self,
        *,
        user: AuthenticatedUser,
        query_text: str,
        mode: SearchMode,
        query_embedding: list[float] | None = None,
        platform: SocialPlatform | None = None,
        category: str | None = None,
        collection_id: str | None = None,
        include_archived: bool = False,
        limit: int = 20,
    ) -> list[SearchResultDTO]:
        """Executes keyword FTS, pgvector semantic, or hybrid search via Supabase."""
        base = self._base_url()
        headers = {
            **self._supabase_headers(user, use_user_jwt=True),
            "Content-Type": "application/json",
        }

        if mode == SearchMode.KEYWORD:
            params: dict[str, str] = {
                "user_id": f"eq.{user.user_id}",
                "deleted_at": "is.null",
                "search_vector": f"wfts(english).{query_text}",
                "order": "saved_at.desc",
                "limit": str(limit),
                "select": "*",
            }
            if not include_archived:
                params["is_archived"] = "eq.false"
            if platform is not None:
                params["platform"] = f"eq.{platform.value}"
            if category and category.strip():
                params["category"] = f"ilike.{category.strip()}"

            async with self._client() as client:
                resp = await client.get(
                    f"{base}/rest/v1/saved_items",
                    headers=headers,
                    params=params,
                )
            if resp.status_code >= 400:
                _raise_upstream("keyword search", resp)
            return [
                SearchResultDTO(
                    item=_row_to_dto(row),
                    mode=SearchMode.KEYWORD,
                    score=1.0,
                    matched_snippet=row.get("ai_summary") or row.get("description"),
                )
                for row in resp.json()
            ]

        vector_literal = (
            f"[{','.join(f'{v:.8f}' for v in query_embedding)}]"
            if query_embedding is not None
            else None
        )
        rpc_name = (
            "match_saved_items"
            if mode == SearchMode.SEMANTIC
            else "hybrid_search_saved_items"
        )
        rpc_payload: dict[str, Any] = {
            "query_embedding": vector_literal,
            "match_count": limit,
            "filter_platform": platform.value if platform is not None else None,
            "filter_category": category.strip() if category and category.strip() else None,
            "filter_collection_id": collection_id,
            "include_archived": include_archived,
        }
        if mode == SearchMode.HYBRID:
            rpc_payload["query_text"] = query_text

        async with self._client() as client:
            resp = await client.post(
                f"{base}/rest/v1/rpc/{rpc_name}",
                headers=headers,
                json=rpc_payload,
            )
        if resp.status_code >= 400:
            _raise_upstream(f"RPC {rpc_name}", resp)

        results: list[SearchResultDTO] = []
        for row in resp.json():
            score_val = float(row.get("similarity") or row.get("score") or 0.0)
            results.append(
                SearchResultDTO(
                    item=_row_to_dto(row),
                    mode=mode,
                    score=score_val,
                    matched_snippet=row.get("ai_summary") or row.get("description"),
                )
            )
        return results

    async def get_signed_thumbnail_url(
        self,
        user: AuthenticatedUser,
        item_id: str,
    ) -> ThumbnailSignedUrlResponse | None:
        base = self._base_url()
        headers = self._supabase_headers(user, use_user_jwt=True)
        async with self._client() as client:
            item_resp = await client.get(
                f"{base}/rest/v1/saved_items",
                headers=headers,
                params={
                    "id": f"eq.{item_id}",
                    "user_id": f"eq.{user.user_id}",
                    "deleted_at": "is.null",
                    "select": "id,thumbnail_storage_path",
                    "limit": "1",
                },
            )
            if item_resp.status_code >= 400:
                _raise_upstream("thumbnail item lookup", item_resp)
            rows = item_resp.json()
            if not rows:
                return None
            storage_path = rows[0].get("thumbnail_storage_path")
            if not storage_path:
                return None

            ttl = self._settings.thumbnail_signed_url_ttl_seconds
            sign_resp = await client.post(
                f"{base}/storage/v1/object/sign/thumbnails/{storage_path}",
                headers={**headers, "Content-Type": "application/json"},
                json={"expiresIn": ttl},
            )
        if sign_resp.status_code >= 400:
            _raise_upstream("thumbnail signing", sign_resp)
        signed_path = str(sign_resp.json().get("signedURL") or "")
        if not signed_path:
            return None
        full_url = (
            signed_path
            if signed_path.startswith("http")
            else f"{base}/storage/v1{signed_path}"
        )
        return ThumbnailSignedUrlResponse(
            signed_url=full_url,
            expires_in_seconds=ttl,
        )

    async def attach_to_collection(
        self,
        user: AuthenticatedUser,
        item_id: str,
        collection_id: str,
    ) -> None:
        base = self._base_url()
        auth_headers = self._supabase_headers(user, use_user_jwt=True)
        headers = {
            **auth_headers,
            "Content-Type": "application/json",
            "Prefer": "resolution=ignore-duplicates",
        }
        async with self._client() as client:
            # Defense in depth: verify caller owns the target collection before linking.
            col_check = await client.get(
                f"{base}/rest/v1/collections",
                headers=auth_headers,
                params={
                    "id": f"eq.{collection_id}",
                    "user_id": f"eq.{user.user_id}",
                    "select": "id",
                    "limit": "1",
                },
            )
            if col_check.status_code >= 400:
                _raise_upstream("collection ownership check", col_check)
            if not col_check.json():
                raise PersistenceUpstreamError("Target collection was not found for user.")

            resp = await client.post(
                f"{base}/rest/v1/collection_items",
                headers=headers,
                json={
                    "collection_id": collection_id,
                    "item_id": item_id,
                    "user_id": user.user_id,
                },
            )
        if resp.status_code >= 400:
            _raise_upstream("collection attach", resp)

    async def _download_and_upload_thumbnail(
        self,
        user: AuthenticatedUser,
        item_id: str,
        thumbnail_url: str,
    ) -> str | None:
        try:
            current_url = validate_public_http_url(thumbnail_url)
            async with self._client() as client:
                img_resp = await self._get_image_with_safe_redirects(client, current_url)
                if img_resp.status_code != 200:
                    return None
                raw_type = (img_resp.headers.get("content-type") or "").split(";")[0].strip().lower()
                ext = _ALLOWED_IMAGE_TYPES.get(raw_type)
                if ext is None:
                    guessed, _ = mimetypes.guess_type(current_url)
                    if guessed and guessed.lower() in _ALLOWED_IMAGE_TYPES:
                        raw_type = guessed.lower()
                        ext = _ALLOWED_IMAGE_TYPES[raw_type]
                if ext is None:
                    return None
                content = img_resp.content
                if not content or len(content) > self._settings.max_thumbnail_bytes:
                    return None

                object_path = f"{user.user_id}/{item_id}.{ext}"
                upload_headers = {
                    **self._supabase_headers(user),
                    "Content-Type": raw_type,
                    "x-upsert": "true",
                }
                upload_resp = await client.post(
                    f"{self._base_url()}/storage/v1/object/thumbnails/{object_path}",
                    headers=upload_headers,
                    content=content,
                )
                if upload_resp.status_code >= 400:
                    return None
                return object_path
        except (httpx.HTTPError, UnsafeUrlError):
            return None

    async def _get_image_with_safe_redirects(
        self,
        client: httpx.AsyncClient,
        url: str,
        max_redirects: int = 4,
    ) -> httpx.Response:
        current_url = validate_public_http_url(url)
        for _ in range(max_redirects + 1):
            resp = await client.get(current_url, follow_redirects=False)
            if resp.status_code in {301, 302, 303, 307, 308}:
                location = resp.headers.get("location")
                if not location:
                    return resp
                current_url = validate_public_http_url(urljoin(current_url, location))
                continue
            return resp
        raise httpx.TooManyRedirects("Exceeded maximum image redirects.")

    def _client(self) -> "_ClientContext":
        if self._injected_client is not None:
            return _ClientContext(self._injected_client, owns_client=False)
        return _ClientContext(
            httpx.AsyncClient(
                timeout=self._settings.http_timeout_seconds,
                follow_redirects=False,
                headers={"User-Agent": self._settings.app_user_agent},
            ),
            owns_client=True,
        )


class _ClientContext:
    def __init__(self, client: httpx.AsyncClient, owns_client: bool) -> None:
        self._client = client
        self._owns_client = owns_client

    async def __aenter__(self) -> httpx.AsyncClient:
        return self._client

    async def __aexit__(self, *_: object) -> None:
        if self._owns_client:
            await self._client.aclose()
