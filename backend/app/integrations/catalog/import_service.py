"""Transaction-safe catalog import pipeline with duplicate protection and provenance tracking."""

from datetime import datetime, timezone
from decimal import Decimal
import logging
from pathlib import Path
from typing import Any, Dict, List, Optional
import uuid

from fastapi import status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.exceptions import AppException
from app.integrations.catalog.base_provider import ExternalProductRecord
from app.integrations.catalog.enrichment import enrich_specifications
from app.integrations.catalog.normalization import (
    compute_name_token_similarity,
    normalize_brand,
    normalize_category,
    normalize_image_url,
    normalize_product_name,
    normalize_sku,
    slugify,
)
from app.integrations.catalog.provider_registry import get_catalog_provider_registry
from app.models.catalog_intelligence import (
    AdminAuditLog,
    Brand,
    CatalogImportJob,
    ProductExternalMapping,
    ProductPriceObservation,
    ProductReviewSummary,
    ProductVariant,
)
from app.models.product import Category, Product
from app.models.user import User
from app.rag.document_loader import sanitize_untrusted_text
from app.rag.index_manager import RagIndexManager

logger = logging.getLogger("app.integrations.catalog.import_service")


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def validate_import_upload(
    *,
    filename: Optional[str],
    content_bytes: bytes,
    allowed_extensions: tuple[str, ...],
    max_bytes: Optional[int] = None,
) -> None:
    """Reject oversized or disallowed catalog upload files."""
    limit = max_bytes or get_settings().catalog_import_max_bytes
    if len(content_bytes) == 0:
        raise AppException(
            message="Uploaded catalog payload is empty.",
            status_code=status.HTTP_400_BAD_REQUEST,
            error_code="empty_import_payload",
        )
    if len(content_bytes) > limit:
        raise AppException(
            message=f"Catalog payload exceeds maximum size limit of {limit} bytes.",
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            error_code="import_payload_too_large",
        )
    if filename:
        ext = Path(filename).suffix.lower()
        if ext not in allowed_extensions:
            raise AppException(
                message=f"Unsupported file type '{ext}'. Allowed: {', '.join(allowed_extensions)}.",
                status_code=status.HTTP_400_BAD_REQUEST,
                error_code="unsupported_import_file_type",
            )


def _ensure_brand(db: Session, brand_name: Optional[str]) -> Optional[Brand]:
    normalized = normalize_brand(brand_name)
    if not normalized:
        return None
    brand_slug = slugify(normalized)
    existing = db.execute(
        select(Brand).where((Brand.slug == brand_slug) | (Brand.name.ilike(normalized)))
    ).scalar_one_or_none()
    if existing is not None:
        return existing
    brand = Brand(name=normalized, slug=brand_slug, is_active=True)
    db.add(brand)
    db.flush()
    return brand


def _ensure_category(db: Session, raw_category: str) -> Category:
    cat_name, cat_slug = normalize_category(raw_category)
    existing = db.execute(
        select(Category).where((Category.slug == cat_slug) | (Category.name.ilike(cat_name)))
    ).scalar_one_or_none()
    if existing is not None:
        return existing
    category = Category(name=cat_name, slug=cat_slug, description=f"{cat_name} catalog items", is_active=True)
    db.add(category)
    db.flush()
    return category


def _find_soft_duplicate_candidate(
    db: Session,
    *,
    name: str,
    brand: Optional[str],
    category_id: uuid.UUID,
    exclude_product_id: Optional[uuid.UUID] = None,
) -> Optional[Dict[str, Any]]:
    """Detect probable duplicates by token similarity within same category/brand without auto-merging."""
    stmt = select(Product).where(Product.category_id == category_id, Product.is_active.is_(True))
    if brand:
        stmt = stmt.where(Product.brand.ilike(brand))
    candidates = db.execute(stmt).scalars().all()
    best_match: Optional[Dict[str, Any]] = None
    best_score = 0.0
    for candidate in candidates:
        if exclude_product_id and candidate.id == exclude_product_id:
            continue
        score = compute_name_token_similarity(name, candidate.name)
        if score >= 0.72 and score > best_score:
            best_score = score
            best_match = {
                "matched_product_id": str(candidate.id),
                "matched_sku": candidate.sku,
                "matched_name": candidate.name,
                "similarity": score,
                "reason": "high_name_similarity_same_brand_category",
            }
    return best_match


