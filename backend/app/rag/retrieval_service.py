"""Semantic RAG retrieval resolving live authoritative products from PostgreSQL."""

from dataclasses import dataclass, field
from decimal import Decimal
import logging
from typing import Dict, List, Optional
import uuid

from sqlalchemy import or_, select
from sqlalchemy.orm import Session, selectinload

from app.core.config import Settings, get_settings
from app.core.metrics import get_operational_metrics
from app.models.knowledge import ProductKnowledgeDocument
from app.models.product import Category, Product
from app.rag.document_loader import sanitize_untrusted_text
from app.rag.index_manager import RagIndexManager
from app.schemas.product import ProductRead

logger = logging.getLogger("app.rag.retrieval")


@dataclass
class RetrievedKnowledgeEvidence:
    """Traceable knowledge snippet grounded in database or curated guides."""

    doc_id: str
    title: str
    snippet: str
    source: str
    source_type: str
    score: float
    use_cases: List[str] = field(default_factory=list)
    advantages: List[str] = field(default_factory=list)
    limitations: List[str] = field(default_factory=list)


@dataclass
class RetrievedProductMatch:
    """Grounded database Product paired with semantic score and supporting evidence."""

    product: ProductRead
    score: float
    retrieval_source: str  # "faiss" | "postgres_fallback"
    evidence: List[RetrievedKnowledgeEvidence] = field(default_factory=list)


@dataclass
class RetrievalResponse:
    """Combined RAG retrieval bundle across products and category/guide knowledge."""

    matches: List[RetrievedProductMatch]
    general_knowledge: List[RetrievedKnowledgeEvidence]
    retrieval_source: str  # "faiss" | "postgres_fallback" | "hybrid"
    faiss_used: bool


