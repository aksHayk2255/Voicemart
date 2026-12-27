"""User-isolated non-sensitive personalization preferences and contextual order signals."""

from collections import Counter
from decimal import Decimal
from typing import List, Optional, Tuple
import uuid

from sqlalchemy import desc, select
from sqlalchemy.orm import Session, selectinload

from app.models.knowledge import UserRecommendationPreference
from app.models.product import Product
from app.models.shopping import Order, OrderItem
from app.schemas.product import ProductRead
from app.schemas.recommendation import (
    RecommendationContextualSignals,
    RecommendationPreferencesRead,
    RecommendationPreferencesUpdate,
)


def _clean_string_list(values: Optional[List[str]], *, max_len: int = 15) -> List[str]:
    if not values:
        return []
    seen: set[str] = set()
    cleaned: List[str] = []
    for raw in values:
        item = str(raw).strip()
        if not item:
            continue
        key = item.lower()
        if key in seen:
            continue
        seen.add(key)
        cleaned.append(item[:80])
        if len(cleaned) >= max_len:
            break
    return cleaned


def _compute_order_contextual_signals(
    db: Session,
    *,
    user_id: uuid.UUID,
    viewed_categories: List[str],
    personalization_enabled: bool,
) -> RecommendationContextualSignals:
    """Summarize non-sensitive purchase patterns strictly for the authenticated user."""
    if not personalization_enabled:
        return RecommendationContextualSignals()

    orders = db.scalars(
        select(Order)
        .options(
            selectinload(Order.items)
            .selectinload(OrderItem.product)
            .selectinload(Product.category)
        )
        .where(Order.user_id == user_id, Order.status != "cancelled")
        .order_by(desc(Order.created_at))
        .limit(20)
    ).all()

    cat_counts: Counter[str] = Counter()
    prod_counts: Counter[uuid.UUID] = Counter()
    totals: List[Decimal] = []

    for order in orders:
        if order.total_amount is not None:
            totals.append(Decimal(str(order.total_amount)))
        for item in order.items:
            prod_counts[item.product_id] += max(1, int(item.quantity or 1))
            if item.product and item.product.category:
                cat_counts[item.product.category.name] += max(1, int(item.quantity or 1))

    purchased_cats = [name for name, _ in cat_counts.most_common(5)]
    frequent_ids = [pid for pid, _ in prod_counts.most_common(5)]
    avg_total = (
        (sum(totals, Decimal("0.00")) / Decimal(len(totals))).quantize(Decimal("0.01"))
        if totals
        else None
    )
    return RecommendationContextualSignals(
        previously_viewed_categories=list(viewed_categories),
        purchased_categories=purchased_cats,
        frequently_purchased_product_ids=frequent_ids,
        observed_average_order_total=avg_total,
    )


def get_recommendation_preferences(
    db: Session,
    *,
    user_id: uuid.UUID,
) -> RecommendationPreferencesRead:
    """Retrieve or initialize user-scoped recommendation preferences + contextual order signals."""
    row = db.scalar(
        select(UserRecommendationPreference).where(
            UserRecommendationPreference.user_id == user_id
        )
    )
    if row is None:
        row = UserRecommendationPreference(
            user_id=user_id,
            preferred_categories=[],
            preferred_brands=[],
            previously_viewed_categories=[],
            explicit_preferences={},
            personalization_enabled=True,
        )
        db.add(row)
        db.commit()
        db.refresh(row)

    viewed = list(row.previously_viewed_categories or [])
    signals = _compute_order_contextual_signals(
        db,
        user_id=user_id,
        viewed_categories=viewed,
        personalization_enabled=bool(row.personalization_enabled),
    )
    return RecommendationPreferencesRead(
        user_id=row.user_id,
        preferred_categories=list(row.preferred_categories or []),
        preferred_brands=list(row.preferred_brands or []),
        typical_budget=row.typical_budget,
        min_price_preference=row.min_price_preference,
        max_price_preference=row.max_price_preference,
        explicit_preferences=dict(row.explicit_preferences or {}),
        personalization_enabled=bool(row.personalization_enabled),
        contextual_signals=signals,
        updated_at=row.updated_at,
    )


