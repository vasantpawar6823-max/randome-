import pytest

from app.domain.models import SocialPlatform
from app.services.url_canonicalizer import canonicalize_url, detect_platform, extract_first_url


def test_extract_first_url_from_share_text() -> None:
    raw = "Check out this reel! https://www.instagram.com/reel/C8abc123/?igsh=xyz)."
    assert (
        extract_first_url(raw)
        == "https://www.instagram.com/reel/C8abc123/?igsh=xyz"
    )


def test_extract_first_url_raises_when_missing() -> None:
    with pytest.raises(ValueError, match="No valid HTTP"):
        extract_first_url("hello world without a link")


@pytest.mark.parametrize(
    ("url", "expected"),
    [
        ("https://www.instagram.com/p/abc/", SocialPlatform.INSTAGRAM),
        ("https://instagr.am/p/abc", SocialPlatform.INSTAGRAM),
        ("https://youtu.be/dQw4w9WgXcQ", SocialPlatform.YOUTUBE),
        ("https://m.youtube.com/watch?v=dQw4w9WgXcQ", SocialPlatform.YOUTUBE),
        ("https://fb.watch/xyz123/", SocialPlatform.FACEBOOK),
        ("https://www.threads.net/@user/post/123", SocialPlatform.THREADS),
        ("https://www.threads.com/@user/post/123", SocialPlatform.THREADS),
        ("https://in.pinterest.com/pin/12345/", SocialPlatform.PINTEREST),
        ("https://pin.it/abcde", SocialPlatform.PINTEREST),
        ("https://x.com/flutterdev/status/123", SocialPlatform.X),
        ("https://twitter.com/flutterdev/status/123", SocialPlatform.X),
        ("https://dart.dev/guides", SocialPlatform.WEBSITE),
    ],
)
def test_detect_platform(url: str, expected: SocialPlatform) -> None:
    assert detect_platform(url) == expected


def test_canonicalize_url_strips_tracking_and_normalizes_youtube_variants() -> None:
    a = canonicalize_url("https://youtu.be/dQw4w9WgXcQ?si=track123&t=42")
    b = canonicalize_url(
        "https://m.youtube.com/watch?v=dQw4w9WgXcQ&t=42&utm_source=share#player"
    )
    c = canonicalize_url("https://www.youtube.com/shorts/dQw4w9WgXcQ?t=42&feature=share")

    assert a.canonical_url == "https://www.youtube.com/watch?t=42&v=dQw4w9WgXcQ"
    assert a.canonical_url == b.canonical_url == c.canonical_url
    assert a.canonical_url_hash == b.canonical_url_hash == c.canonical_url_hash
    assert a.platform == SocialPlatform.YOUTUBE


def test_canonicalize_url_normalizes_twitter_to_x_and_trailing_slash() -> None:
    first = canonicalize_url("https://twitter.com/user/status/999/?s=20&t=abc")
    second = canonicalize_url("https://x.com/user/status/999")
    assert first.canonical_url == "https://x.com/user/status/999"
    assert first.canonical_url == second.canonical_url
    assert first.canonical_url_hash == second.canonical_url_hash
