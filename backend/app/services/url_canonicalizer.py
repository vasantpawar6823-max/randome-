from dataclasses import dataclass
import hashlib
import re
from urllib.parse import parse_qsl, urlencode, urlparse, urlunparse

from app.domain.models import SocialPlatform

_URL_PATTERN = re.compile(r"https?://[^\s<>\]\)\"']+", re.IGNORECASE)
_TRAILING_PUNCTUATION = ".,!?;:)]}\"'"

_TRACKING_PARAM_PREFIXES = ("utm_",)
_TRACKING_PARAMS = frozenset(
    {
        "fbclid",
        "gclid",
        "dclid",
        "yclid",
        "mc_cid",
        "mc_eid",
        "igshid",
        "igsh",
        "si",
        "feature",
        "ref",
        "ref_src",
        "ref_url",
        "s",
        "share_id",
        "app",
        "_branch_match_id",
        "_branch_referrer",
    }
)


_PLATFORM_TRACKING_PARAMS: dict[SocialPlatform, frozenset[str]] = {
    SocialPlatform.X: frozenset({"t", "s"}),
}


@dataclass(frozen=True, slots=True)
class CanonicalUrlResult:
    """Normalized URL, platform classification, and SHA-256 deduplication hash."""

    source_url: str
    canonical_url: str
    canonical_url_hash: str
    platform: SocialPlatform


def extract_first_url(raw_text: str) -> str:
    """Extracts the first HTTP(S) URL from raw share-sheet text or direct URL input."""
    match = _URL_PATTERN.search(raw_text.strip())
    if not match:
        raise ValueError("No valid HTTP or HTTPS URL found in shared text.")
    return match.group(0).rstrip(_TRAILING_PUNCTUATION)


def _matches_domain(host: str, domain: str) -> bool:
    return host == domain or host.endswith(f".{domain}")


def detect_platform(url: str) -> SocialPlatform:
    """Identifies the [SocialPlatform] from a URL hostname."""
    host = (urlparse(url).hostname or "").lower().rstrip(".")
    if host.startswith("www."):
        host = host[4:]

    if _matches_domain(host, "instagram.com") or _matches_domain(host, "instagr.am"):
        return SocialPlatform.INSTAGRAM
    if (
        _matches_domain(host, "youtube.com")
        or _matches_domain(host, "youtu.be")
        or _matches_domain(host, "youtube-nocookie.com")
    ):
        return SocialPlatform.YOUTUBE
    if (
        _matches_domain(host, "facebook.com")
        or _matches_domain(host, "fb.watch")
        or _matches_domain(host, "fb.com")
    ):
        return SocialPlatform.FACEBOOK
    if _matches_domain(host, "threads.net") or _matches_domain(host, "threads.com"):
        return SocialPlatform.THREADS
    if _matches_domain(host, "pin.it") or host == "pinterest" or ".pinterest." in f".{host}.":
        return SocialPlatform.PINTEREST
    if (
        _matches_domain(host, "x.com")
        or _matches_domain(host, "twitter.com")
        or _matches_domain(host, "t.co")
    ):
        return SocialPlatform.X
    return SocialPlatform.WEBSITE


def _is_tracking_param(key: str, platform: SocialPlatform) -> bool:
    lowered = key.lower()
    if lowered in _TRACKING_PARAMS:
        return True
    if lowered in _PLATFORM_TRACKING_PARAMS.get(platform, frozenset()):
        return True
    return any(lowered.startswith(prefix) for prefix in _TRACKING_PARAM_PREFIXES)


def canonicalize_url(raw_url: str) -> CanonicalUrlResult:
    """Normalizes [raw_url], strips tracking parameters, and computes SHA-256 hash."""
    source_url = extract_first_url(raw_url)
    parsed = urlparse(source_url)
    scheme = parsed.scheme.lower()
    host = (parsed.hostname or "").lower().rstrip(".")
    port = parsed.port

    if (scheme == "http" and port == 80) or (scheme == "https" and port == 443):
        port = None

    platform = detect_platform(source_url)
    path = parsed.path or "/"
    query_pairs = [
        (k, v)
        for k, v in parse_qsl(parsed.query, keep_blank_values=False)
        if not _is_tracking_param(k, platform)
    ]

    # Normalize common short/mobile aliases to stable canonical URLs.
    if platform == SocialPlatform.YOUTUBE:
        if host == "youtu.be" and path.strip("/"):
            video_id = path.strip("/").split("/")[0]
            host = "www.youtube.com"
            path = "/watch"
            query_pairs = [("v", video_id), *[p for p in query_pairs if p[0] != "v"]]
        elif _matches_domain(host, "youtube.com") and path.startswith("/shorts/"):
            parts = path.strip("/").split("/")
            if len(parts) >= 2 and parts[1]:
                host = "www.youtube.com"
                path = "/watch"
                query_pairs = [("v", parts[1]), *[p for p in query_pairs if p[0] != "v"]]
        elif host in {"m.youtube.com", "youtube.com"}:
            host = "www.youtube.com"
    elif platform == SocialPlatform.X and (
        host == "twitter.com" or host.endswith(".twitter.com")
    ):
        host = "x.com"

    if path != "/" and path.endswith("/"):
        path = path.rstrip("/")

    query_pairs.sort(key=lambda pair: (pair[0], pair[1]))
    canonical_query = urlencode(query_pairs)
    netloc = f"{host}:{port}" if port else host
    canonical_url = urlunparse((scheme, netloc, path, "", canonical_query, ""))
    canonical_url_hash = hashlib.sha256(canonical_url.encode("utf-8")).hexdigest()

    return CanonicalUrlResult(
        source_url=source_url,
        canonical_url=canonical_url,
        canonical_url_hash=canonical_url_hash,
        platform=platform,
    )
