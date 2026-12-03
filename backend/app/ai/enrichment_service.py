from dataclasses import dataclass, field
import json
import re
from typing import Any

import httpx

from app.core.config import Settings

_TAG_SANITIZE_RE = re.compile(r"[^a-z0-9_]+")

_DEFAULT_CATEGORIES = (
    "Technology",
    "Software Development",
    "Design & UI",
    "Business & Finance",
    "Productivity",
    "Science & Education",
    "Health & Fitness",
    "Food & Cooking",
    "Travel",
    "Entertainment",
    "News & Culture",
    "Lifestyle",
)


class AiConfigurationError(RuntimeError):
    """Raised when AI inference is requested without a configured API key."""


class AiProviderError(RuntimeError):
    """Raised when the upstream Gemini or OpenAI API fails."""


@dataclass(frozen=True, slots=True)
class AiEnrichmentResult:
    """Structured AI classification, summary, hashtags, and 1536-dim embedding."""

    ai_category: str | None = None
    ai_summary: str | None = None
    hashtags: list[str] = field(default_factory=list)
    embedding: list[float] | None = None
    ai_status: str = "completed"
    provider: str | None = None


def normalize_hashtags(raw_tags: list[str], existing_tags: list[str] | None = None) -> list[str]:
    """Normalizes and merges unique lowercase hashtags preserving order."""
    seen: set[str] = set()
    merged: list[str] = []
    for candidate in [*(existing_tags or []), *raw_tags]:
        cleaned = _TAG_SANITIZE_RE.sub("", candidate.strip().lstrip("#").lower())
        if len(cleaned) < 2 or len(cleaned) > 40 or cleaned in seen:
            continue
        seen.add(cleaned)
        merged.append(cleaned)
        if len(merged) >= 15:
            break
    return merged


def build_embedding_text(
    *,
    title: str,
    platform: str,
    description: str | None = None,
    ai_summary: str | None = None,
    category: str | None = None,
    hashtags: list[str] | None = None,
    user_notes: str | None = None,
    source_url: str | None = None,
) -> str:
    """Composes deterministic rich text for generating semantic search embeddings."""
    parts = [
        f"Title: {title.strip()}" if title.strip() else "",
        f"Platform: {platform.strip()}" if platform.strip() else "",
        f"Category: {category.strip()}" if category and category.strip() else "",
        f"Summary: {ai_summary.strip()}" if ai_summary and ai_summary.strip() else "",
        f"Description: {description.strip()}" if description and description.strip() else "",
        f"Tags: {' '.join(hashtags)}" if hashtags else "",
        f"Notes: {user_notes.strip()}" if user_notes and user_notes.strip() else "",
        f"URL: {source_url.strip()}" if source_url and source_url.strip() else "",
    ]
    return "\n".join(part for part in parts if part)[:6000]


def apply_ai_enrichment_preserving_edits(
    *,
    existing_category: str | None,
    existing_hashtags: list[str],
    edited_fields: dict[str, bool],
    enrichment: AiEnrichmentResult,
) -> tuple[dict[str, Any], list[str]]:
    """Builds a database update payload from [enrichment] while preserving user edits.

    Returns `(patch_payload, preserved_field_names)`.
    - Always writes `ai_category`, `ai_summary`, `ai_status`, and `embedding` (when present).
    - Never touches `title`, `description`, or `user_notes`.
    - Updates `category` only when `category` is NOT marked in `edited_fields`.
    - Updates `hashtags` only when `hashtags` is NOT marked in `edited_fields`.
    """
    patch: dict[str, Any] = {
        "ai_status": enrichment.ai_status,
    }
    preserved: list[str] = []

    if enrichment.ai_category:
        patch["ai_category"] = enrichment.ai_category
        if edited_fields.get("category"):
            preserved.append("category")
        else:
            patch["category"] = enrichment.ai_category
    elif edited_fields.get("category"):
        preserved.append("category")

    if enrichment.ai_summary:
        patch["ai_summary"] = enrichment.ai_summary

    if enrichment.hashtags:
        if edited_fields.get("hashtags"):
            preserved.append("hashtags")
        else:
            patch["hashtags"] = normalize_hashtags(enrichment.hashtags, existing_hashtags)
    elif edited_fields.get("hashtags"):
        preserved.append("hashtags")

    if enrichment.embedding is not None:
        patch["embedding"] = f"[{','.join(f'{v:.8f}' for v in enrichment.embedding)}]"

    return patch, preserved


