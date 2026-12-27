"""Extensible catalog integration, normalization, import, and synchronization services."""

from app.integrations.catalog.enrichment import enrich_specifications, evaluate_product_data_quality
from app.integrations.catalog.import_service import import_catalog_records, validate_import_upload
from app.integrations.catalog.provider_registry import (
    CatalogProviderRegistry,
    get_catalog_provider_registry,
)
from app.integrations.catalog.sync_service import (
    get_rag_sync_health,
    list_catalog_sources,
    register_or_update_source,
    sync_external_source,
)

__all__ = [
    "CatalogProviderRegistry",
    "enrich_specifications",
    "evaluate_product_data_quality",
    "get_catalog_provider_registry",
    "get_rag_sync_health",
    "import_catalog_records",
    "list_catalog_sources",
    "register_or_update_source",
    "sync_external_source",
    "validate_import_upload",
]
