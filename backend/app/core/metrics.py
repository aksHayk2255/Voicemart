"""Lightweight thread-safe operational counters for backend observability."""

import threading
from typing import Any, Dict


class OperationalMetrics:
    """Tracks non-sensitive API latency, error rate, AI, RAG, and checkout metrics."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self.reset()

    def reset(self) -> None:
        with self._lock:
            self._total_requests = 0
            self._total_errors = 0
            self._total_latency_ms = 0.0
            self._gemini_calls = 0
            self._gemini_failures = 0
            self._rag_retrievals = 0
            self._checkout_attempts = 0
            self._checkout_failures = 0
            self._catalog_syncs = 0

    def record_request(self, *, status_code: int, duration_ms: float) -> None:
        with self._lock:
            self._total_requests += 1
            self._total_latency_ms += max(0.0, duration_ms)
            if status_code >= 500:
                self._total_errors += 1

    def record_gemini(self, *, success: bool) -> None:
        with self._lock:
            self._gemini_calls += 1
            if not success:
                self._gemini_failures += 1

    def record_rag_retrieval(self) -> None:
        with self._lock:
            self._rag_retrievals += 1

    def record_checkout(self, *, success: bool) -> None:
        with self._lock:
            self._checkout_attempts += 1
            if not success:
                self._checkout_failures += 1

    def record_catalog_sync(self) -> None:
        with self._lock:
            self._catalog_syncs += 1

    def snapshot(self) -> Dict[str, Any]:
        with self._lock:
            avg_latency = (
                round(self._total_latency_ms / self._total_requests, 2)
                if self._total_requests > 0
                else 0.0
            )
            error_rate = (
                round((self._total_errors / self._total_requests) * 100.0, 2)
                if self._total_requests > 0
                else 0.0
            )
            return {
                "total_requests": self._total_requests,
                "server_error_count": self._total_errors,
                "error_rate_pct": error_rate,
                "avg_latency_ms": avg_latency,
                "gemini_calls": self._gemini_calls,
                "gemini_failures": self._gemini_failures,
                "rag_retrievals": self._rag_retrievals,
                "checkout_attempts": self._checkout_attempts,
                "checkout_failures": self._checkout_failures,
                "catalog_syncs": self._catalog_syncs,
            }


_metrics = OperationalMetrics()


def get_operational_metrics() -> OperationalMetrics:
    return _metrics