def _upsert_variants(
    db: Session,
    *,
    product: Product,
    record: ExternalProductRecord,
) -> None:
    for v_rec in record.variants:
        v_sku = normalize_sku(v_rec.sku)
        existing_var = db.execute(
            select(ProductVariant).where(ProductVariant.sku == v_sku)
        ).scalar_one_or_none()
        if existing_var is not None:
            if existing_var.product_id != product.id:
                continue
            existing_var.variant_name = sanitize_untrusted_text(v_rec.variant_name)[:160]
            existing_var.color = sanitize_untrusted_text(v_rec.color)[:64] if v_rec.color else None
            existing_var.size = sanitize_untrusted_text(v_rec.size)[:64] if v_rec.size else None
            existing_var.price = v_rec.price
            existing_var.discount_price = v_rec.discount_price
            existing_var.stock_quantity = v_rec.stock_quantity
            existing_var.attributes = dict(v_rec.attributes)
        else:
            db.add(
                ProductVariant(
                    product_id=product.id,
                    sku=v_sku,
                    variant_name=sanitize_untrusted_text(v_rec.variant_name)[:160],
                    color=sanitize_untrusted_text(v_rec.color)[:64] if v_rec.color else None,
                    size=sanitize_untrusted_text(v_rec.size)[:64] if v_rec.size else None,
                    price=v_rec.price,
                    discount_price=v_rec.discount_price,
                    stock_quantity=v_rec.stock_quantity,
                    attributes=dict(v_rec.attributes),
                    is_active=True,
                )
            )


def _upsert_single_record(
    db: Session,
    *,
    provider_key: str,
    record: ExternalProductRecord,
    is_authorized_source: bool,
) -> Dict[str, Any]:
    norm_sku = normalize_sku(record.sku)
    norm_name = normalize_product_name(record.name)
    norm_brand = normalize_brand(record.brand)
    _ensure_brand(db, norm_brand)
    category = _ensure_category(db, record.category)

    mapping = db.execute(
        select(ProductExternalMapping).where(
            ProductExternalMapping.provider_key == provider_key,
            ProductExternalMapping.external_product_id == record.external_product_id,
        )
    ).scalar_one_or_none()

    product: Optional[Product] = None
    if mapping is not None:
        product = db.get(Product, mapping.product_id)
    if product is None:
        product = db.execute(select(Product).where(Product.sku == norm_sku)).scalar_one_or_none()

    enrichment = enrich_specifications(
        explicit_specs=record.specifications,
        description=record.description,
        category_name=category.name,
    )

    attrs: Dict[str, Any] = dict(product.attributes) if product and isinstance(product.attributes, dict) else {}
    existing_specs = attrs.get("specifications") if isinstance(attrs.get("specifications"), dict) else {}
    merged_specs = dict(existing_specs)
    merged_specs.update(enrichment["specifications"])
    attrs["specifications"] = merged_specs
    if record.features:
        attrs["features"] = record.features
    attrs["missing_specifications"] = enrichment["missing_specifications"]
    attrs["completeness_score"] = enrichment["completeness_score"]
    attrs["source_provenance"] = record.source_provenance

    duplicate_candidate: Optional[Dict[str, Any]] = None
    action = "updated"

    if product is None:
        duplicate_candidate = _find_soft_duplicate_candidate(
            db,
            name=norm_name,
            brand=norm_brand,
            category_id=category.id,
        )
        if duplicate_candidate is not None:
            duplicate_candidate["incoming_sku"] = norm_sku
            duplicate_candidate["incoming_name"] = norm_name
            duplicate_candidate["incoming_external_id"] = record.external_product_id

        product = Product(
            sku=norm_sku,
            name=norm_name,
            brand=norm_brand,
            description=record.description,
            price=record.price,
            discount_price=record.discount_price,
            currency=record.currency,
            stock_quantity=record.stock_quantity,
            image_url=normalize_image_url(record.image_url),
            category_id=category.id,
            attributes=attrs,
            is_active=True,
        )
        db.add(product)
        db.flush()
        previous_price: Optional[Decimal] = None
        action = "created"
    else:
        previous_price = Decimal(str(product.price))
        product.name = norm_name
        product.brand = norm_brand or product.brand
        product.description = record.description
        product.category_id = category.id
        if is_authorized_source:
            product.price = record.price
            product.discount_price = record.discount_price
            product.stock_quantity = record.stock_quantity
        if record.image_url:
            product.image_url = normalize_image_url(record.image_url) or product.image_url
        product.attributes = attrs
        product.is_active = True

    if mapping is None:
        db.add(
            ProductExternalMapping(
                product_id=product.id,
                provider_key=provider_key,
                external_product_id=record.external_product_id,
                external_sku=norm_sku,
                source_provenance=record.source_provenance,
                last_imported_at=_utcnow(),
            )
        )
    else:
        mapping.external_sku = norm_sku
        mapping.source_provenance = record.source_provenance
        mapping.last_imported_at = _utcnow()

    _upsert_variants(db, product=product, record=record)

    db.add(
        ProductPriceObservation(
            product_id=product.id,
            price=record.price,
            previous_price=previous_price,
            discount_price=record.discount_price,
            currency=record.currency,
            stock_quantity=record.stock_quantity,
            availability_status="in_stock" if record.stock_quantity > 0 else "out_of_stock",
            source=record.source_provenance[:160],
            is_authorized_source=is_authorized_source,
            observed_at=_utcnow(),
        )
    )

    if record.review_data is not None and is_authorized_source:
        rev = db.execute(
            select(ProductReviewSummary).where(ProductReviewSummary.product_id == product.id)
        ).scalar_one_or_none()
        if rev is None:
            db.add(
                ProductReviewSummary(
                    product_id=product.id,
                    average_rating=record.review_data.average_rating,
                    review_count=record.review_data.review_count,
                    positive_themes=record.review_data.positive_themes,
                    negative_themes=record.review_data.negative_themes,
                    common_complaints=record.review_data.common_complaints,
                    verified_source=record.review_data.verified_source,
                    generated_summary=record.review_data.generated_summary,
                    reviewed_at=_utcnow(),
                )
            )
        else:
            rev.average_rating = record.review_data.average_rating
            rev.review_count = record.review_data.review_count
            rev.positive_themes = record.review_data.positive_themes
            rev.negative_themes = record.review_data.negative_themes
            rev.common_complaints = record.review_data.common_complaints
            rev.verified_source = record.review_data.verified_source
            rev.generated_summary = record.review_data.generated_summary
            rev.reviewed_at = _utcnow()

    return {"action": action, "duplicate_candidate": duplicate_candidate}