def update_recommendation_preferences(
    db: Session,
    *,
    user_id: uuid.UUID,
    payload: RecommendationPreferencesUpdate,
) -> RecommendationPreferencesRead:
    """Explicitly update non-sensitive shopping preferences saved by the user."""
    row = db.scalar(
        select(UserRecommendationPreference).where(
            UserRecommendationPreference.user_id == user_id
        )
    )
    if row is None:
        row = UserRecommendationPreference(user_id=user_id)
        db.add(row)

    if payload.preferred_categories is not None:
        row.preferred_categories = _clean_string_list(payload.preferred_categories, max_len=15)
    if payload.preferred_brands is not None:
        row.preferred_brands = _clean_string_list(payload.preferred_brands, max_len=20)
    if "typical_budget" in payload.model_fields_set:
        row.typical_budget = payload.typical_budget
    if "min_price_preference" in payload.model_fields_set:
        row.min_price_preference = payload.min_price_preference
    if "max_price_preference" in payload.model_fields_set:
        row.max_price_preference = payload.max_price_preference
    if payload.explicit_preferences is not None:
        # Filter to clean non-sensitive preference keys
        sanitized = {
            str(k)[:60]: v
            for k, v in payload.explicit_preferences.items()
            if str(k).lower() not in {"password", "token", "card", "bank", "ssn"}
        }
        row.explicit_preferences = sanitized
    if payload.personalization_enabled is not None:
        row.personalization_enabled = payload.personalization_enabled

    db.commit()
    db.refresh(row)
    return get_recommendation_preferences(db, user_id=user_id)


def reset_recommendation_preferences(
    db: Session,
    *,
    user_id: uuid.UUID,
) -> RecommendationPreferencesRead:
    """Reset explicit preferences and viewed-category history for a user."""
    row = db.scalar(
        select(UserRecommendationPreference).where(
            UserRecommendationPreference.user_id == user_id
        )
    )
    if row is not None:
        row.preferred_categories = []
        row.preferred_brands = []
        row.typical_budget = None
        row.min_price_preference = None
        row.max_price_preference = None
        row.previously_viewed_categories = []
        row.explicit_preferences = {}
        row.personalization_enabled = True
        db.commit()
        db.refresh(row)
    return get_recommendation_preferences(db, user_id=user_id)


def record_viewed_category(
    db: Session,
    *,
    user_id: uuid.UUID,
    category_name: str,
) -> None:
    """Append a non-sensitive viewed category hint if personalization is enabled."""
    clean = category_name.strip()
    if not clean or clean.lower() == "all":
        return

    row = db.scalar(
        select(UserRecommendationPreference).where(
            UserRecommendationPreference.user_id == user_id
        )
    )
    if row is None:
        row = UserRecommendationPreference(
            user_id=user_id,
            preferred_categories=[],
            preferred_brands=[],
            previously_viewed_categories=[clean],
            personalization_enabled=True,
        )
        db.add(row)
        db.commit()
        return

    if not row.personalization_enabled:
        return

    current = [c for c in (row.previously_viewed_categories or []) if c.lower() != clean.lower()]
    current.insert(0, clean)
    row.previously_viewed_categories = current[:8]
    db.commit()


def score_preference_alignment(
    prefs: RecommendationPreferencesRead,
    product: ProductRead,
) -> Tuple[float, List[str]]:
    """Compute transparent additive alignment boost and reasons without altering prices."""
    if not prefs.personalization_enabled:
        return 0.0, []

    boost = 0.0
    notes: List[str] = []
    cat_name = (product.category.name if product.category else "").strip()
    brand_name = (product.brand or "").strip()

    pref_cats = {c.lower() for c in prefs.preferred_categories}
    if cat_name and cat_name.lower() in pref_cats:
        boost += 0.14
        notes.append(f"matches your preferred category ({cat_name})")

    pref_brands = {b.lower() for b in prefs.preferred_brands}
    if brand_name and brand_name.lower() in pref_brands:
        boost += 0.12
        notes.append(f"matches your preferred brand ({brand_name})")

    viewed_cats = {c.lower() for c in prefs.contextual_signals.previously_viewed_categories}
    purchased_cats = {c.lower() for c in prefs.contextual_signals.purchased_categories}
    if cat_name and cat_name.lower() in purchased_cats and cat_name.lower() not in pref_cats:
        boost += 0.08
        notes.append(f"aligns with your recent {cat_name} purchases")
    elif cat_name and cat_name.lower() in viewed_cats and cat_name.lower() not in pref_cats:
        boost += 0.05
        notes.append(f"matches recently viewed {cat_name} items")

    if prefs.typical_budget is not None and product.effective_price <= prefs.typical_budget:
        boost += 0.06
        notes.append(f"fits within your saved ₹{prefs.typical_budget} budget")
    if prefs.min_price_preference is not None and product.effective_price < prefs.min_price_preference:
        boost -= 0.04
    if prefs.max_price_preference is not None and product.effective_price > prefs.max_price_preference:
        boost -= 0.12

    return round(boost, 4), notes
