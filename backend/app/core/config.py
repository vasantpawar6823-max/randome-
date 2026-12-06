from functools import lru_cache
from typing import Literal
from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Runtime settings for the SAVEBOX FastAPI backend."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    app_env: Literal["development", "staging", "production"] = Field(
        default="development"
    )

    supabase_url: str = Field(default="")
    supabase_anon_key: str = Field(default="")
    supabase_service_role_key: str = Field(default="")
    supabase_jwt_secret: str = Field(default="")

    # Security & rate limiting
    rate_limit_enabled: bool = Field(default=True)
    rate_limit_requests_per_minute: int = Field(default=60, ge=1, le=5000)
    ai_rate_limit_requests_per_minute: int = Field(default=15, ge=1, le=1000)

    # Server-only AI configuration (never exposed to mobile clients)
    ai_provider: Literal["auto", "gemini", "openai"] = Field(default="auto")
    gemini_api_key: str = Field(default="")
    gemini_model: str = Field(default="gemini-2.5-flash")
    gemini_embedding_model: str = Field(default="gemini-embedding-001")
    openai_api_key: str = Field(default="")
    openai_model: str = Field(default="gpt-4o-mini")
    openai_embedding_model: str = Field(default="text-embedding-3-small")
    embedding_dimensions: int = Field(default=1536, ge=1536, le=1536)
    enable_auto_ai_on_ingest: bool = Field(default=True)
    ai_timeout_seconds: float = Field(default=20.0, ge=2.0, le=60.0)

    app_user_agent: str = Field(
        default="SAVEBOXBot/0.6 (+https://savebox.app; compliant-metadata-fetcher)"
    )
    http_timeout_seconds: float = Field(default=8.0, ge=1.0, le=30.0)
    max_html_bytes: int = Field(default=1_048_576, ge=10_000, le=5_242_880)
    max_thumbnail_bytes: int = Field(default=5_242_880, ge=100_000, le=5_242_880)
    thumbnail_signed_url_ttl_seconds: int = Field(default=3600, ge=60, le=86400)
    cors_allow_origins: list[str] = Field(default_factory=lambda: ["*"])

    def validate_production_readiness(self) -> list[str]:
        """Returns configuration issues blocking production readiness."""
        issues: list[str] = []
        if not self.normalized_supabase_url:
            issues.append("SUPABASE_URL is not configured.")
        if not self.supabase_anon_key.strip() and not self.supabase_jwt_secret.strip():
            issues.append("SUPABASE_ANON_KEY or SUPABASE_JWT_SECRET must be set.")
        if self.app_env == "production":
            if not self.supabase_anon_key.strip():
                issues.append("SUPABASE_ANON_KEY must be set in production for RLS persistence.")
            if any(origin.strip() == "*" for origin in self.cors_allow_origins):
                issues.append(
                    "CORS_ALLOW_ORIGINS must specify explicit origins (not '*') in production."
                )
        return issues

    @property
    def normalized_supabase_url(self) -> str:
        return self.supabase_url.rstrip("/")

    @property
    def supabase_jwks_url(self) -> str:
        if not self.normalized_supabase_url:
            return ""
        return f"{self.normalized_supabase_url}/auth/v1/.well-known/jwks.json"

    @property
    def resolved_ai_provider(self) -> Literal["gemini", "openai"] | None:
        if self.ai_provider == "gemini":
            return "gemini" if self.gemini_api_key.strip() else None
        if self.ai_provider == "openai":
            return "openai" if self.openai_api_key.strip() else None
        if self.gemini_api_key.strip():
            return "gemini"
        if self.openai_api_key.strip():
            return "openai"
        return None


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    """Returns a cached [Settings] instance loaded from environment / .env."""
    return Settings()
