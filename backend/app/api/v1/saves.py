import uuid

from fastapi import APIRouter, Depends, HTTPException, status

from app.ai.enrichment_service import AiEnrichmentResult, AiEnrichmentService, AiProviderError
from app.core.config import Settings, get_settings
from app.core.rate_limit import enforce_ai_rate_limit, enforce_standard_rate_limit
from app.core.security import (
    AuthenticatedUser,
    UnsafeUrlError,
    get_current_user,
    validate_public_http_url,
)
from app.domain.models import (
    ExtractionStatus,
    IngestSaveRequest,
    IngestSaveResponse,
    ThumbnailSignedUrlResponse,
)
from app.services.metadata_extractor import CompliantMetadataExtractor
from app.services.supabase_persistence import (
    PersistenceConfigurationError,
    PersistenceUpstreamError,
    SupabasePersistenceService,
)
from app.services.url_canonicalizer import canonicalize_url

router = APIRouter(prefix="/api/v1/saves", tags=["saves"])


def get_metadata_extractor(
    settings: Settings = Depends(get_settings),
) -> CompliantMetadataExtractor:
    return CompliantMetadataExtractor(settings=settings)


def get_persistence_service(
    settings: Settings = Depends(get_settings),
) -> SupabasePersistenceService:
    return SupabasePersistenceService(settings=settings)


def get_ai_service(
    settings: Settings = Depends(get_settings),
) -> AiEnrichmentService:
    return AiEnrichmentService(settings=settings)


@router.post("/ingest", response_model=IngestSaveResponse)
async def ingest_save(
    request: IngestSaveRequest,
    user: AuthenticatedUser = Depends(get_current_user),
    _: None = Depends(enforce_ai_rate_limit),
    settings: Settings = Depends(get_settings),
    extractor: CompliantMetadataExtractor = Depends(get_metadata_extractor),
    persistence: SupabasePersistenceService = Depends(get_persistence_service),
    ai_service: AiEnrichmentService = Depends(get_ai_service),
) -> IngestSaveResponse:
    """Normalizes a shared URL, checks duplicates, extracts metadata, runs AI, and persists."""
    try:
        canonical = canonicalize_url(request.shared_text)
        validate_public_http_url(canonical.canonical_url)
    except (UnsafeUrlError, ValueError) as exc:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail=str(exc),
        ) from exc

    try:
        existing = await persistence.find_duplicate(user, canonical.canonical_url_hash)
        if existing is not None:
            if request.collection_id:
                await persistence.attach_to_collection(
                    user,
                    existing.id,
                    request.collection_id,
                )
            return IngestSaveResponse(
                item=existing,
                is_duplicate=True,
                extraction_status=ExtractionStatus.DUPLICATE,
            )

        extracted = await extractor.extract(canonical.canonical_url, canonical.platform)
        ai_result: AiEnrichmentResult | None = None
        if settings.enable_auto_ai_on_ingest:
            if ai_service.is_configured:
                try:
                    ai_result = await ai_service.enrich_content(
                        title=extracted.title,
                        platform=canonical.platform.value,
                        source_url=canonical.canonical_url,
                        description=extracted.description,
                        author_name=extracted.author_name,
                        existing_hashtags=extracted.hashtags,
                        user_notes=request.user_notes,
                    )
                except AiProviderError:
                    ai_result = AiEnrichmentResult(ai_status="failed")
            else:
                ai_result = AiEnrichmentResult(ai_status="skipped")

        return await persistence.persist_or_return_duplicate(
            user=user,
            canonical=canonical,
            metadata=extracted,
            collection_id=request.collection_id,
            user_notes=request.user_notes,
            ai_enrichment=ai_result,
        )
    except PersistenceConfigurationError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except PersistenceUpstreamError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc


@router.get("/{item_id}/thumbnail-url", response_model=ThumbnailSignedUrlResponse)
async def get_thumbnail_url(
    item_id: uuid.UUID,
    user: AuthenticatedUser = Depends(get_current_user),
    _: None = Depends(enforce_standard_rate_limit),
    persistence: SupabasePersistenceService = Depends(get_persistence_service),
) -> ThumbnailSignedUrlResponse:
    """Returns a short-lived signed URL for an item's private Storage thumbnail."""
    try:
        signed = await persistence.get_signed_thumbnail_url(user, str(item_id))
    except PersistenceConfigurationError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except PersistenceUpstreamError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    if signed is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Thumbnail not found for this saved item.",
        )
    return signed
