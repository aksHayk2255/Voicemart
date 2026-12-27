"""In-memory per-IP sliding-window rate limiter for sensitive endpoints."""

from collections import deque
import threading
import time
from typing import Deque, Dict, Optional, Tuple


class SlidingWindowRateLimiter:
    """Thread-safe sliding-window limiter keyed by (bucket, client_ip)."""

    def __init__(self, window_seconds: int = 60) -> None:
        self.window_seconds = window_seconds
        self._hits: Dict[Tuple[str, str], Deque[float]] = {}
        self._lock = threading.Lock()

    def check(self, bucket: str, key: str, limit: int) -> Tuple[bool, int]:
        """Record one hit and return (allowed, retry_after_seconds)."""
        if limit <= 0:
            return True, 0
        now = time.monotonic()
        cutoff = now - self.window_seconds
        composite = (bucket, key)
        with self._lock:
            queue = self._hits.setdefault(composite, deque())
            while queue and queue[0] <= cutoff:
                queue.popleft()
            if len(queue) >= limit:
                retry_after = max(1, int(self.window_seconds - (now - queue[0])) + 1)
                return False, retry_after
            queue.append(now)
            return True, 0

    def reset(self) -> None:
        with self._lock:
            self._hits.clear()


def classify_rate_limit_bucket(path: str, api_prefix: str) -> Optional[str]:
    """Map sensitive API paths onto rate-limit buckets."""
    clean = path or ""
    if clean.startswith(f"{api_prefix}/auth/login"):
        return "login"
    if clean.startswith(f"{api_prefix}/auth/register"):
        return "register"
    if clean.startswith(f"{api_prefix}/assistant/chat"):
        return "assistant"
    if clean.startswith(f"{api_prefix}/admin/catalog/import") or clean.startswith(
        f"{api_prefix}/admin/catalog/sync"
    ):
        return "catalog_import"
    if clean.startswith(f"{api_prefix}/orders/checkout"):
        return "checkout"
    return None
