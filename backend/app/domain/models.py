from datetime import datetime
from enum import StrEnum
from typing import Any
import uuid
from pydantic import BaseModel, Field, field_validator


def _validate_optional_uuid(value: str | None) -> str | None:
    if value is None:
        return None
    stripped = value.strip()
    if not stripped:
        return None
    return str(uuid.UUID(stripped))


class SocialPlatform(StrEnum):
    """Supported SAVEBOX content source platforms."""

    INSTAGRAM = "instagram"
    YOUTUBE = "youtube"
    FACEBOOK = "facebook"
    THREADS = "threads"
    PINTEREST = "pinterest"
    X = "x"
    WEBSITE = "website"


class ExtractionStatus(StrEnum):
    """Outcome of compliant metadata extraction for a shared URL."""

    COMPLETE = "complete"
    PARTIAL = "partial"
    DUPLICATE = "duplicate"


class SearchMode(StrEnum):
    """Supported search modes across PostgreSQL FTS and pgvector."""

    KEYWORD = "keyword"
    SEMANTIC = "semantic"
    HYBRID = "hybrid"


class IngestSaveRequest(BaseModel):
    """Incoming payload from mobile share sheet or Quick Save sheet."""

    shared_text: str = Field(
        ...,
        min_length=1,
        max_length=4096,
        description="Raw shared URL or share-sheet text containing a URL.",
    )
    collection_id: str | None = Field(
        default=None,
        description="Optional collection UUID to attach the saved item to.",
    )
    user_notes: str | None = Field(
        default=None,
        max_length=4000,
        description="Optional user notes added during save.",
    )

    @field_validator("collection_id")
    @classmethod
    def _validate_collection_id(cls, value: str | None) -> str | None:
        return _validate_optional_uuid(value)


class ExtractedMetadata(BaseModel):
    """Normalized metadata extracted from oEmbed or public OpenGraph tags."""

    title: str
    description: str | None = None
    author_name: str | None = None
    author_handle: str | None = None
    thumbnail_url: str | None = None
    hashtags: list[str] = Field(default_factory=list)
    extraction_status: ExtractionStatus = ExtractionStatus.COMPLETE
    raw_metadata: dict[str, Any] = Field(default_factory=dict)


class SavedItemDTO(BaseModel):
    """Serializable representation matching public.saved_items."""

    id: str
    user_id: str
    source_url: str
    canonical_url: str
    canonical_url_hash: str
    platform: SocialPlatform
    title: str
    description: str | None = None
    author_name: str | None = None
    author_handle: str | None = None
    category: str | None = None
    ai_category: str | None = None
    hashtags: list[str] = Field(default_factory=list)
    user_notes: str | None = None
    ai_summary: str | None = None
    ai_status: str = "pending"
    edited_fields: dict[str, bool] = Field(default_factory=dict)
    thumbnail_url: str | None = None
    thumbnail_storage_path: str | None = None
    is_favorite: bool = False
    is_archived: bool = False
    saved_at: datetime
    updated_at: datetime | None = None


class IngestSaveResponse(BaseModel):
    """Response returned by POST /api/v1/saves/ingest."""

    item: SavedItemDTO
    is_duplicate: bool
    extraction_status: ExtractionStatus


class ThumbnailSignedUrlResponse(BaseModel):
    """Response containing a short-lived signed URL for a private thumbnail."""

    signed_url: str
    expires_in_seconds: int


class EnrichItemResponse(BaseModel):
    """Response returned by POST /api/v1/ai/enrich/{item_id}."""

    item: SavedItemDTO
    preserved_user_fields: list[str] = Field(default_factory=list)


class SearchRequest(BaseModel):
    """Request payload for POST /api/v1/search."""

    query: str = Field(..., min_length=1, max_length=500)
    mode: SearchMode = SearchMode.HYBRID
    platform: SocialPlatform | None = None
    category: str | None = None
    collection_id: str | None = None
    include_archived: bool = False
    limit: int = Field(default=20, ge=1, le=50)

    @field_validator("collection_id")
    @classmethod
    def _validate_collection_id(cls, value: str | None) -> str | None:
        return _validate_optional_uuid(value)


class SearchResultDTO(BaseModel):
    """Ranked search match returned by /api/v1/search."""

    item: SavedItemDTO
    mode: SearchMode
    score: float = 0.0
    matched_snippet: str | None = None


class SearchResponse(BaseModel):
    """Response returned by POST /api/v1/search."""

    results: list[SearchResultDTO]
    mode: SearchMode
