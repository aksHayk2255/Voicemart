"""Grounded AI & RAG product recommendation and explainability service."""

from decimal import Decimal
from functools import lru_cache
import logging
import re
from typing import Any, Dict, List, Optional
import uuid

from fastapi import status
from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.core.config import Settings, get_settings
from app.core.exceptions import AppException
from app.models.product import Category, Product
from app.models.user import User
from app.rag.rag_service import (
    GroundedEvidenceBundle,
    RagService,
    inspect_specification_coverage,
)
from app.rag.retrieval_service import RetrievedKnowledgeEvidence, RetrievedProductMatch
from app.schemas.product import ProductRead
from app.schemas.recommendation import (
    ProductExplanationResponse,
    RecommendationListResponse,
    RecommendationPreferencesRead,
    RecommendationSearchRequest,
    RecommendationSourceCitation,
    RecommendedProductRead,
    SimilarProductsResponse,
)
from app.services.gemini_service import GeminiService
from app.services.personalization_service import (
    get_recommendation_preferences,
    score_preference_alignment,
)

logger = logging.getLogger("app.services.recommendation")


@lru_cache(maxsize=1)
def get_shared_rag_service() -> RagService:
    """Process-wide cached RagService keeping persisted FAISS index warm across requests."""
    return RagService(settings=get_settings())


def _extract_query_spec_terms(query: str) -> List[str]:
    candidates = (
        "camera",
        "battery",
        "display",
        "ram",
        "ssd",
        "processor",
        "lumbar",
        "weight",
        "brightness",
        "ergonomic",
        "wireless",
        "microphone",
    )
    lower = query.lower()
    return [term for term in candidates if term in lower]


def _query_requests_missing_hardware_type(
    query: str,
    matches: List[RetrievedProductMatch],
    notices: List[str],
) -> Optional[str]:
    """Detect explicit hardware types (e.g., standalone phone) missing from catalog matches."""
    lower = query.lower()
    if re.search(r"\b(phone|smartphone|mobile\s+phone|handset)\b", lower):
        has_real_phone = any(
            (
                "phone" in m.product.name.lower()
                or "smartphone" in m.product.name.lower()
            )
            and "case" not in m.product.name.lower()
            and "cover" not in m.product.name.lower()
            for m in matches
        )
        if not has_real_phone:
            return (
                "No standalone smartphones matching your phone/camera/battery criteria are "
                "currently stocked in the VoiceMart catalog."
            )
    if any("not currently in the seeded catalog" in n.lower() for n in notices):
        return (
            "Requested device type is not currently stocked in the verified catalog; "
            "showing only related available accessories if applicable."
        )
    return None


def _build_sources_for_match(
    match: RetrievedProductMatch,
    *,
    fallback_sku: str,
) -> List[RecommendationSourceCitation]:
    sources: List[RecommendationSourceCitation] = [
        RecommendationSourceCitation(
            title=match.product.name,
            source=f"PostgreSQL Catalog ({fallback_sku})",
            source_type="verified_catalog",
            snippet=(
                f"{match.product.name} priced at ₹{match.product.effective_price}, "
                f"{match.product.availability_status} ({match.product.stock_quantity} in stock)."
            ),
        )
    ]
    seen = {sources[0].title}
    for ev in match.evidence:
        if ev.source_type == "verified_catalog" or ev.title in seen:
            continue
        seen.add(ev.title)
        sources.append(
            RecommendationSourceCitation(
                title=ev.title,
                source=ev.source,
                source_type=ev.source_type,  # type: ignore[arg-type]
                snippet=ev.snippet[:320],
            )
        )
    return sources


def _collect_limitations(
    match: RetrievedProductMatch,
    missing_specs: List[str],
) -> List[str]:
    limitations: List[str] = []
    for ev in match.evidence:
        for lim in ev.limitations:
            if lim and lim not in limitations:
                limitations.append(lim)
    if not match.product.is_available:
        limitations.append("Currently out of stock in inventory.")
    if missing_specs:
        limitations.append(
            f"Catalog details unavailable for: {', '.join(missing_specs)}."
        )
    return limitations[:4]