class AiEnrichmentService:
    """Server-side Gemini / OpenAI categorization, summarization, and embedding service."""

    def __init__(
        self,
        settings: Settings,
        http_client: httpx.AsyncClient | None = None,
    ) -> None:
        self._settings = settings
        self._injected_client = http_client

    @property
    def is_configured(self) -> bool:
        return self._settings.resolved_ai_provider is not None

    async def enrich_content(
        self,
        *,
        title: str,
        platform: str,
        source_url: str,
        description: str | None = None,
        author_name: str | None = None,
        existing_hashtags: list[str] | None = None,
        user_notes: str | None = None,
    ) -> AiEnrichmentResult:
        """Generates AI category, summary, hashtags, and 1536-dim embedding."""
        provider = self._settings.resolved_ai_provider
        if provider is None:
            return AiEnrichmentResult(ai_status="skipped")

        async with self._client() as client:
            classification = await self._classify(
                client=client,
                provider=provider,
                title=title,
                platform=platform,
                source_url=source_url,
                description=description,
                author_name=author_name,
            )
            ai_category = classification.get("category")
            ai_summary = classification.get("summary")
            ai_tags = normalize_hashtags(
                classification.get("hashtags") or [],
                existing_hashtags,
            )

            embed_text = build_embedding_text(
                title=title,
                platform=platform,
                description=description,
                ai_summary=ai_summary,
                category=ai_category,
                hashtags=ai_tags,
                user_notes=user_notes,
                source_url=source_url,
            )
            embedding = await self._embed_text(client, provider, embed_text)

        return AiEnrichmentResult(
            ai_category=ai_category,
            ai_summary=ai_summary,
            hashtags=ai_tags,
            embedding=embedding,
            ai_status="completed",
            provider=provider,
        )

    async def embed_query(self, query_text: str) -> list[float]:
        """Generates a 1536-dim query vector for pgvector semantic/hybrid search."""
        provider = self._settings.resolved_ai_provider
        if provider is None:
            raise AiConfigurationError(
                "Semantic search requires GEMINI_API_KEY or OPENAI_API_KEY on the FastAPI backend."
            )
        async with self._client() as client:
            return await self._embed_text(client, provider, query_text.strip())

    async def _classify(
        self,
        *,
        client: httpx.AsyncClient,
        provider: str,
        title: str,
        platform: str,
        source_url: str,
        description: str | None,
        author_name: str | None,
    ) -> dict[str, Any]:
        prompt = (
            "You categorize saved social media & web bookmarks for SAVEBOX. "
            "Return valid JSON ONLY with keys: "
            '"category" (string, 1-3 words; prefer one of: '
            + ", ".join(_DEFAULT_CATEGORIES)
            + '), "summary" (concise 1-2 sentence summary, max 240 chars), '
            'and "hashtags" (array of 3-6 lowercase topic tags without #).\n\n'
            f"Platform: {platform}\n"
            f"URL: {source_url}\n"
            f"Title: {title}\n"
            f"Author: {author_name or ''}\n"
            f"Description: {description or ''}"
        )
        if provider == "gemini":
            return await self._gemini_generate_json(client, prompt)
        return await self._openai_generate_json(client, prompt)

    async def _gemini_generate_json(
        self,
        client: httpx.AsyncClient,
        prompt: str,
    ) -> dict[str, Any]:
        url = (
            "https://generativelanguage.googleapis.com/v1beta/models/"
            f"{self._settings.gemini_model}:generateContent"
        )
        resp = await client.post(
            url,
            headers={
                "Content-Type": "application/json",
                "x-goog-api-key": self._settings.gemini_api_key.strip(),
            },
            json={
                "contents": [{"parts": [{"text": prompt}]}],
                "generationConfig": {
                    "responseMimeType": "application/json",
                    "temperature": 0.2,
                },
            },
        )
        if resp.status_code >= 400:
            raise AiProviderError(
                f"Gemini generateContent failed ({resp.status_code}): {resp.text}"
            )
        data = resp.json()
        try:
            raw_text = data["candidates"][0]["content"]["parts"][0]["text"]
            parsed = json.loads(raw_text)
        except (KeyError, IndexError, TypeError, json.JSONDecodeError) as exc:
            raise AiProviderError("Malformed JSON returned by Gemini.") from exc
        return self._sanitize_classification(parsed)

    async def _openai_generate_json(
        self,
        client: httpx.AsyncClient,
        prompt: str,
    ) -> dict[str, Any]:
        resp = await client.post(
            "https://api.openai.com/v1/chat/completions",
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {self._settings.openai_api_key.strip()}",
            },
            json={
                "model": self._settings.openai_model,
                "temperature": 0.2,
                "response_format": {"type": "json_object"},
                "messages": [{"role": "user", "content": prompt}],
            },
        )
        if resp.status_code >= 400:
            raise AiProviderError(
                f"OpenAI chat completion failed ({resp.status_code}): {resp.text}"
            )
        data = resp.json()
        try:
            raw_text = data["choices"][0]["message"]["content"]
            parsed = json.loads(raw_text)
        except (KeyError, IndexError, TypeError, json.JSONDecodeError) as exc:
            raise AiProviderError("Malformed JSON returned by OpenAI.") from exc
        return self._sanitize_classification(parsed)

    async def _embed_text(
        self,
        client: httpx.AsyncClient,
        provider: str,
        text: str,
    ) -> list[float]:
        if provider == "gemini":
            model = self._settings.gemini_embedding_model
            resp = await client.post(
                f"https://generativelanguage.googleapis.com/v1beta/models/{model}:embedContent",
                headers={
                    "Content-Type": "application/json",
                    "x-goog-api-key": self._settings.gemini_api_key.strip(),
                },
                json={
                    "model": f"models/{model}",
                    "content": {"parts": [{"text": text}]},
                    "output_dimensionality": self._settings.embedding_dimensions,
                },
            )
            if resp.status_code >= 400:
                raise AiProviderError(
                    f"Gemini embedContent failed ({resp.status_code}): {resp.text}"
                )
            values = resp.json().get("embedding", {}).get("values")
            if not isinstance(values, list) or len(values) != self._settings.embedding_dimensions:
                raise AiProviderError("Unexpected Gemini embedding dimensionality.")
            return [float(v) for v in values]

        resp = await client.post(
            "https://api.openai.com/v1/embeddings",
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {self._settings.openai_api_key.strip()}",
            },
            json={
                "model": self._settings.openai_embedding_model,
                "input": text,
                "dimensions": self._settings.embedding_dimensions,
            },
        )
        if resp.status_code >= 400:
            raise AiProviderError(
                f"OpenAI embeddings failed ({resp.status_code}): {resp.text}"
            )
        data = resp.json().get("data") or []
        values = data[0].get("embedding") if data else None
        if not isinstance(values, list) or len(values) != self._settings.embedding_dimensions:
            raise AiProviderError("Unexpected OpenAI embedding dimensionality.")
        return [float(v) for v in values]

    @staticmethod
    def _sanitize_classification(parsed: dict[str, Any]) -> dict[str, Any]:
        raw_category = str(parsed.get("category") or "").strip()
        raw_summary = str(parsed.get("summary") or "").strip()
        raw_tags = parsed.get("hashtags")
        tags = [str(t) for t in raw_tags] if isinstance(raw_tags, list) else []
        return {
            "category": raw_category[:60] if raw_category else None,
            "summary": raw_summary[:400] if raw_summary else None,
            "hashtags": normalize_hashtags(tags),
        }

    def _client(self) -> "_AiClientContext":
        if self._injected_client is not None:
            return _AiClientContext(self._injected_client, owns_client=False)
        return _AiClientContext(
            httpx.AsyncClient(timeout=self._settings.ai_timeout_seconds),
            owns_client=True,
        )


class _AiClientContext:
    def __init__(self, client: httpx.AsyncClient, owns_client: bool) -> None:
        self._client = client
        self._owns_client = owns_client

    async def __aenter__(self) -> httpx.AsyncClient:
        return self._client

    async def __aexit__(self, *_: object) -> None:
        if self._owns_client:
            await self._client.aclose()
