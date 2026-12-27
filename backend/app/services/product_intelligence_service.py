"""Business services for catalog enrichment, price history, freshness, comparisons, and admin reporting."""

from datetime import datetime, timezone
from decimal import Decimal
import logging
from typing import Any, Dict, List, Optional
import uuid

from fastapi import status
from sqlalchemy import desc, select
from sqlalchemy.orm import Session, selectinload

from app.core.config import Settings, get_settings
from app.core.exceptions import AppException
from app.integrations.catalog.enrichment import (
    enrich_specifications,
    evaluate_product_data_quality,
)
from app.integrations.catalog.normalization import (
    normalize_brand,
    normalize_sku,
    slugify,
)
from app.integrations.catalog.sync_service import get_rag_sync_health, list_catalog_sources
from app.integrations.catalog.provider_registry import get_catalog_provider_registry
from app.models.catalog_intelligence import (
    AdminAuditLog,
    Brand,
    CatalogImportJob,
    ProductPriceObservation,
    ProductReviewSummary,
    ProductVariant,
)
from app.models.product import Product
from app.models.user import User
from app.rag.index_manager import RagIndexManager
from app.schemas.catalog_intelligence import (
    BrandCreate,
    CatalogSourceRead,
    CatalogSyncStatusResponse,
    DataQualityReportResponse,
    DuplicateCandidateReportResponse,
    PriceFreshnessRead,
    PriceObservationRead,
    ProductCompareEntry,
    ProductComparisonMatrixResponse,
    ProductIntelligenceResponse,
    ProductPriceHistoryResponse,
    ProductVariantCreate,
    ProductVariantRead,
    ProductVariantUpdate,
    RagSyncHealthRead,
    ReviewSummaryRead,
)

logger = logging.getLogger("app.services.product_intelligence")


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _as_utc(dt: Optional[datetime]) -> Optional[datetime]:
    if dt is None:
        return None
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


def _load_product_or_404(db: Session, product_id: uuid.UUID) -> Product:
    product = db.execute(
        select(Product)
        .options(
            selectinload(Product.category),
            selectinload(Product.variants),
            selectinload(Product.review_summary),
        )
        .where(Product.id == product_id)
    ).scalar_one_or_none()
    if product is None or not product.is_active:
        raise AppException(
            message="Product not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="product_not_found",
        )
    return product


def log_admin_action(
    db: Session,
    *,
    user: User,
    action: str,
    target_type: str,
    target_id: Optional[str] = None,
    details: Optional[Dict[str, Any]] = None,
) -> None:
    db.add(
        AdminAuditLog(
            user_id=user.id,
            action=action,
            resource_type=target_type,
            resource_id=target_id,
            details=details,
        )
    )


def list_brands(db: Session) -> List[Brand]:
    return list(db.execute(select(Brand).where(Brand.is_active.is_(True)).order_by(Brand.name.asc())).scalars().all())


def create_brand(db: Session, *, payload: BrandCreate, user: User) -> Brand:
    canonical = normalize_brand(payload.name) or payload.name.strip()
    brand_slug = slugify(canonical)
    existing = db.execute(
        select(Brand).where((Brand.slug == brand_slug) | (Brand.name.ilike(canonical)))
    ).scalar_one_or_none()
    if existing is not None:
        raise AppException(
            message=f"Brand '{canonical}' already exists.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="brand_conflict",
        )
    brand = Brand(name=canonical, slug=brand_slug, description=payload.description, is_active=True)
    db.add(brand)
    log_admin_action(db, user=user, action="create_brand", target_type="brand", target_id=brand_slug)
    db.commit()
    db.refresh(brand)
    return brand


def list_product_variants(db: Session, product_id: uuid.UUID) -> List[ProductVariant]:
    _load_product_or_404(db, product_id)
    return list(
        db.execute(
            select(ProductVariant)
            .where(ProductVariant.product_id == product_id, ProductVariant.is_active.is_(True))
            .order_by(ProductVariant.price.asc())
        ).scalars().all()
    )


def create_product_variant(
    db: Session,
    *,
    product_id: uuid.UUID,
    payload: ProductVariantCreate,
    user: User,
) -> ProductVariant:
    product = _load_product_or_404(db, product_id)
    norm_sku = normalize_sku(payload.sku)
    existing = db.execute(select(ProductVariant).where(ProductVariant.sku == norm_sku)).scalar_one_or_none()
    if existing is not None:
        raise AppException(
            message=f"Variant SKU '{norm_sku}' already exists.",
            status_code=status.HTTP_409_CONFLICT,
            error_code="variant_sku_conflict",
        )
    if payload.discount_price is not None and payload.discount_price > payload.price:
        raise AppException(
            message="Variant discount price cannot exceed regular price.",
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            error_code="invalid_variant_discount",
        )
    variant = ProductVariant(
        product_id=product.id,
        sku=norm_sku,
        variant_name=payload.variant_name.strip(),
        color=payload.color,
        size=payload.size,
        attributes=payload.attributes,
        price=payload.price,
        discount_price=payload.discount_price,
        stock_quantity=payload.stock_quantity,
        is_active=True,
    )
    db.add(variant)
    log_admin_action(
        db,
        user=user,
        action="create_variant",
        target_type="product_variant",
        target_id=norm_sku,
        details={"product_id": str(product.id)},
    )
    db.commit()
    db.refresh(variant)
    return variant