def _pick_alternatives(
    current: RetrievedProductMatch,
    all_matches: List[RetrievedProductMatch],
    db: Session,
    *,
    budget: Optional[Decimal] = None,
) -> List[ProductRead]:
    alts: List[ProductRead] = []
    seen = {current.product.id}
    for other in all_matches:
        if other.product.id in seen:
            continue
        if not other.product.is_available:
            continue
        if budget is not None and other.product.effective_price > budget:
            continue
        seen.add(other.product.id)
        alts.append(other.product)
        if len(alts) >= 3:
            return alts

    # Fall back to same-category affordable in-stock items from PostgreSQL
    if current.product.category_id:
        stmt = (
            select(Product)
            .options(selectinload(Product.category))
            .where(
                Product.is_active.is_(True),
                Product.stock_quantity > 0,
                Product.category_id == current.product.category_id,
                Product.id != current.product.id,
            )
            .order_by(Product.price.asc())
            .limit(4)
        )
        for row in db.scalars(stmt).all():
            if row.id in seen:
                continue
            if budget is not None and row.effective_price > budget:
                continue
            seen.add(row.id)
            alts.append(ProductRead.model_validate(row))
            if len(alts) >= 3:
                break
    return alts


def _format_deterministic_summary(
    *,
    query: Optional[str],
    items: List[RecommendedProductRead],
    notices: List[str],
    budget: Optional[Decimal] = None,
) -> str:
    if not items:
        if notices:
            return " ".join(notices)
        return (
            "No stocked products in the VoiceMart catalog matched your requirements"
            + (f" under ₹{budget}." if budget is not None else ".")
        )

    lead = items[0]
    count_word = "product" if len(items) == 1 else "products"
    summary_parts = [
        f"I found {len(items)} {count_word} matching your requirements."
        if query
        else f"Top {len(items)} personalized {count_word} from our catalog:"
    ]
    budget_note = (
        " It fits within your budget."
        if budget is not None and lead.current_price <= budget
        else ""
    )
    missing_note = (
        f" However, {', '.join(lead.missing_specifications[:2])} details are unavailable in the catalog."
        if lead.missing_specifications
        else ""
    )
    summary_parts.append(
        f"The first option is {lead.product_name} at ₹{lead.current_price} ({lead.availability})."
        f"{budget_note}{missing_note}"
    )
    if lead.match_reason:
        summary_parts.append(lead.match_reason)
    return " ".join(summary_parts).strip()


def _assemble_recommendation_item(
    *,
    match: RetrievedProductMatch,
    bundle: GroundedEvidenceBundle,
    all_matches: List[RetrievedProductMatch],
    db: Session,
    rag: RagService,
    query: Optional[str],
    budget: Optional[Decimal],
    pref_notes: List[str],
    personalization_applied: bool,
) -> RecommendedProductRead:
    pid_str = str(match.product.id)
    verified_specs = bundle.verified_specs_by_product.get(pid_str) or {}
    missing_specs = bundle.missing_specs_by_product.get(pid_str) or []
    limitations = _collect_limitations(match, missing_specs)
    sources = _build_sources_for_match(match, fallback_sku=match.product.sku)
    alternatives = _pick_alternatives(match, all_matches, db, budget=budget)

    reason_bits: List[str] = []
    if query:
        reason_bits.append(f"Semantically matched '{query}' ({match.retrieval_source})")
    if budget is not None:
        if match.product.effective_price <= budget:
            reason_bits.append(f"within your ₹{budget} budget")
        else:
            reason_bits.append(f"exceeds your ₹{budget} budget")
    for ev in match.evidence:
        if ev.use_cases:
            reason_bits.append(f"suited for {ev.use_cases[0].lower()}")
            break
    if pref_notes:
        reason_bits.extend(pref_notes[:2])
    if not reason_bits:
        reason_bits.append(f"verified {match.product.availability_status.lower()} catalog item")

    match_reason = "; ".join(reason_bits).capitalize() + "."
    return RecommendedProductRead(
        product=match.product,
        product_id=match.product.id,
        product_name=match.product.name,
        current_price=match.product.effective_price,
        availability=match.product.availability_status,
        relevant_specifications=verified_specs,
        missing_specifications=missing_specs,
        match_reason=match_reason,
        known_limitations=limitations,
        alternatives=alternatives,
        sources=sources,
        confidence=rag.evidence_confidence(match),  # type: ignore[arg-type]
        similarity_score=round(match.score, 4),
        personalization_applied=personalization_applied,
    )


