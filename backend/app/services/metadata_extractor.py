import re
from typing import Any
from urllib.parse import quote, urljoin, urlparse

from bs4 import BeautifulSoup
import httpx

from app.core.config import Settings
from app.core.security import UnsafeUrlError, validate_public_http_url
from app.domain.models import ExtractedMetadata, ExtractionStatus, SocialPlatform

_HASHTAG_RE = re.compile(r"(?<!\w)#([A-Za-z0-9_]{2,40})")


def extract_hashtags(*texts: str | None) -> list[str]:
    """Extracts unique lowercase hashtags (without '#') preserving order."""
    seen: set[str] = set()
    tags: list[str] = []
    for text in texts:
        if not text:
            continue
        for match in _HASHTAG_RE.findall(text):
            normalized = match.lower()
            if normalized not in seen:
                seen.add(normalized)
                tags.append(normalized)
    return tags[:15]


def _fallback_title(url: str, platform: SocialPlatform) -> str:
    parsed = urlparse(url)
    host = (parsed.hostname or "").removeprefix("www.")
    if platform == SocialPlatform.WEBSITE:
        return host or url
    return f"{platform.value.capitalize()} post ({host})"


class CompliantMetadataExtractor:
    """Extracts public oEmbed and OpenGraph metadata while respecting SSRF & platform policies."""

    def __init__(
        self,
        settings: Settings,
        http_client: httpx.AsyncClient | None = None,
    ) -> None:
        self._settings = settings
        self._injected_client = http_client

    async def extract(
        self,
        canonical_url: str,
        platform: SocialPlatform,
    ) -> ExtractedMetadata:
        validate_public_http_url(canonical_url)

        if self._injected_client is not None:
            return await self._extract_with_client(
                self._injected_client,
                canonical_url,
                platform,
            )

        async with httpx.AsyncClient(
            timeout=self._settings.http_timeout_seconds,
            follow_redirects=False,
            headers={"User-Agent": self._settings.app_user_agent},
        ) as client:
            return await self._extract_with_client(client, canonical_url, platform)

    async def _extract_with_client(
        self,
        client: httpx.AsyncClient,
        canonical_url: str,
        platform: SocialPlatform,
    ) -> ExtractedMetadata:
        if platform == SocialPlatform.YOUTUBE:
            oembed_meta = await self._try_youtube_oembed(client, canonical_url)
            if oembed_meta is not None:
                return oembed_meta

        try:
            response = await self._get_with_safe_redirects(client, canonical_url)
        except (httpx.HTTPError, UnsafeUrlError):
            return ExtractedMetadata(
                title=_fallback_title(canonical_url, platform),
                extraction_status=ExtractionStatus.PARTIAL,
                raw_metadata={"reason": "fetch_unavailable"},
            )

        # Respect access controls / rate limits without bypassing anti-bot gates.
        if response.status_code in {401, 403, 429} or response.status_code >= 400:
            return ExtractedMetadata(
                title=_fallback_title(canonical_url, platform),
                extraction_status=ExtractionStatus.PARTIAL,
                raw_metadata={"http_status": response.status_code},
            )

        content_type = (response.headers.get("content-type") or "").lower()
        if "html" not in content_type and "xml" not in content_type:
            return ExtractedMetadata(
                title=_fallback_title(canonical_url, platform),
                extraction_status=ExtractionStatus.PARTIAL,
                raw_metadata={"content_type": content_type},
            )

        html_text = response.content[: self._settings.max_html_bytes].decode(
            response.encoding or "utf-8",
            errors="replace",
        )
        return self._parse_html_metadata(
            html_text=html_text,
            base_url=str(response.url),
            platform=platform,
        )

    async def _get_with_safe_redirects(
        self,
        client: httpx.AsyncClient,
        url: str,
        max_redirects: int = 5,
    ) -> httpx.Response:
        current_url = validate_public_http_url(url)
        for _ in range(max_redirects + 1):
            response = await client.get(current_url, follow_redirects=False)
            if response.status_code in {301, 302, 303, 307, 308}:
                location = response.headers.get("location")
                if not location:
                    return response
                next_url = urljoin(current_url, location)
                current_url = validate_public_http_url(next_url)
                continue
            return response
        raise httpx.TooManyRedirects("Exceeded maximum safe redirects.")

    async def _try_youtube_oembed(
        self,
        client: httpx.AsyncClient,
        canonical_url: str,
    ) -> ExtractedMetadata | None:
        oembed_url = (
            f"https://www.youtube.com/oembed?url={quote(canonical_url, safe='')}&format=json"
        )
        try:
            response = await client.get(oembed_url)
            if response.status_code != 200:
                return None
            payload: dict[str, Any] = response.json()
        except (httpx.HTTPError, ValueError):
            return None

        title = str(payload.get("title") or "").strip()
        if not title:
            return None
        author_name = str(payload.get("author_name") or "").strip() or None
        thumbnail_url = str(payload.get("thumbnail_url") or "").strip() or None
        if thumbnail_url:
            try:
                thumbnail_url = validate_public_http_url(thumbnail_url)
            except UnsafeUrlError:
                thumbnail_url = None

        return ExtractedMetadata(
            title=title,
            author_name=author_name,
            thumbnail_url=thumbnail_url,
            hashtags=extract_hashtags(title),
            extraction_status=ExtractionStatus.COMPLETE,
            raw_metadata={
                "source": "youtube_oembed",
                "provider_name": payload.get("provider_name"),
            },
        )

    def _parse_html_metadata(
        self,
        html_text: str,
        base_url: str,
        platform: SocialPlatform,
    ) -> ExtractedMetadata:
        soup = BeautifulSoup(html_text, "html.parser")

        def meta_content(*keys: tuple[str, str]) -> str | None:
            for attr, value in keys:
                tag = soup.find("meta", attrs={attr: value})
                if tag and tag.get("content"):
                    text = str(tag["content"]).strip()
                    if text:
                        return text
            return None

        title = meta_content(
            ("property", "og:title"),
            ("name", "twitter:title"),
            ("name", "title"),
        )
        if not title and soup.title and soup.title.string:
            title = soup.title.string.strip()

        description = meta_content(
            ("property", "og:description"),
            ("name", "twitter:description"),
            ("name", "description"),
        )
        author_name = meta_content(
            ("name", "author"),
            ("property", "article:author"),
        )
        raw_thumbnail = meta_content(
            ("property", "og:image:secure_url"),
            ("property", "og:image"),
            ("name", "twitter:image"),
        )
        thumbnail_url: str | None = None
        if raw_thumbnail:
            resolved_thumb = urljoin(base_url, raw_thumbnail)
            try:
                thumbnail_url = validate_public_http_url(resolved_thumb)
            except UnsafeUrlError:
                thumbnail_url = None

        status = ExtractionStatus.COMPLETE if title else ExtractionStatus.PARTIAL
        resolved_title = title or _fallback_title(base_url, platform)

        return ExtractedMetadata(
            title=resolved_title,
            description=description,
            author_name=author_name,
            thumbnail_url=thumbnail_url,
            hashtags=extract_hashtags(resolved_title, description),
            extraction_status=status,
            raw_metadata={"source": "html_meta"},
        )