def update_product_variant(
    db: Session,
    *,
    variant_id: uuid.UUID,
    payload: ProductVariantUpdate,
    user: User,
) -> ProductVariant:
    variant = db.get(ProductVariant, variant_id)
    if variant is None:
        raise AppException(
            message="Product variant not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="variant_not_found",
        )
    updates = payload.model_dump(exclude_unset=True)
    for key, val in updates.items():
        setattr(variant, key, val)
    if variant.discount_price is not None and variant.discount_price > variant.price:
        raise AppException(
            message="Variant discount price cannot exceed regular price.",
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            error_code="invalid_variant_discount",
        )
    log_admin_action(
        db,
        user=user,
        action="update_variant",
        target_type="product_variant",
        target_id=variant.sku,
    )
    db.commit()
    db.refresh(variant)
    return variant


def record_price_observation(
    db: Session,
    *,
    product: Product,
    source: str,
    previous_price: Optional[Decimal] = None,
    is_authorized: bool = True,
) -> ProductPriceObservation:
    """Persist an immutable time-stamped price/stock snapshot separated from Product.price."""
    obs = ProductPriceObservation(
        product_id=product.id,
        price=product.price,
        previous_price=previous_price,
        discount_price=product.discount_price,
        currency=product.currency,
        stock_quantity=product.stock_quantity,
        availability_status=product.availability_status,
        source=source[:160],
        is_authorized_source=is_authorized,
        observed_at=_utcnow(),
    )
    db.add(obs)
    return obs


