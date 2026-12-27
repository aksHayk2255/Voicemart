"""Registry of configured catalog integration providers."""

from typing import Dict, List

from fastapi import status

from app.core.exceptions import AppException
from app.integrations.catalog.base_provider import BaseCatalogProvider
from app.integrations.catalog.providers import (
    AuthorizedApiFeedProvider,
    CsvCatalogProvider,
    JsonCatalogProvider,
    ManufacturerFeedProvider,
)


class CatalogProviderRegistry:
    """Central extensible lookup for catalog feed providers."""

    def __init__(self) -> None:
        self._providers: Dict[str, BaseCatalogProvider] = {}
        self.register(CsvCatalogProvider())
        self.register(JsonCatalogProvider())
        self.register(ManufacturerFeedProvider())
        self.register(AuthorizedApiFeedProvider())

    def register(self, provider: BaseCatalogProvider) -> None:
        self._providers[provider.provider_key] = provider

    def get(self, provider_key: str) -> BaseCatalogProvider:
        key = provider_key.strip().lower()
        provider = self._providers.get(key)
        if provider is None:
            raise AppException(
                message=f"Unknown catalog provider '{provider_key}'.",
                status_code=status.HTTP_404_NOT_FOUND,
                error_code="catalog_provider_not_found",
            )
        return provider

    def list_providers(self) -> List[Dict[str, str | bool]]:
        return [
            {
                "provider_key": p.provider_key,
                "display_name": p.display_name,
                "is_authorized_by_default": p.is_authorized_by_default,
            }
            for p in self._providers.values()
        ]


_DEFAULT_REGISTRY = CatalogProviderRegistry()


def get_catalog_provider_registry() -> CatalogProviderRegistry:
    return _DEFAULT_REGISTRY
