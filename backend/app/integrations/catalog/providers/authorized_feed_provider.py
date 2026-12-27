"""Configurable authorized manufacturer & external partner API providers."""

from typing import Any, Dict, Optional

import httpx

from app.core.config import Settings, get_settings
from app.core.exceptions import AppException
from app.integrations.catalog.base_provider import ParsedFeedResult
from app.integrations.catalog.providers.json_provider import JsonCatalogProvider


class ManufacturerFeedProvider(JsonCatalogProvider):
    """Parses structured manufacturer product feeds with brand/spec provenance."""

    provider_key = "manufacturer_feed"
    display_name = "Manufacturer Authorized Feed"
    is_authorized_by_default = True


class AuthorizedApiFeedProvider(JsonCatalogProvider):
    """Fetches catalog updates ONLY from an explicitly configured authorized feed URL."""

    provider_key = "authorized_api"
    display_name = "Authorized External Catalog API"
    is_authorized_by_default = False

    def __init__(self, *, settings: Optional[Settings] = None) -> None:
        self._settings = settings or get_settings()

    def fetch_remote_feed(
        self,
        *,
        feed_url: Optional[str] = None,
        source_name: str = "authorized_api_feed",
    ) -> ParsedFeedResult:
        """Fetch JSON feed cleanly without scraping or guessing unconfigured URLs."""
        if not self._settings.catalog_external_sync_enabled:
            raise AppException(
                message="External catalog API synchronization is disabled by configuration.",
                status_code=400,
                error_code="external_sync_disabled",
            )
        target_url = (feed_url or self._settings.catalog_feed_url or "").strip()
        if not target_url.startswith(("https://", "http://")):
            raise AppException(
                message="No authorized external catalog feed URL is configured.",
                status_code=400,
                error_code="feed_url_not_configured",
            )
        try:
            with httpx.Client(timeout=self._settings.catalog_feed_timeout_seconds) as client:
                resp = client.get(target_url, headers={"Accept": "application/json"})
                resp.raise_for_status()
                payload: Dict[str, Any] | list[Any] = resp.json()
        except Exception as exc:
            raise AppException(
                message=f"Authorized external catalog feed request failed: {exc}",
                status_code=502,
                error_code="external_feed_unavailable",
            ) from exc

        return self.parse_payload(payload, source_name=source_name)
