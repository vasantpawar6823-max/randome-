import asyncio
from collections import defaultdict, deque
import math
import time

from fastapi import Depends, HTTPException, Request, status

from app.core.config import Settings, get_settings
from app.core.security import AuthenticatedUser, get_current_user


class SlidingWindowRateLimiter:
    """In-memory per-key sliding-window rate limiter (60-second window)."""

    def __init__(self, window_seconds: float = 60.0) -> None:
        self._window_seconds = window_seconds
        self._events: dict[str, deque[float]] = defaultdict(deque)
        self._lock = asyncio.Lock()

    def reset(self) -> None:
        self._events.clear()

    async def enforce(self, key: str, max_requests: int) -> None:
        now = time.monotonic()
        cutoff = now - self._window_seconds

        async with self._lock:
            bucket = self._events[key]
            while bucket and bucket[0] <= cutoff:
                bucket.popleft()

            if len(bucket) >= max_requests:
                retry_after = max(1, math.ceil((bucket[0] + self._window_seconds) - now))
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="Rate limit exceeded. Please retry shortly.",
                    headers={"Retry-After": str(retry_after)},
                )

            bucket.append(now)


def get_rate_limiter(request: Request) -> SlidingWindowRateLimiter:
    limiter: SlidingWindowRateLimiter | None = getattr(
        request.app.state, "rate_limiter", None
    )
    if limiter is None:
        limiter = SlidingWindowRateLimiter()
        request.app.state.rate_limiter = limiter
    return limiter


async def _enforce_bucket(
    request: Request,
    bucket_name: str,
    max_requests: int,
    user: AuthenticatedUser,
    settings: Settings,
) -> None:
    if not settings.rate_limit_enabled:
        return
    limiter = get_rate_limiter(request)
    client_host = request.client.host if request.client else "unknown"
    key = f"{bucket_name}:{user.user_id or client_host}"
    await limiter.enforce(key, max_requests)


async def enforce_standard_rate_limit(
    request: Request,
    user: AuthenticatedUser = Depends(get_current_user),
    settings: Settings = Depends(get_settings),
) -> None:
    """Rate limiter for standard authenticated API routes."""
    await _enforce_bucket(
        request=request,
        bucket_name="standard",
        max_requests=settings.rate_limit_requests_per_minute,
        user=user,
        settings=settings,
    )


async def enforce_ai_rate_limit(
    request: Request,
    user: AuthenticatedUser = Depends(get_current_user),
    settings: Settings = Depends(get_settings),
) -> None:
    """Stricter rate limiter for AI ingestion and enrichment endpoints."""
    await _enforce_bucket(
        request=request,
        bucket_name="ai",
        max_requests=settings.ai_rate_limit_requests_per_minute,
        user=user,
        settings=settings,
    )
