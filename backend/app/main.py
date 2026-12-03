from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1.ai import router as ai_router
from app.api.v1.saves import router as saves_router
from app.api.v1.search import router as search_router
from app.core.config import get_settings


def create_app() -> FastAPI:
    """Creates and configures the SAVEBOX FastAPI application."""
    settings = get_settings()
    app = FastAPI(
        title="SAVEBOX Backend API",
        version="0.4.0",
        description="Universal social media saved-content ingestion, AI enrichment, and semantic search service.",
    )
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_allow_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )
    app.include_router(saves_router)
    app.include_router(ai_router)
    app.include_router(search_router)

    @app.get("/health", tags=["health"])
    async def health() -> dict[str, str]:
        return {"status": "ok", "service": "savebox-backend"}

    return app


app = create_app()