class RetrievalService:
    """Executes FAISS semantic lookup and strictly grounds results via PostgreSQL."""

    def __init__(
        self,
        *,
        index_manager: Optional[RagIndexManager] = None,
        settings: Optional[Settings] = None,
    ) -> None:
        self._settings = settings or get_settings()
        self._index_manager = index_manager or RagIndexManager(settings=self._settings)

    @property
    def index_manager(self) -> RagIndexManager:
        return self._index_manager

    def retrieve(
        self,
        db: Session,
        *,
        query: str,
        top_k: Optional[int] = None,
        category_id: Optional[str] = None,
        category_name: Optional[str] = None,
        product_id: Optional[str] = None,
        exclude_product_id: Optional[str] = None,
        min_price: Optional[Decimal] = None,
        max_price: Optional[Decimal] = None,
        in_stock_only: bool = False,
        similarity_threshold: Optional[float] = None,
    ) -> RetrievalResponse:
        """Retrieve relevant products and verified knowledge, always grounding live prices & stock."""
        get_operational_metrics().record_rag_retrieval()
        limit = max(1, min(int(top_k or self._settings.rag_top_k), 30))
        threshold = (
            float(similarity_threshold)
            if similarity_threshold is not None
            else float(self._settings.rag_similarity_threshold)
        )

        clean_query = sanitize_untrusted_text(query)
        sync_info = self._index_manager.ensure_index_ready(db)
        faiss_used = bool(sync_info.get("faiss_available")) and self._index_manager.store.count > 0

        prod_scores: Dict[str, float] = {}
        prod_evidence: Dict[str, List[RetrievedKnowledgeEvidence]] = {}
        general_evidence: List[RetrievedKnowledgeEvidence] = []
        seen_chunk_ids: set[str] = set()

        if faiss_used and clean_query:
            query_vec = self._index_manager.embeddings.embed_query(clean_query)
            hits = self._index_manager.store.search(
                query_vec,
                top_k=max(limit * 3, 18),
                similarity_threshold=threshold,
                category_id=category_id,
                category_name=category_name,
                product_id=product_id,
                exclude_product_id=exclude_product_id,
            )

            # Collect KB doc metadata maps to surface full use_cases/limitations cleanly
            for hit in hits:
                chunk = hit.chunk
                if chunk.chunk_id in seen_chunk_ids:
                    continue
                seen_chunk_ids.add(chunk.chunk_id)

                ev = RetrievedKnowledgeEvidence(
                    doc_id=chunk.doc_id,
                    title=chunk.title,
                    snippet=chunk.content,
                    source=chunk.source,
                    source_type=chunk.source_type,
                    score=round(hit.score, 4),
                    use_cases=list(chunk.metadata.get("use_cases") or []),
                    advantages=list(chunk.metadata.get("advantages") or []),
                    limitations=list(chunk.metadata.get("limitations") or []),
                )
                if chunk.product_id:
                    pid = chunk.product_id
                    prev = prod_scores.get(pid, -1.0)
                    # Slightly boost verified_catalog + product-linked matches over pure snippets
                    weighted_score = hit.score * (1.05 if chunk.source_type != "verified_catalog" else 1.0)
                    if weighted_score > prev:
                        prod_scores[pid] = round(weighted_score, 4)
                    prod_evidence.setdefault(pid, []).append(ev)
                else:
                    general_evidence.append(ev)

        # Authoritative PostgreSQL resolution: never trust cached vector metadata for prices or stock!
        grounded_matches: List[RetrievedProductMatch] = []
        if prod_scores:
            valid_uuids: List[uuid.UUID] = []
            for raw_id in prod_scores:
                try:
                    valid_uuids.append(uuid.UUID(raw_id))
                except ValueError:
                    continue

            if valid_uuids:
                db_products = db.scalars(
                    select(Product)
                    .options(selectinload(Product.category))
                    .where(Product.id.in_(valid_uuids), Product.is_active.is_(True))
                ).all()

                # Also attach category-level knowledge snippets matching retrieved products
                cat_ids = {p.category_id for p in db_products if p.category_id is not None}
                kb_rows = (
                    db.scalars(
                        select(ProductKnowledgeDocument)
                        .where(
                            ProductKnowledgeDocument.is_active.is_(True),
                            or_(
                                ProductKnowledgeDocument.product_id.in_(valid_uuids),
                                ProductKnowledgeDocument.category_id.in_(cat_ids) if cat_ids else False,
                            ),
                        )
                    ).all()
                )
                kb_by_product: Dict[uuid.UUID, List[ProductKnowledgeDocument]] = {}
                kb_by_category: Dict[uuid.UUID, List[ProductKnowledgeDocument]] = {}
                for kb in kb_rows:
                    if kb.product_id:
                        kb_by_product.setdefault(kb.product_id, []).append(kb)
                    elif kb.category_id:
                        kb_by_category.setdefault(kb.category_id, []).append(kb)

                for prod in db_products:
                    pid_str = str(prod.id)
                    if exclude_product_id and pid_str == exclude_product_id:
                        continue
                    eff = prod.effective_price
                    if min_price is not None and eff < min_price:
                        continue
                    if max_price is not None and eff > max_price:
                        continue
                    if in_stock_only and not prod.is_available:
                        continue

                    combined_ev = list(prod_evidence.get(pid_str) or [])
                    seen_doc_ids = {e.doc_id for e in combined_ev}
                    for kb in kb_by_product.get(prod.id, []) + (
                        kb_by_category.get(prod.category_id, []) if prod.category_id else []
                    ):
                        kb_key = f"knowledge:{kb.id}"
                        if kb_key in seen_doc_ids:
                            continue
                        seen_doc_ids.add(kb_key)
                        combined_ev.append(
                            RetrievedKnowledgeEvidence(
                                doc_id=kb_key,
                                title=sanitize_untrusted_text(kb.title),
                                snippet=sanitize_untrusted_text(kb.content),
                                source=sanitize_untrusted_text(kb.source),
                                source_type=kb.source_type,
                                score=prod_scores.get(pid_str, 0.0),
                                use_cases=[sanitize_untrusted_text(str(x)) for x in (kb.use_cases or [])],
                                advantages=[sanitize_untrusted_text(str(x)) for x in (kb.advantages or [])],
                                limitations=[sanitize_untrusted_text(str(x)) for x in (kb.limitations or [])],
                            )
                        )

                    grounded_matches.append(
                        RetrievedProductMatch(
                            product=ProductRead.model_validate(prod),
                            score=prod_scores.get(pid_str, 0.0),
                            retrieval_source="faiss",
                            evidence=combined_ev,
                        )
                    )

                grounded_matches.sort(
                    key=lambda m: (
                        1 if m.product.is_available else 0,
                        m.score,
                    ),
                    reverse=True,
                )

        # Graceful fallback when FAISS is unavailable or returned zero semantic matches
        if not grounded_matches:
            fallback_matches = self._postgres_keyword_fallback(
                db,
                query=clean_query,
                limit=limit,
                category_id=category_id,
                category_name=category_name,
                product_id=product_id,
                exclude_product_id=exclude_product_id,
                min_price=min_price,
                max_price=max_price,
                in_stock_only=in_stock_only,
            )
            return RetrievalResponse(
                matches=fallback_matches[:limit],
                general_knowledge=general_evidence[:4],
                retrieval_source="postgres_fallback",
                faiss_used=faiss_used,
            )

        return RetrievalResponse(
            matches=grounded_matches[:limit],
            general_knowledge=general_evidence[:4],
            retrieval_source="faiss",
            faiss_used=True,
        )

    def _postgres_keyword_fallback(
        self,
        db: Session,
        *,
        query: str,
        limit: int,
        category_id: Optional[str],
        category_name: Optional[str],
        product_id: Optional[str],
        exclude_product_id: Optional[str],
        min_price: Optional[Decimal],
        max_price: Optional[Decimal],
        in_stock_only: bool,
    ) -> List[RetrievedProductMatch]:
        """Fallback SQL search if FAISS is disabled or empty."""
        stmt = select(Product).options(selectinload(Product.category)).where(Product.is_active.is_(True))
        if category_id:
            try:
                stmt = stmt.where(Product.category_id == uuid.UUID(category_id))
            except ValueError:
                pass
        if category_name:
            stmt = stmt.join(Product.category).where(Category.name.ilike(f"%{category_name}%"))
        if product_id:
            try:
                stmt = stmt.where(Product.id == uuid.UUID(product_id))
            except ValueError:
                return []
        if in_stock_only:
            stmt = stmt.where(Product.stock_quantity > 0)

        tokens = [t for t in query.lower().split() if len(t) >= 3][:4]
        if tokens:
            token_filters = []
            for tok in tokens:
                pat = f"%{tok}%"
                token_filters.append(Product.name.ilike(pat))
                token_filters.append(Product.description.ilike(pat))
                token_filters.append(Product.brand.ilike(pat))
            stmt = stmt.where(or_(*token_filters))

        rows = db.scalars(stmt.order_by(Product.is_featured.desc(), Product.price.asc()).limit(limit * 3)).all()
        matches: List[RetrievedProductMatch] = []
        for prod in rows:
            if exclude_product_id and str(prod.id) == exclude_product_id:
                continue
            eff = prod.effective_price
            if min_price is not None and eff < min_price:
                continue
            if max_price is not None and eff > max_price:
                continue
            matches.append(
                RetrievedProductMatch(
                    product=ProductRead.model_validate(prod),
                    score=0.5 if tokens else 0.35,
                    retrieval_source="postgres_fallback",
                    evidence=[],
                )
            )
            if len(matches) >= limit:
                break
        return matches