def get_personalized_recommendations(
    db: Session,
    *,
    user: User,
    limit: int = 6,
    category_id: Optional[uuid.UUID] = None,
    budget: Optional[Decimal] = None,
    rag_service: Optional[RagService] = None,
    gemini_service: Optional[GeminiService] = None,
) -> RecommendationListResponse:
    """Return personalized PostgreSQL-backed recommendations honoring user isolation."""
    rag = rag_service or get_shared_rag_service()
    prefs: RecommendationPreferencesRead = get_recommendation_preferences(db, user_id=user.id)
    effective_budget = budget if budget is not None else (
        prefs.typical_budget if prefs.personalization_enabled else None
    )

    # Build a grounded semantic query from explicit preferences/order signals if available
    query_terms: List[str] = []
    if prefs.personalization_enabled:
        query_terms.extend(prefs.preferred_categories[:3])
        query_terms.extend(prefs.preferred_brands[:2])
        query_terms.extend(prefs.contextual_signals.purchased_categories[:2])
        query_terms.extend(prefs.contextual_signals.previously_viewed_categories[:2])
        use_cases = (prefs.explicit_preferences or {}).get("use_cases")
        if isinstance(use_cases, list):
            query_terms.extend(str(u) for u in use_cases[:3])

    effective_query = " ".join(query_terms).strip() or "featured accessible laptop ergonomic study chair warm lamp"

    bundle = rag.search_grounded_evidence(
        db,
        query=effective_query,
        top_k=max(limit * 2, 10),
        category_id=str(category_id) if category_id else None,
        max_price=effective_budget,
        in_stock_only=True,
    )

    # Re-rank grounded matches using non-sensitive user preferences
    ranked: List[tuple[float, RetrievedProductMatch, List[str]]] = []
    for match in bundle.retrieval.matches:
        boost, notes = score_preference_alignment(prefs, match.product)
        combined = match.score + boost + (0.04 if match.product.is_featured else 0.0)
        ranked.append((combined, match, notes))
    ranked.sort(key=lambda row: row[0], reverse=True)

    # If budget filter eliminated everything, surface lower-priced alternatives cleanly
    notices: List[str] = []
    alt_pool: List[ProductRead] = []
    if not ranked and effective_budget is not None:
        fallback_rows = db.scalars(
            select(Product)
            .options(selectinload(Product.category))
            .where(Product.is_active.is_(True), Product.stock_quantity > 0)
            .order_by(Product.price.asc())
            .limit(4)
        ).all()
        alt_pool = [ProductRead.model_validate(r) for r in fallback_rows]
        notices.append(
            f"No stocked matches fit under your ₹{effective_budget} budget; lowest-priced alternatives are listed."
        )

    all_matches = [row[1] for row in ranked]
    items: List[RecommendedProductRead] = []
    for _, match, notes in ranked[:limit]:
        items.append(
            _assemble_recommendation_item(
                match=match,
                bundle=bundle,
                all_matches=all_matches,
                db=db,
                rag=rag,
                query=None,
                budget=effective_budget,
                pref_notes=notes,
                personalization_applied=bool(notes),
            )
        )

    explanation = _format_deterministic_summary(
        query=None,
        items=items,
        notices=notices,
        budget=effective_budget,
    )
    explanation_source = "deterministic_grounded"
    if gemini_service is not None and items and gemini_service._settings.is_gemini_configured:
        try:
            explanation = gemini_service.compose_recommendation_explanation(
                user_query=f"Personalized recommendations ({effective_query})",
                language=user.preference.preferred_language if user.preference else "en-IN",
                recommendations_payload=[
                    {
                        "name": it.product_name,
                        "price_inr": str(it.current_price),
                        "availability": it.availability,
                        "specifications": it.relevant_specifications,
                        "missing_specifications": it.missing_specifications,
                        "untrusted_evidence_snippets": [s.snippet for s in it.sources],
                    }
                    for it in items[:3]
                ],
                general_notices=notices,
            )
            explanation_source = "gemini"
        except AppException as exc:
            logger.warning("Gemini personalized explanation fallback: %s", exc.error_code)

    return RecommendationListResponse(
        query=None,
        items=items,
        alternatives=alt_pool,
        general_notices=notices,
        retrieval_source=(
            "faiss" if bundle.retrieval.retrieval_source == "faiss" else "preference_ranking"
        ),
        explanation=explanation,
        explanation_source=explanation_source,  # type: ignore[arg-type]
        personalization_used=bool(prefs.personalization_enabled and query_terms),
        total=len(items),
    )