def import_catalog_records(
    db: Session,
    *,
    user: User,
    provider_key: str,
    raw_payload: bytes | str | Dict[str, Any] | List[Dict[str, Any]],
    source_name: str,
    is_authorized_source: bool = True,
    index_manager: Optional[RagIndexManager] = None,
) -> CatalogImportJob:
    """Parse, validate, normalize, deduplicate, and import catalog records inside savepoints."""
    registry = get_catalog_provider_registry()
    provider = registry.get(provider_key)
    parsed = provider.parse_payload(raw_payload, source_name=source_name)

    created_count = 0
    updated_count = 0
    skipped_duplicates = 0
    error_report: List[Dict[str, Any]] = list(parsed.row_errors)
    duplicate_candidates: List[Dict[str, Any]] = []
    seen_skus_in_batch: set[str] = set()

    for idx, record in enumerate(parsed.records, start=1):
        norm_sku = normalize_sku(record.sku)
        if norm_sku in seen_skus_in_batch:
            skipped_duplicates += 1
            duplicate_candidates.append(
                {
                    "incoming_sku": norm_sku,
                    "incoming_name": record.name,
                    "reason": "duplicate_sku_within_import_batch",
                }
            )
            continue
        seen_skus_in_batch.add(norm_sku)

        try:
            with db.begin_nested():
                result = _upsert_single_record(
                    db,
                    provider_key=provider.provider_key,
                    record=record,
                    is_authorized_source=is_authorized_source,
                )
            if result["action"] == "created":
                created_count += 1
            else:
                updated_count += 1
            if result["duplicate_candidate"] is not None:
                duplicate_candidates.append(result["duplicate_candidate"])
        except Exception as exc:
            error_report.append(
                {
                    "row": idx,
                    "sku": norm_sku,
                    "error": sanitize_untrusted_text(str(exc))[:300],
                }
            )

    failed_count = len(error_report)
    if created_count == 0 and updated_count == 0 and failed_count > 0:
        job_status = "failed"
    elif failed_count > 0:
        job_status = "partial_failed"
    else:
        job_status = "completed"

    job = CatalogImportJob(
        user_id=user.id,
        provider_key=provider.provider_key,
        source_name=sanitize_untrusted_text(source_name)[:255] or "admin_upload",
        status=job_status,
        total_rows=parsed.total_rows,
        created_count=created_count,
        updated_count=updated_count,
        skipped_duplicates=skipped_duplicates,
        failed_count=failed_count,
        error_report=error_report or None,
        duplicate_candidates=duplicate_candidates or None,
    )
    db.add(job)
    db.add(
        AdminAuditLog(
            user_id=user.id,
            action="catalog_import",
            resource_type="catalog_import_job",
            resource_id=provider.provider_key,
            details={
                "source_name": job.source_name,
                "status": job.status,
                "created_count": created_count,
                "updated_count": updated_count,
                "failed_count": failed_count,
            },
        )
    )
    db.commit()
    db.refresh(job)

    if index_manager is not None and (created_count > 0 or updated_count > 0):
        try:
            index_manager.ensure_index_ready(db)
        except Exception as exc:
            logger.warning("rag_incremental_sync_after_import_failed error=%s", exc)

    logger.info(
        "catalog_import_completed provider=%s status=%s created=%d updated=%d failed=%d",
        provider.provider_key,
        job.status,
        created_count,
        updated_count,
        failed_count,
    )
    return job