def compute_freshness(
    latest_obs: Optional[ProductPriceObservation],
    *,
    settings: Optional[Settings] = None,
) -> PriceFreshnessRead:
    """Compute whether latest observation is within configured TTL; never claim stale data is live."""
    cfg = settings or get_settings()
    ttl = max(1, cfg.price_freshness_ttl_minutes)
    if latest_obs is None:
        return PriceFreshnessRead(
            status="unverified",
            is_fresh=False,
            is_live_claim_allowed=False,
            age_minutes=None,
            ttl_minutes=ttl,
            last_observed_at=None,
            source=None,
            notice="No timestamped price observation recorded yet; catalog baseline price shown.",
        )

    obs_time = _as_utc(latest_obs.observed_at) or _utcnow()
    age_minutes = max(0, int((_utcnow() - obs_time).total_seconds() // 60))
    is_fresh = age_minutes <= ttl and latest_obs.is_authorized_source
    if is_fresh:
        return PriceFreshnessRead(
            status="fresh",
            is_fresh=True,
            is_live_claim_allowed=True,
            age_minutes=age_minutes,
            ttl_minutes=ttl,
            last_observed_at=obs_time,
            source=latest_obs.source,
            notice=f"Observed {age_minutes} minute(s) ago from authorized source ({latest_obs.source}).",
        )
    reason = "unauthorized source" if not latest_obs.is_authorized_source else f"older than {ttl} minutes ({age_minutes}m ago)"
    return PriceFreshnessRead(
        status="stale",
        is_fresh=False,
        is_live_claim_allowed=False,
        age_minutes=age_minutes,
        ttl_minutes=ttl,
        last_observed_at=obs_time,
        source=latest_obs.source,
        notice=f"Price observation is stale ({reason}); not claiming live market pricing.",
    )


def get_price_history_and_freshness(
    db: Session,
    *,
    product_id: uuid.UUID,
    settings: Optional[Settings] = None,
) -> ProductPriceHistoryResponse:
    product = _load_product_or_404(db, product_id)
    observations = list(
        db.execute(
            select(ProductPriceObservation)
            .where(ProductPriceObservation.product_id == product.id)
            .order_by(desc(ProductPriceObservation.observed_at))
            .limit(30)
        ).scalars().all()
    )
    latest = observations[0] if observations else None
    freshness = compute_freshness(latest, settings=settings)

    prev_price = latest.previous_price if latest and latest.previous_price is not None else None
    if prev_price is None and len(observations) > 1:
        prev_price = observations[1].price

    discount_amount = (
        (product.price - product.discount_price)
        if product.discount_price is not None and product.discount_price < product.price
        else None
    )
    price_change = (product.price - prev_price) if prev_price is not None else None

    return ProductPriceHistoryResponse(
        product_id=product.id,
        product_name=product.name,
        current_price=product.price,
        effective_price=product.effective_price,
        previous_price=prev_price,
        discount_amount=discount_amount,
        price_change=price_change,
        currency=product.currency,
        availability_status=product.availability_status,
        freshness=freshness,
        observations=[PriceObservationRead.model_validate(o) for o in observations],
    )


def get_review_analysis(db: Session, *, product_id: uuid.UUID) -> ReviewSummaryRead:
    product = _load_product_or_404(db, product_id)
    rev = product.review_summary
    if rev is None or rev.review_count == 0:
        return ReviewSummaryRead(
            product_id=product.id,
            has_verified_reviews=False,
            data_status="unavailable",
            average_rating=None,
            review_count=0,
            notice="No verified customer review analytics are stored for this product.",
        )
    return ReviewSummaryRead(
        product_id=product.id,
        has_verified_reviews=True,
        data_status="verified_source",
        average_rating=rev.average_rating,
        review_count=rev.review_count,
        positive_themes=list(rev.positive_themes or []),
        negative_themes=list(rev.negative_themes or []),
        common_complaints=list(rev.common_complaints or []),
        verified_source=rev.verified_source,
        generated_summary=rev.generated_summary,
        reviewed_at=_as_utc(rev.reviewed_at),
        notice=f"Verified review analytics sourced from {rev.verified_source} ({rev.review_count} reviews).",
    )


def _extract_product_intelligence_bits(product: Product) -> Dict[str, Any]:
    attrs = product.attributes if isinstance(product.attributes, dict) else {}
    raw_specs = attrs.get("specifications") if isinstance(attrs.get("specifications"), dict) else {}
    features = [str(f) for f in (attrs.get("features") or [])] if isinstance(attrs.get("features"), list) else []
    cat_name = product.category.name if product.category else None
    enriched = enrich_specifications(
        explicit_specs=raw_specs,
        description=product.description,
        category_name=cat_name,
    )
    limitations: List[str] = []
    if not product.is_available:
        limitations.append("Currently out of stock")
    if enriched["missing_specifications"]:
        limitations.append(
            f"Missing specification details: {', '.join(enriched['missing_specifications'][:4])}"
        )
    return {
        "enriched": enriched,
        "features": features,
        "limitations": limitations,
        "source_provenance": str(attrs.get("source_provenance") or "postgresql_authoritative_catalog"),
    }


def get_product_intelligence(
    db: Session,
    *,
    product_id: uuid.UUID,
    settings: Optional[Settings] = None,
) -> ProductIntelligenceResponse:
    product = _load_product_or_404(db, product_id)
    bits = _extract_product_intelligence_bits(product)
    enriched = bits["enriched"]
    latest_obs = db.execute(
        select(ProductPriceObservation)
        .where(ProductPriceObservation.product_id == product.id)
        .order_by(desc(ProductPriceObservation.observed_at))
        .limit(1)
    ).scalar_one_or_none()
    freshness = compute_freshness(latest_obs, settings=settings)
    rev = get_review_analysis(db, product_id=product.id)

    active_variants = [
        ProductVariantRead.model_validate(v)
        for v in (product.variants or [])
        if v.is_active
    ]

    return ProductIntelligenceResponse(
        product_id=product.id,
        sku=product.sku,
        name=product.name,
        brand=product.brand,
        category=product.category.name if product.category else None,
        price=product.price,
        effective_price=product.effective_price,
        discount_price=product.discount_price,
        availability_status=product.availability_status,
        stock_quantity=product.stock_quantity,
        source_provenance=bits["source_provenance"],
        specifications=enriched["specifications"],
        missing_specifications=enriched["missing_specifications"],
        completeness_score=enriched["completeness_score"],
        features=bits["features"],
        known_limitations=bits["limitations"],
        variants=active_variants,
        freshness=freshness,
        review_summary=rev,
    )


def compare_products_detailed(
    db: Session,
    *,
    product_ids: List[uuid.UUID],
    budget: Optional[Decimal] = None,
    settings: Optional[Settings] = None,
) -> ProductComparisonMatrixResponse:
    """Build side-by-side specification, price, freshness, and availability matrix grounded in DB."""
    unique_ids = list(dict.fromkeys(product_ids))
    if len(unique_ids) < 2:
        raise AppException(
            message="Provide at least two distinct products to compare.",
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            error_code="insufficient_compare_products",
        )

    entries: List[ProductCompareEntry] = []
    all_spec_keys: List[str] = []
    best_candidate: Optional[ProductCompareEntry] = None

    for pid in unique_ids:
        product = _load_product_or_404(db, pid)
        bits = _extract_product_intelligence_bits(product)
        specs = {str(k): str(v) for k, v in bits["enriched"]["specifications"].items()}
        for k in specs:
            if k not in all_spec_keys:
                all_spec_keys.append(k)

        latest_obs = db.execute(
            select(ProductPriceObservation)
            .where(ProductPriceObservation.product_id == product.id)
            .order_by(desc(ProductPriceObservation.observed_at))
            .limit(1)
        ).scalar_one_or_none()
        freshness = compute_freshness(latest_obs, settings=settings)

        discount_savings = (
            (product.price - product.effective_price)
            if product.effective_price < product.price
            else Decimal("0.00")
        )
        budget_fit: Optional[str] = None
        if budget is not None:
            budget_fit = "within_budget" if product.effective_price <= budget else "over_budget"

        rev = product.review_summary
        entry = ProductCompareEntry(
            product_id=product.id,
            sku=product.sku,
            name=product.name,
            brand=product.brand,
            category=product.category.name if product.category else None,
            price=product.price,
            effective_price=product.effective_price,
            discount_savings=discount_savings,
            availability_status=product.availability_status,
            stock_quantity=product.stock_quantity,
            budget_fit=budget_fit,
            specifications=specs,
            missing_specifications=bits["enriched"]["missing_specifications"],
            features=bits["features"],
            known_limitations=bits["limitations"],
            freshness=freshness,
            verified_rating=rev.average_rating if rev else None,
            verified_review_count=rev.review_count if rev else 0,
        )
        entries.append(entry)

    in_stock_entries = [e for e in entries if e.stock_quantity > 0]
    pool = in_stock_entries or entries
    best_candidate = min(pool, key=lambda e: e.effective_price)

    cheapest = min(entries, key=lambda e: e.effective_price)
    priciest = max(entries, key=lambda e: e.effective_price)
    spread = priciest.effective_price - cheapest.effective_price
    summary = (
        f"Compared {len(entries)} products. "
        f"{best_candidate.name} offers the best available entry price at INR {best_candidate.effective_price:,.0f}"
        f"{' (within budget)' if best_candidate.budget_fit == 'within_budget' else ''}. "
        f"Price spread across options is INR {spread:,.0f}."
    )

    return ProductComparisonMatrixResponse(
        compared_count=len(entries),
        budget=budget,
        spec_keys=all_spec_keys,
        entries=entries,
        best_value_product_id=best_candidate.product_id if best_candidate else None,
        summary=summary,
    )


def get_catalog_quality_report(db: Session) -> DataQualityReportResponse:
    products = list(
        db.execute(
            select(Product)
            .options(selectinload(Product.category))
            .where(Product.is_active.is_(True))
            .order_by(Product.name.asc())
        ).scalars().all()
    )
    items = [evaluate_product_data_quality(p) for p in products]
    avg_score = round(sum(i["completeness_score"] for i in items) / max(1, len(items)), 2)
    missing_specs_count = sum(1 for i in items if i["missing_specifications"])
    return DataQualityReportResponse(
        total_active_products=len(items),
        average_completeness=avg_score,
        items_missing_specs=missing_specs_count,
        items=items,
    )


def get_duplicate_review_candidates(db: Session) -> DuplicateCandidateReportResponse:
    jobs = list(
        db.execute(
            select(CatalogImportJob)
            .where(CatalogImportJob.duplicate_candidates.is_not(None))
            .order_by(desc(CatalogImportJob.created_at))
            .limit(20)
        ).scalars().all()
    )
    candidates: List[Dict[str, Any]] = []
    for job in jobs:
        for cand in job.duplicate_candidates or []:
            candidates.append(
                {
                    "job_id": str(job.id),
                    "provider_key": job.provider_key,
                    "source_name": job.source_name,
                    "detected_at": job.created_at.isoformat(),
                    **cand,
                }
            )
    return DuplicateCandidateReportResponse(
        total_jobs_with_candidates=len(jobs),
        candidates=candidates,
    )


def list_import_jobs(db: Session, *, limit: int = 30) -> List[CatalogImportJob]:
    return list(
        db.execute(select(CatalogImportJob).order_by(desc(CatalogImportJob.created_at)).limit(limit))
        .scalars()
        .all()
    )


def list_audit_logs(db: Session, *, limit: int = 50) -> List[AdminAuditLog]:
    return list(
        db.execute(select(AdminAuditLog).order_by(desc(AdminAuditLog.created_at)).limit(limit))
        .scalars()
        .all()
    )


def get_catalog_sync_status(
    db: Session,
    *,
    index_manager: RagIndexManager,
) -> CatalogSyncStatusResponse:
    providers = get_catalog_provider_registry().list_providers()
    sources = [CatalogSourceRead.model_validate(s) for s in list_catalog_sources(db)]
    health = get_rag_sync_health(db, index_manager=index_manager)
    return CatalogSyncStatusResponse(
        providers=providers,
        sources=sources,
        rag_health=RagSyncHealthRead(**health),
    )
