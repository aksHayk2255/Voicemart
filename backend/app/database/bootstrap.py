"""Idempotent startup bootstrap helpers for zero-cost ephemeral deployments."""

import logging
from typing import Dict

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.models.product import Product

logger = logging.getLogger("app.database.bootstrap")


def seed_empty_database_if_needed(db: Session) -> Dict[str, int | bool]:
    """Seed initial catalog and curated knowledge ONLY when the database has zero products.

    Never modifies, duplicates, or deletes existing catalog or user data.
    """
    product_count = int(db.scalar(select(func.count(Product.id))) or 0)
    if product_count > 0:
        return {"seeded": False, "existing_products": product_count}

    from app.database.seed import seed_catalog
    from app.database.seed_knowledge import seed_knowledge_documents

    categories_count, products_count = seed_catalog(db)
    knowledge_count = seed_knowledge_documents(db)
    logger.info(
        "bootstrap_empty_db_seeded categories=%d products=%d knowledge=%d",
        categories_count,
        products_count,
        knowledge_count,
    )
    return {
        "seeded": True,
        "categories_inserted": int(categories_count),
        "products_inserted": int(products_count),
        "knowledge_inserted": int(knowledge_count),
    }
