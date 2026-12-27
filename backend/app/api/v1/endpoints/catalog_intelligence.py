"""Catalog intelligence, variants, price history, comparison, and admin import/sync endpoints."""

from typing import List
import uuid

from fastapi import APIRouter, Body, Depends, File, Query, UploadFile, status
from sqlalchemy.orm import Session

from app.api.deps import get_rag_service, require_admin
from app.core.config import Settings, get_settings
from app.database.session import get_db
from app.integrations.catalog import (
    get_catalog_provider_registry,
    import_catalog_records,
    register_or_update_source,
    sync_external_source,
    validate_import_upload,
)
from app.models.product import Product
from app.models.user import User
from app.rag.rag_service import RagService
from app.schemas.catalog_intelligence import (
    AdminAuditLogRead,
    BrandCreate,
    BrandRead,
    CatalogImportJobRead,
    CatalogJsonImportRequest,
    CatalogSourceRead,
    CatalogSourceRegisterRequest,
    CatalogSyncRequest,
    CatalogSyncStatusResponse,
    DataQualityReportResponse,
    DuplicateCandidateReportResponse,
    ProductCompareRequest,
    ProductComparisonMatrixResponse,
    ProductIntelligenceResponse,
    ProductPriceHistoryResponse,
    ProductVariantCreate,
    ProductVariantRead,
    ProductVariantUpdate,
    RagSyncHealthRead,
    ReviewSummaryRead,
)
from app.services import product_intelligence_service

router = APIRouter(tags=["Catalog Intelligence"])


# ---------------------------------------------------------------------------
# Public / Shopper Product Intelligence Endpoints (/api/v1/products/...)
# Registered before products.router /{product_id} catch-all in router.py
# ---------------------------------------------------------------------------


@router.get(
    "/products/brands",
    response_model=List[BrandRead],
    summary="List active canonical brands",
)
def list_brands_endpoint(db: Session = Depends(get_db)) -> List[BrandRead]:
    return [BrandRead.model_validate(b) for b in product_intelligence_service.list_brands(db)]


