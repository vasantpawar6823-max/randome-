from fastapi import APIRouter, Depends, HTTPException, status

from app.ai.enrichment_service import (
    AiConfigurationError,
    AiEnrichmentService,
    AiProviderError,
)
from app.api.v1.saves import get_ai_service, get_persistence_service
from app.core.rate_limit import enforce_standard_rate_limit
from app.core.security import AuthenticatedUser, get_current_user
from app.domain.models import SearchMode, SearchRequest, SearchResponse
from app.services.supabase_persistence import (
    PersistenceConfigurationError,
    PersistenceUpstreamError,
    SupabasePersistenceService,
)

router = APIRouter(prefix="/api/v1/search", tags=["search"])


@router.post("", response_model=SearchResponse)
async def search_saved_items(
    request: SearchRequest,
    user: AuthenticatedUser = Depends(get_current_user),
    _: None = Depends(enforce_standard_rate_limit),
    ai_service: AiEnrichmentService = Depends(get_ai_service),
    persistence: SupabasePersistenceService = Depends(get_persistence_service),
) -> SearchResponse:
    """Executes keyword FTS, pgvector semantic, or hybrid search."""
    cleaned_query = request.query.strip()
    if not cleaned_query:
        return SearchResponse(results=[], mode=request.mode)

    query_embedding: list[float] | None = None
    if request.mode in {SearchMode.SEMANTIC, SearchMode.HYBRID}:
        try:
            query_embedding = await ai_service.embed_query(cleaned_query)
        except AiConfigurationError as exc:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail=str(exc),
            ) from exc
        except AiProviderError as exc:
            raise HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY,
                detail=str(exc),
            ) from exc

    try:
        results = await persistence.search_saved_items(
            user=user,
            query_text=cleaned_query,
            mode=request.mode,
            query_embedding=query_embedding,
            platform=request.platform,
            category=request.category,
            collection_id=request.collection_id,
            include_archived=request.include_archived,
            limit=request.limit,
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

    return SearchResponse(results=results, mode=request.mode)
