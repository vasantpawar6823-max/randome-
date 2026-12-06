from fastapi import Depends, FastAPI, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.v1.ai import router as ai_router
from app.api.v1.saves import router as saves_router
from app.api.v1.search import router as search_router
from app.core.config import Settings, get_settings
from app.core.rate_limit import SlidingWindowRateLimiter


def create_app() -> FastAPI:
    """Creates and configures the SAVEBOX FastAPI application."""
    settings = get_settings()
    app = FastAPI(
        title="SAVEBOX Backend API",
        version="0.6.0",
        description="Universal social media saved-content ingestion, AI enrichment, and semantic search service.",
    )
    app.state.rate_limiter = SlidingWindowRateLimiter()
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_allow_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type"],
    )

    @app.middleware("http")
    async def add_security_headers(request: Request, call_next: object) -> Response:
        response: Response = await call_next(request)  # type: ignore[misc]
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("X-Frame-Options", "DENY")
        response.headers.setdefault("Referrer-Policy", "no-referrer")
        if request.url.path.startswith("/api/"):
            response.headers.setdefault("Cache-Control", "no-store")
        return response

    app.include_router(saves_router)
    app.include_router(ai_router)
    app.include_router(search_router)

    @app.get("/health", tags=["health"])
    async def health() -> dict[str, str]:
        return {"status": "ok", "service": "savebox-backend"}

    @app.get("/ready", tags=["health"])
    async def ready(
        current_settings: Settings = Depends(get_settings),
    ) -> JSONResponse:
        issues = current_settings.validate_production_readiness()
        if issues:
            return JSONResponse(
                status_code=503,
                content={
                    "status": "not_ready",
                    "env": current_settings.app_env,
                    "issue_count": len(issues),
                    "issues": issues,
                },
            )
        return JSONResponse(
            status_code=200,
            content={
                "status": "ready",
                "env": current_settings.app_env,
                "ai_configured": current_settings.resolved_ai_provider is not None,
            },
        )

    return app


app = create_app()
