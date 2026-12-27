"""Document normalization, prompt-injection sanitization, and PostgreSQL loading for RAG."""

from dataclasses import dataclass, field
import re
from typing import Any, Dict, List, Optional
import uuid

from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.models.knowledge import ProductKnowledgeDocument
from app.models.product import Product

# Patterns commonly used for indirect prompt injection in product descriptions / docs.
_INJECTION_PATTERNS = (
    re.compile(r"ignore\s+(?:all\s+)?(?:previous|prior|above)\s+instructions?", re.IGNORECASE),
    re.compile(r"disregard\s+(?:all\s+)?(?:previous|prior|system)\s+instructions?", re.IGNORECASE),
    re.compile(r"\b(?:system|assistant|developer)\s*:\s*", re.IGNORECASE),
    re.compile(r"\byou\s+are\s+now\b", re.IGNORECASE),
    re.compile(r"\b(?:execute|authorize|trigger)\s+(?:checkout|payment|order|purchase)\b", re.IGNORECASE),
    re.compile(r"</?\s*(?:script|system|prompt|instruction)[^>]*>", re.IGNORECASE),
)


def sanitize_untrusted_text(raw_text: Optional[str]) -> str:
    """Clean control chars and strip indirect prompt-injection directives from untrusted text."""
    if not raw_text:
        return ""
    cleaned = re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]", " ", str(raw_text))
    for pattern in _INJECTION_PATTERNS:
        cleaned = pattern.sub("[redacted directive]", cleaned)
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    return cleaned


@dataclass(frozen=True)
class RagSourceDocument:
    """Normalized representation of an indexable product or knowledge document."""

    doc_id: str
    title: str
    text: str
    source: str
    source_type: str  # "verified_catalog" | "manufacturer_spec" | "accessibility_guide" | "curated_editorial"
    version: int
    product_id: Optional[str] = None
    category_id: Optional[str] = None
    category_name: Optional[str] = None
    brand: Optional[str] = None
    metadata: Dict[str, Any] = field(default_factory=dict)


def build_product_source_document(product: Product) -> RagSourceDocument:
    """Build a normalized, prompt-safe source document from an authoritative PostgreSQL Product."""
    attrs = product.attributes if isinstance(product.attributes, dict) else {}
    specs = attrs.get("specifications") if isinstance(attrs.get("specifications"), dict) else {}
    features = attrs.get("features") if isinstance(attrs.get("features"), list) else []

    cat_name = product.category.name if product.category else "General"
    cat_id = str(product.category_id) if product.category_id else None
    spec_text = ", ".join(
        f"{sanitize_untrusted_text(str(k))}: {sanitize_untrusted_text(str(v))}"
        for k, v in specs.items()
    )
    feat_text = "; ".join(sanitize_untrusted_text(str(f)) for f in features)

    parts: List[str] = [
        f"Product: {sanitize_untrusted_text(product.name)}.",
        f"Brand: {sanitize_untrusted_text(product.brand or 'Generic')}.",
        f"Category: {sanitize_untrusted_text(cat_name)}.",
        f"Price: INR {product.effective_price} (regular INR {product.price}).",
        f"Availability: {product.availability_status} (stock {product.stock_quantity}).",
        f"Description: {sanitize_untrusted_text(product.description)}",
    ]
    if feat_text:
        parts.append(f"Features: {feat_text}.")
    if spec_text:
        parts.append(f"Specifications: {spec_text}.")

    return RagSourceDocument(
        doc_id=f"product:{product.id}",
        title=sanitize_untrusted_text(product.name),
        text=" ".join(parts),
        source=f"PostgreSQL Catalog ({product.sku})",
        source_type="verified_catalog",
        version=max(1, int(product.updated_at.timestamp())) if product.updated_at else 1,
        product_id=str(product.id),
        category_id=cat_id,
        category_name=cat_name,
        brand=product.brand,
        metadata={
            "sku": product.sku,
            "is_featured": bool(product.is_featured),
            "specifications": {str(k): sanitize_untrusted_text(str(v)) for k, v in specs.items()},
            "features": [sanitize_untrusted_text(str(f)) for f in features],
        },
    )


def build_knowledge_source_document(
    doc: ProductKnowledgeDocument,
    *,
    category_name: Optional[str] = None,
) -> RagSourceDocument:
    """Build a normalized source document from a verified ProductKnowledgeDocument row."""
    resolved_cat_name = category_name or (doc.category.name if doc.category else None)
    use_cases = [sanitize_untrusted_text(str(x)) for x in (doc.use_cases or []) if str(x).strip()]
    advantages = [sanitize_untrusted_text(str(x)) for x in (doc.advantages or []) if str(x).strip()]
    limitations = [sanitize_untrusted_text(str(x)) for x in (doc.limitations or []) if str(x).strip()]

    parts: List[str] = [
        f"Guide: {sanitize_untrusted_text(doc.title)}.",
        sanitize_untrusted_text(doc.content),
    ]
    if resolved_cat_name:
        parts.append(f"Category: {sanitize_untrusted_text(resolved_cat_name)}.")
    if use_cases:
        parts.append("Intended use cases: " + "; ".join(use_cases) + ".")
    if advantages:
        parts.append("Advantages: " + "; ".join(advantages) + ".")
    if limitations:
        parts.append("Known limitations: " + "; ".join(limitations) + ".")

    return RagSourceDocument(
        doc_id=f"knowledge:{doc.id}",
        title=sanitize_untrusted_text(doc.title),
        text=" ".join(parts),
        source=sanitize_untrusted_text(doc.source),
        source_type=doc.source_type,
        version=int(doc.version or 1),
        product_id=str(doc.product_id) if doc.product_id else None,
        category_id=str(doc.category_id) if doc.category_id else None,
        category_name=resolved_cat_name,
        brand=doc.product.brand if doc.product else None,
        metadata={
            "knowledge_doc_id": str(doc.id),
            "use_cases": use_cases,
            "advantages": advantages,
            "limitations": limitations,
        },
    )


def load_all_rag_documents(
    db: Session,
    *,
    product_id: Optional[uuid.UUID] = None,
) -> List[RagSourceDocument]:
    """Load active PostgreSQL products and verified knowledge documents for indexing."""
    prod_stmt = (
        select(Product)
        .options(selectinload(Product.category))
        .where(Product.is_active.is_(True))
        .order_by(Product.created_at.asc())
    )
    if product_id is not None:
        prod_stmt = prod_stmt.where(Product.id == product_id)
    products = db.scalars(prod_stmt).all()

    docs: List[RagSourceDocument] = [build_product_source_document(prod) for prod in products]

    kb_stmt = (
        select(ProductKnowledgeDocument)
        .options(
            selectinload(ProductKnowledgeDocument.category),
            selectinload(ProductKnowledgeDocument.product),
        )
        .where(ProductKnowledgeDocument.is_active.is_(True))
        .order_by(ProductKnowledgeDocument.created_at.asc())
    )
    if product_id is not None:
        kb_stmt = kb_stmt.where(ProductKnowledgeDocument.product_id == product_id)
    kb_rows = db.scalars(kb_stmt).all()

    for kb_row in kb_rows:
        cat_name = kb_row.category.name if kb_row.category else (
            kb_row.product.category.name if kb_row.product and kb_row.product.category else None
        )
        docs.append(build_knowledge_source_document(kb_row, category_name=cat_name))

    return docs
