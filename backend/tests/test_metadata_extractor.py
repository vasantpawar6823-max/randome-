import httpx
import pytest

from app.core.config import Settings
from app.domain.models import ExtractionStatus, SocialPlatform
from app.services.metadata_extractor import CompliantMetadataExtractor


@pytest.mark.asyncio
async def test_youtube_oembed_extraction(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(
        "app.services.metadata_extractor.validate_public_http_url",
        lambda url, **_: url,
    )

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.host == "www.youtube.com" and request.url.path == "/oembed":
            return httpx.Response(
                200,
                json={
                    "title": "PostgreSQL Vector Search #pgvector #supabase",
                    "author_name": "Supabase",
                    "thumbnail_url": "https://i.ytimg.com/vi/abc/hqdefault.jpg",
                    "provider_name": "YouTube",
                },
            )
        return httpx.Response(404)

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        extractor = CompliantMetadataExtractor(Settings(), http_client=client)
        meta = await extractor.extract(
            "https://www.youtube.com/watch?v=abc",
            SocialPlatform.YOUTUBE,
        )

    assert meta.extraction_status == ExtractionStatus.COMPLETE
    assert meta.title == "PostgreSQL Vector Search #pgvector #supabase"
    assert meta.author_name == "Supabase"
    assert meta.thumbnail_url == "https://i.ytimg.com/vi/abc/hqdefault.jpg"
    assert meta.hashtags == ["pgvector", "supabase"]


@pytest.mark.asyncio
async def test_html_opengraph_extraction_and_hashtag_parsing(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        "app.services.metadata_extractor.validate_public_http_url",
        lambda url, **_: url,
    )
    html = """
    <html><head>
      <meta property="og:title" content="Clean Flutter Architecture #Flutter" />
      <meta property="og:description" content="Layer guide #Dart #CleanCode" />
      <meta property="og:image" content="/assets/cover.png" />
      <meta name="author" content="Dash" />
    </head><body></body></html>
    """

    def handler(_: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            headers={"content-type": "text/html; charset=utf-8"},
            text=html,
        )

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        extractor = CompliantMetadataExtractor(Settings(), http_client=client)
        meta = await extractor.extract(
            "https://example.com/post",
            SocialPlatform.WEBSITE,
        )

    assert meta.extraction_status == ExtractionStatus.COMPLETE
    assert meta.title == "Clean Flutter Architecture #Flutter"
    assert meta.description == "Layer guide #Dart #CleanCode"
    assert meta.author_name == "Dash"
    assert meta.thumbnail_url == "https://example.com/assets/cover.png"
    assert meta.hashtags == ["flutter", "dart", "cleancode"]


@pytest.mark.asyncio
async def test_blocked_403_falls_back_gracefully_without_bypass(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(
        "app.services.metadata_extractor.validate_public_http_url",
        lambda url, **_: url,
    )

    def handler(_: httpx.Request) -> httpx.Response:
        return httpx.Response(403, text="Forbidden")

    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        extractor = CompliantMetadataExtractor(Settings(), http_client=client)
        meta = await extractor.extract(
            "https://www.instagram.com/p/xyz",
            SocialPlatform.INSTAGRAM,
        )

    assert meta.extraction_status == ExtractionStatus.PARTIAL
    assert "Instagram post" in meta.title
    assert meta.raw_metadata == {"http_status": 403}
