"""High-level RAG service coordinating retrieval, evidence provenance, and gap detection."""

from dataclasses import dataclass
from decimal import Decimal
from typing import Dict, List, Optional

from sqlalchemy.orm import Session

from app.core.config import Settings, get_settings
from app.rag.retrieval_service import (
    RetrievalResponse,
    RetrievalService,
    RetrievedProductMatch,
)
from app.schemas.product import ProductRead

# Specifications expected when explaining electronics / seating choices so gaps are honestly reported.
_EXPECTED_CATEGORY_SPECS: Dict[str, tuple[str, ...]] = {
    "Electronics": ("Processor", "RAM", "Storage", "Battery", "Camera", "Display", "Weight"),
    "Furniture": ("Ergonomics", "Material", "Weight Capacity", "Adjustability", "Warranty"),
    "Lighting": ("Brightness", "Color Temperature", "Power Source", "Controls"),
    "Home Appliances": ("Power", "Capacity", "Safety Features", "Controls"),
    "Accessories": ("Compatibility", "Material", "Length"),
}


def inspect_specification_coverage(
    product: ProductRead,
    *,
    requested_terms: Optional[List[str]] = None,
) -> tuple[Dict[str, str], List[str]]:
    """Return verified DB specifications alongside explicitly missing/unavailable spec names."""
    attrs = product.attributes if isinstance(product.attributes, dict) else {}
    raw_specs = attrs.get("specifications") if isinstance(attrs.get("specifications"), dict) else {}
    verified_specs: Dict[str, str] = {
        str(k): str(v) for k, v in raw_specs.items() if v is not None and str(v).strip()
    }
    lower_keys = {k.lower(): k for k in verified_specs}

    missing: List[str] = []
    # Check query-requested attributes first (e.g. "camera", "battery", "display", "ram", "lumbar")
    for term in requested_terms or []:
        t = term.strip().lower()
        if not t or len(t) < 3:
            continue
        in_specs = any(t in k for k in lower_keys)
        in_desc = t in product.description.lower() or t in product.name.lower()
        if not in_specs and not in_desc:
            missing.append(term.strip().capitalize())

    cat_name = product.category.name if product.category else ""
    for expected in _EXPECTED_CATEGORY_SPECS.get(cat_name, ()):
        exp_lower = expected.lower()
        # Only surface core missing gaps cleanly when neither specs nor description specifies them
        if not any(exp_lower in k for k in lower_keys) and exp_lower not in product.description.lower():
            if expected in ("Display", "Weight", "Warranty", "Weight Capacity", "Battery", "Camera"):
                if expected not in missing:
                    missing.append(expected)

    if not verified_specs and "Detailed specifications" not in missing:
        missing.insert(0, "Detailed technical specifications")

    return verified_specs, missing[:4]


@dataclass
class GroundedEvidenceBundle:
    """Complete RAG retrieval result ready for Recommendation/Explanation agents."""

    retrieval: RetrievalResponse
    missing_specs_by_product: Dict[str, List[str]]
    verified_specs_by_product: Dict[str, Dict[str, str]]


class RagService:
    """Coordinates RetrievalService with factual verification and missing-spec reporting."""

    def __init__(
        self,
        *,
        retrieval_service: Optional[RetrievalService] = None,
        settings: Optional[Settings] = None,
    ) -> None:
        self._settings = settings or get_settings()
        self._retrieval = retrieval_service or RetrievalService(settings=self._settings)

    @property
    def retrieval_service(self) -> RetrievalService:
        return self._retrieval

    def search_grounded_evidence(
        self,
        db: Session,
        *,
        query: str,
        requested_terms: Optional[List[str]] = None,
        top_k: Optional[int] = None,
        category_id: Optional[str] = None,
        category_name: Optional[str] = None,
        product_id: Optional[str] = None,
        exclude_product_id: Optional[str] = None,
        min_price: Optional[Decimal] = None,
        max_price: Optional[Decimal] = None,
        in_stock_only: bool = False,
        similarity_threshold: Optional[float] = None,
    ) -> GroundedEvidenceBundle:
        retrieval = self._retrieval.retrieve(
            db,
            query=query,
            top_k=top_k,
            category_id=category_id,
            category_name=category_name,
            product_id=product_id,
            exclude_product_id=exclude_product_id,
            min_price=min_price,
            max_price=max_price,
            in_stock_only=in_stock_only,
            similarity_threshold=similarity_threshold,
        )

        verified_map: Dict[str, Dict[str, str]] = {}
        missing_map: Dict[str, List[str]] = {}
        for match in retrieval.matches:
            verified, missing = inspect_specification_coverage(
                match.product,
                requested_terms=requested_terms,
            )
            pid = str(match.product.id)
            verified_map[pid] = verified
            missing_map[pid] = missing

        return GroundedEvidenceBundle(
            retrieval=retrieval,
            missing_specs_by_product=missing_map,
            verified_specs_by_product=verified_map,
        )

    def evidence_confidence(self, match: RetrievedProductMatch) -> str:
        """Classify recommendation confidence from vector similarity & supporting evidence."""
        has_kb = any(ev.source_type != "verified_catalog" for ev in match.evidence)
        if match.retrieval_source == "faiss" and match.score >= 0.35 and has_kb:
            return "high"
        if match.score >= 0.20 or has_kb:
            return "medium"
        return "low"
