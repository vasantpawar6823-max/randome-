import uuid

from fastapi import APIRouter, Depends, HTTPException, status

from app.ai.enrichment_service import AiEnrichmentService, AiProviderError
from app.api.v1.saves import get_ai_service, get_persistence_service
from app.core.rate_limit import enforce_ai_rate_limit
from app.core.security import AuthenticatedUser, get_current_user
from app.domain.models import EnrichItemResponse
from app.services.supabase_persistence import (
    PersistenceConfigurationError,
    PersistenceUpstreamError,
    SupabasePersistenceService,
)

router = APIRouter(prefix="/api/v1/ai", tags=["ai"])


@router.post("/enrich/{item_id}", response_model=EnrichItemResponse)
async def enrich_saved_item(
    item_id: uuid.UUID,
    user: AuthenticatedUser = Depends(get_current_user),
    _: None = Depends(enforce_ai_rate_limit),
    ai_service: AiEnrichmentService = Depends(get_ai_service),
    persistence: SupabasePersistenceService = Depends(get_persistence_service),
) -> EnrichItemResponse:
    """Generates AI category, summary, hashtags, and embedding for an item.

    Strictly preserves any user-edited metadata listed in `edited_fields`.
    """
    if not ai_service.is_configured:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="AI enrichment is not configured. Set GEMINI_API_KEY or OPENAI_API_KEY on the server.",
        )

    try:
        item = await persistence.get_saved_item(user, str(item_id))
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

    if item is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Saved item not found.",
        )

    try:
        enrichment = await ai_service.enrich_content(
            title=item.title,
            platform=item.platform.value,
            source_url=item.canonical_url,
            description=item.description,
            author_name=item.author_name,
            existing_hashtags=item.hashtags,
            user_notes=item.user_notes,
        )
    except AiProviderError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail=str(exc),
        ) from exc

    try:
        updated = await persistence.update_ai_enrichment(user, str(item_id), enrichment)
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

    if updated is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Saved item not found.",
        )

    updated_item, preserved = updated
    return EnrichItemResponse(
        item=updated_item,
        preserved_user_fields=preserved,
    )