def search_recommendations(
    db: Session,
    *,
    user: User,
    payload: RecommendationSearchRequest,
    rag_service: Optional[RagService] = None,
    gemini_service: Optional[GeminiService] = None,
) -> RecommendationListResponse:
    """Execute semantic RAG + budget + personalization recommendation search."""
    rag = rag_service or get_shared_rag_service()
    prefs = get_recommendation_preferences(db, user_id=user.id)
    use_prefs = payload.use_personalization and prefs.personalization_enabled

    requested_terms = _extract_query_spec_terms(payload.query)
    budget = payload.budget if payload.budget is not None else (
        prefs.typical_budget if use_prefs and "prefer" in payload.query.lower() else None
    )

    # First check un-budgeted matches so over-budget requests can suggest cheaper DB alternatives
    raw_bundle = rag.search_grounded_evidence(
        db,
        query=payload.query,
        requested_terms=requested_terms,
        top_k=max(payload.limit * 3, 12),
        category_id=str(payload.category_id) if payload.category_id else None,
        category_name=payload.category_name,
        in_stock_only=payload.in_stock_only,
    )

    notices: List[str] = [
        ev.snippet
        for ev in raw_bundle.retrieval.general_knowledge
        if ev.snippet
    ]

    # Guard against returning unrelated accessories when a whole device category (e.g. phone) is missing
    missing_hw_notice = _query_requests_missing_hardware_type(
        payload.query,
        raw_bundle.retrieval.matches,
        notices,
    )
    if missing_hw_notice:
        alt_products = [m.product for m in raw_bundle.retrieval.matches[:3]]
        notices.insert(0, missing_hw_notice)
        return RecommendationListResponse(
            query=payload.query,
            items=[],
            alternatives=alt_products,
            general_notices=list(dict.fromkeys(notices)),
            retrieval_source=raw_bundle.retrieval.retrieval_source,  # type: ignore[arg-type]
            explanation=missing_hw_notice,
            explanation_source="deterministic_grounded",
            personalization_used=use_prefs,
            total=0,
        )

    brand_filter = payload.brand.strip().lower() if payload.brand else None
    filtered: List[tuple[float, RetrievedProductMatch, List[str]]] = []
    over_budget_alternatives: List[ProductRead] = []

    for match in raw_bundle.retrieval.matches:
        if brand_filter and (match.product.brand or "").lower() != brand_filter:
            continue
        if budget is not None and match.product.effective_price > budget:
            over_budget_alternatives.append(match.product)
            continue
        boost, notes = score_preference_alignment(prefs, match.product) if use_prefs else (0.0, [])
        filtered.append((match.score + boost, match, notes))

    filtered.sort(key=lambda row: row[0], reverse=True)

    # Also gather affordable alternatives if budget excluded primary semantic matches
    if not filtered and budget is not None:
        cat_ids = {m.product.category_id for m in raw_bundle.retrieval.matches if m.product.category_id}
        alt_stmt = select(Product).options(selectinload(Product.category)).where(
            Product.is_active.is_(True),
            Product.stock_quantity > 0,
        )
        if cat_ids:
            alt_stmt = alt_stmt.where(Product.category_id.in_(cat_ids))
        for p in db.scalars(alt_stmt.order_by(Product.price.asc()).limit(5)).all():
            if p.effective_price <= budget:
                over_budget_alternatives.append(ProductRead.model_validate(p))
        notices.append(
            f"No matching product fits under ₹{budget}; lower-priced or closely related catalog options are shown."
        )

    all_matches = [row[1] for row in filtered]
    items: List[RecommendedProductRead] = []
    for _, match, notes in filtered[: payload.limit]:
        items.append(
            _assemble_recommendation_item(
                match=match,
                bundle=raw_bundle,
                all_matches=all_matches,
                db=db,
                rag=rag,
                query=payload.query,
                budget=budget,
                pref_notes=notes,
                personalization_applied=bool(notes),
            )
        )

    explanation = _format_deterministic_summary(
        query=payload.query,
        items=items,
        notices=notices,
        budget=budget,
    )
    explanation_source = "deterministic_grounded"

    if gemini_service is not None and items and gemini_service._settings.is_gemini_configured:
        try:
            explanation = gemini_service.compose_recommendation_explanation(
                user_query=payload.query,
                language=user.preference.preferred_language if user.preference else "en-IN",
                recommendations_payload=[
                    {
                        "name": it.product_name,
                        "price_inr": str(it.current_price),
                        "availability": it.availability,
                        "specifications": it.relevant_specifications,
                        "missing_specifications": it.missing_specifications,
                        "limitations": it.known_limitations,
                        "untrusted_evidence_snippets": [s.snippet for s in it.sources],
                    }
                    for it in items[:3]
                ],
                general_notices=notices,
            )
            explanation_source = "gemini"
        except AppException as exc:
            logger.warning("Gemini search explanation fallback (%s)", exc.error_code)

    return RecommendationListResponse(
        query=payload.query,
        items=items,
        alternatives=over_budget_alternatives[:4],
        general_notices=list(dict.fromkeys(notices)),
        retrieval_source=raw_bundle.retrieval.retrieval_source,  # type: ignore[arg-type]
        explanation=explanation,
        explanation_source=explanation_source,  # type: ignore[arg-type]
        personalization_used=use_prefs,
        total=len(items),
    )