@router.post(
    "/products/compare",
    response_model=ProductComparisonMatrixResponse,
    summary="Side-by-side comparison of 2 to 5 products grounded in PostgreSQL",
)
def compare_products_endpoint(
    payload: ProductCompareRequest,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> ProductComparisonMatrixResponse:
    return product_intelligence_service.compare_products_detailed(
        db,
        product_ids=payload.product_ids,
        budget=payload.budget,
        settings=settings,
    )


@router.get(
    "/products/{product_id}/variants",
    response_model=List[ProductVariantRead],
    summary="List active variants for a product",
)
def list_product_variants_endpoint(
    product_id: uuid.UUID,
    db: Session = Depends(get_db),
) -> List[ProductVariantRead]:
    variants = product_intelligence_service.list_product_variants(db, product_id)
    return [ProductVariantRead.model_validate(v) for v in variants]


@router.get(
    "/products/{product_id}/price-history",
    response_model=ProductPriceHistoryResponse,
    summary="Get product price observations and data freshness status",
)
def get_product_price_history_endpoint(
    product_id: uuid.UUID,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> ProductPriceHistoryResponse:
    return product_intelligence_service.get_price_history_and_freshness(
        db,
        product_id=product_id,
        settings=settings,
    )


@router.get(
    "/products/{product_id}/reviews",
    response_model=ReviewSummaryRead,
    summary="Get verified review analytics for a product (never fabricated)",
)
def get_product_reviews_endpoint(
    product_id: uuid.UUID,
    db: Session = Depends(get_db),
) -> ReviewSummaryRead:
    return product_intelligence_service.get_review_analysis(db, product_id=product_id)


@router.get(
    "/products/{product_id}/intelligence",
    response_model=ProductIntelligenceResponse,
    summary="Get enriched specifications, variants, freshness, quality score, and review status",
)
def get_product_intelligence_endpoint(
    product_id: uuid.UUID,
    db: Session = Depends(get_db),
    settings: Settings = Depends(get_settings),
) -> ProductIntelligenceResponse:
    return product_intelligence_service.get_product_intelligence(
        db,
        product_id=product_id,
        settings=settings,
    )


# ---------------------------------------------------------------------------
# Protected Admin Dashboard & Catalog Import / Sync Endpoints
# ---------------------------------------------------------------------------


@router.post(
    "/admin/catalog/brands",
    response_model=BrandRead,
    status_code=status.HTTP_201_CREATED,
    summary="Create canonical brand (Admin only)",
)
def create_brand_endpoint(
    payload: BrandCreate,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
) -> BrandRead:
    brand = product_intelligence_service.create_brand(db, payload=payload, user=admin)
    return BrandRead.model_validate(brand)


@router.post(
    "/admin/catalog/products/{product_id}/variants",
    response_model=ProductVariantRead,
    status_code=status.HTTP_201_CREATED,
    summary="Create product variant (Admin only)",
)
def create_variant_endpoint(
    product_id: uuid.UUID,
    payload: ProductVariantCreate,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
) -> ProductVariantRead:
    variant = product_intelligence_service.create_product_variant(
        db,
        product_id=product_id,
        payload=payload,
        user=admin,
    )
    return ProductVariantRead.model_validate(variant)


@router.put(
    "/admin/catalog/variants/{variant_id}",
    response_model=ProductVariantRead,
    summary="Update product variant (Admin only)",
)
def update_variant_endpoint(
    variant_id: uuid.UUID,
    payload: ProductVariantUpdate,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
) -> ProductVariantRead:
    variant = product_intelligence_service.update_product_variant(
        db,
        variant_id=variant_id,
        payload=payload,
        user=admin,
    )
    return ProductVariantRead.model_validate(variant)


@router.post(
    "/admin/catalog/imports/csv",
    response_model=CatalogImportJobRead,
    status_code=status.HTTP_201_CREATED,
    summary="Import catalog products via sanitized CSV upload (Admin only)",
)
async def import_csv_catalog_endpoint(
    file: UploadFile = File(...),
    source_name: str = Query(default="admin_csv_upload", max_length=160),
    is_authorized_source: bool = Query(default=True),
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    settings: Settings = Depends(get_settings),
    rag_service: RagService = Depends(get_rag_service),
) -> CatalogImportJobRead:
    content = await file.read()
    validate_import_upload(
        filename=file.filename,
        content_bytes=content,
        allowed_extensions=(".csv",),
        max_bytes=settings.catalog_import_max_bytes,
    )
    job = import_catalog_records(
        db,
        user=admin,
        provider_key="csv_import",
        raw_payload=content,
        source_name=file.filename or source_name,
        is_authorized_source=is_authorized_source,
        index_manager=rag_service.retrieval_service.index_manager,
    )
    return CatalogImportJobRead.model_validate(job)


@router.post(
    "/admin/catalog/imports/json",
    response_model=CatalogImportJobRead,
    status_code=status.HTTP_201_CREATED,
    summary="Import catalog products via validated JSON payload (Admin only)",
)
def import_json_catalog_endpoint(
    payload: CatalogJsonImportRequest,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    rag_service: RagService = Depends(get_rag_service),
) -> CatalogImportJobRead:
    job = import_catalog_records(
        db,
        user=admin,
        provider_key=payload.provider_key,
        raw_payload={"products": payload.products},
        source_name=payload.source_name,
        is_authorized_source=payload.is_authorized_source,
        index_manager=rag_service.retrieval_service.index_manager,
    )
    return CatalogImportJobRead.model_validate(job)


@router.post(
    "/admin/catalog/imports/json-file",
    response_model=CatalogImportJobRead,
    status_code=status.HTTP_201_CREATED,
    summary="Import catalog products via uploaded .json file (Admin only)",
)
async def import_json_file_endpoint(
    file: UploadFile = File(...),
    source_name: str = Query(default="admin_json_file", max_length=160),
    is_authorized_source: bool = Query(default=True),
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    settings: Settings = Depends(get_settings),
    rag_service: RagService = Depends(get_rag_service),
) -> CatalogImportJobRead:
    content = await file.read()
    validate_import_upload(
        filename=file.filename,
        content_bytes=content,
        allowed_extensions=(".json",),
        max_bytes=settings.catalog_import_max_bytes,
    )
    job = import_catalog_records(
        db,
        user=admin,
        provider_key="json_import",
        raw_payload=content,
        source_name=file.filename or source_name,
        is_authorized_source=is_authorized_source,
        index_manager=rag_service.retrieval_service.index_manager,
    )
    return CatalogImportJobRead.model_validate(job)


@router.post(
    "/admin/catalog/sources",
    response_model=CatalogSourceRead,
    summary="Register or update an authorized external catalog source (Admin only)",
)
def register_source_endpoint(
    payload: CatalogSourceRegisterRequest,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
) -> CatalogSourceRead:
    src = register_or_update_source(
        db,
        provider_key=payload.provider_key,
        name=payload.name,
        source_url=payload.source_url,
        is_enabled=payload.is_enabled,
        is_authorized=payload.is_authorized,
        trust_level=payload.trust_level,
    )
    product_intelligence_service.log_admin_action(
        db,
        user=admin,
        action="register_catalog_source",
        target_type="external_catalog_source",
        target_id=src.provider_key,
    )
    db.commit()
    return CatalogSourceRead.model_validate(src)


@router.post(
    "/admin/catalog/sync/{provider_key}",
    response_model=CatalogImportJobRead,
    summary="Synchronize catalog records from a registered provider (Admin only)",
)
def sync_provider_endpoint(
    provider_key: str,
    payload: CatalogSyncRequest = Body(default_factory=CatalogSyncRequest),
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    settings: Settings = Depends(get_settings),
    rag_service: RagService = Depends(get_rag_service),
) -> CatalogImportJobRead:
    job = sync_external_source(
        db,
        user=admin,
        provider_key=provider_key,
        inline_payload=payload.inline_payload,
        settings=settings,
        index_manager=rag_service.retrieval_service.index_manager,
    )
    return CatalogImportJobRead.model_validate(job)


@router.get(
    "/admin/catalog/imports",
    response_model=List[CatalogImportJobRead],
    summary="List recent catalog import jobs and failure reports (Admin only)",
)
def list_import_jobs_endpoint(
    limit: int = Query(default=30, ge=1, le=100),
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
) -> List[CatalogImportJobRead]:
    return [
        CatalogImportJobRead.model_validate(j)
        for j in product_intelligence_service.list_import_jobs(db, limit=limit)
    ]


@router.get(
    "/admin/catalog/duplicates",
    response_model=DuplicateCandidateReportResponse,
    summary="Review probable duplicate product candidates flagged during imports (Admin only)",
)
def list_duplicates_endpoint(
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
) -> DuplicateCandidateReportResponse:
    return product_intelligence_service.get_duplicate_review_candidates(db)


@router.get(
    "/admin/catalog/data-quality",
    response_model=DataQualityReportResponse,
    summary="Inspect specification completeness and metadata quality across catalog (Admin only)",
)
def data_quality_endpoint(
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
) -> DataQualityReportResponse:
    return product_intelligence_service.get_catalog_quality_report(db)


@router.get(
    "/admin/catalog/sync-status",
    response_model=CatalogSyncStatusResponse,
    summary="Inspect external catalog sources and incremental FAISS sync health (Admin only)",
)
def sync_status_endpoint(
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
    rag_service: RagService = Depends(get_rag_service),
) -> CatalogSyncStatusResponse:
    return product_intelligence_service.get_catalog_sync_status(
        db,
        index_manager=rag_service.retrieval_service.index_manager,
    )


@router.post(
    "/admin/catalog/sync-rag",
    response_model=RagSyncHealthRead,
    summary="Trigger incremental RAG/FAISS synchronization for changed catalog records (Admin only)",
)
def sync_rag_endpoint(
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    rag_service: RagService = Depends(get_rag_service),
) -> RagSyncHealthRead:
    mgr = rag_service.retrieval_service.index_manager
    mgr.ensure_index_ready(db)
    product_intelligence_service.log_admin_action(
        db,
        user=admin,
        action="rag_incremental_sync",
        target_type="faiss_index",
        target_id=mgr.embeddings.model_name,
    )
    db.commit()
    status_resp = product_intelligence_service.get_catalog_sync_status(db, index_manager=mgr)
    return status_resp.rag_health


@router.get(
    "/admin/catalog/audit-logs",
    response_model=List[AdminAuditLogRead],
    summary="List recent catalog administration audit log entries (Admin only)",
)
def audit_logs_endpoint(
    limit: int = Query(default=50, ge=1, le=200),
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
) -> List[AdminAuditLogRead]:
    return [
        AdminAuditLogRead.model_validate(a)
        for a in product_intelligence_service.list_audit_logs(db, limit=limit)
    ]


@router.get(
    "/admin/catalog/providers",
    summary="List registered catalog integration providers (Admin only)",
)
def list_providers_endpoint(
    _admin: User = Depends(require_admin),
):
    return {"providers": get_catalog_provider_registry().list_providers()}