def explain_product_recommendation(
    db: Session,
    *,
    user: User,
    product_id: uuid.UUID,
    query: Optional[str] = None,
    rag_service: Optional[RagService] = None,
    gemini_service: Optional[GeminiService] = None,
) -> ProductExplanationResponse:
    """Return grounded factual explanation + missing spec disclosure for one catalog product."""
    product = db.scalar(
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.id == product_id, Product.is_active.is_(True))
    )
    if product is None:
        raise AppException(
            message="Product not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="product_not_found",
        )

    rag = rag_service or get_shared_rag_service()
    requested_terms = _extract_query_spec_terms(query or "")
    bundle = rag.search_grounded_evidence(
        db,
        query=query or product.name,
        requested_terms=requested_terms,
        product_id=str(product.id),
        top_k=4,
        similarity_threshold=0.0,
    )

    product_read = ProductRead.model_validate(product)
    match = next(
        (m for m in bundle.retrieval.matches if m.product.id == product.id),
        RetrievedProductMatch(
            product=product_read,
            score=0.5,
            retrieval_source="postgres_fallback",
            evidence=[],
        ),
    )
    verified_specs, missing_specs = inspect_specification_coverage(
        product_read,
        requested_terms=requested_terms,
    )
    limitations = _collect_limitations(match, missing_specs)
    sources = _build_sources_for_match(match, fallback_sku=product.sku)
    similar = get_similar_products(db, product_id=product.id, limit=3, rag_service=rag).items

    prefs = get_recommendation_preferences(db, user_id=user.id)
    _, pref_notes = score_preference_alignment(prefs, product_read)

    reason_bits = [f"{product.name} ({product.brand or 'Catalog'}) is priced at ₹{product.effective_price} and is currently {product.availability_status}."]
    for ev in match.evidence:
        if ev.advantages:
            reason_bits.append("Verified strengths: " + "; ".join(ev.advantages[:2]) + ".")
            break
    if pref_notes:
        reason_bits.append("Personalization fit: " + ", ".join(pref_notes) + ".")
    if missing_specs:
        reason_bits.append(
            f"Note: {', '.join(missing_specs)} specifications are unavailable in the catalog."
        )
    why_text = " ".join(reason_bits)
    explanation_source = "deterministic_grounded"

    if gemini_service is not None and gemini_service._settings.is_gemini_configured:
        try:
            why_text = gemini_service.compose_recommendation_explanation(
                user_query=query or f"Why recommend {product.name}?",
                language=user.preference.preferred_language if user.preference else "en-IN",
                recommendations_payload=[
                    {
                        "name": product.name,
                        "price_inr": str(product.effective_price),
                        "availability": product.availability_status,
                        "specifications": verified_specs,
                        "missing_specifications": missing_specs,
                        "limitations": limitations,
                        "untrusted_evidence_snippets": [s.snippet for s in sources],
                    }
                ],
            )
            explanation_source = "gemini"
        except AppException:
            pass

    return ProductExplanationResponse(
        product=product_read,
        product_id=product.id,
        product_name=product.name,
        current_price=product.effective_price,
        availability=product.availability_status,
        summary=product.spoken_summary or product.description,
        why_recommended=why_text,
        relevant_specifications=verified_specs,
        missing_specifications=missing_specs,
        known_limitations=limitations,
        sources=sources,
        alternatives=similar,
        confidence=rag.evidence_confidence(match),  # type: ignore[arg-type]
        explanation_source=explanation_source,  # type: ignore[arg-type]
    )


def get_similar_products(
    db: Session,
    *,
    product_id: uuid.UUID,
    limit: int = 5,
    rag_service: Optional[RagService] = None,
) -> SimilarProductsResponse:
    """Find semantically similar PostgreSQL catalog products using FAISS excluding the source item."""
    source_prod = db.scalar(
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.id == product_id, Product.is_active.is_(True))
    )
    if source_prod is None:
        raise AppException(
            message="Product not found.",
            status_code=status.HTTP_404_NOT_FOUND,
            error_code="product_not_found",
        )

    rag = rag_service or get_shared_rag_service()
    query_text = f"{source_prod.name} {source_prod.brand or ''} {source_prod.description}"
    bundle = rag.search_grounded_evidence(
        db,
        query=query_text,
        top_k=limit,
        category_id=str(source_prod.category_id) if source_prod.category_id else None,
        exclude_product_id=str(source_prod.id),
    )

    items = [m.product for m in bundle.retrieval.matches[:limit]]
    return SimilarProductsResponse(
        source_product_id=source_prod.id,
        items=items,
        retrieval_source=bundle.retrieval.retrieval_source,  # type: ignore[arg-type]
    )
