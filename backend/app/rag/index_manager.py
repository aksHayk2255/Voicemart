"""Index lifecycle manager coordinating incremental sync and full FAISS rebuilds."""

import hashlib
import logging
from pathlib import Path
from typing import Dict, List, Optional
import uuid

from sqlalchemy.orm import Session

from app.core.config import Settings, get_settings
from app.rag.document_chunker import RagChunk, chunk_document
from app.rag.document_loader import (
    RagSourceDocument,
    load_all_rag_documents,
)
from app.rag.embedding_service import EmbeddingService
from app.rag.vector_store import FaissVectorStore

logger = logging.getLogger("app.rag.index_manager")


def _compute_doc_hash(doc: RagSourceDocument) -> str:
    payload = f"{doc.doc_id}:{doc.version}:{doc.title}:{doc.text}:{doc.source}"
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:20]


class RagIndexManager:
    """Maintains persistent FAISS vector index synchronized with PostgreSQL catalog & knowledge."""

    def __init__(
        self,
        *,
        settings: Optional[Settings] = None,
        embedding_service: Optional[EmbeddingService] = None,
        vector_store: Optional[FaissVectorStore] = None,
        index_dir: Optional[str | Path] = None,
    ) -> None:
        self._settings = settings or get_settings()
        self._embeddings = embedding_service or EmbeddingService(self._settings)

        resolved_dir = Path(index_dir or self._settings.faiss_index_dir)
        if not resolved_dir.is_absolute():
            # Anchor relative path cleanly to backend directory instead of OS temp dir
            resolved_dir = Path(__file__).resolve().parents[2] / resolved_dir

        self._store = vector_store or FaissVectorStore(
            index_dir=resolved_dir,
            dimension=self._embeddings.dimension,
            model_name=self._embeddings.model_name,
            index_version=self._settings.rag_index_version,
        )
        self._loaded = self._store.load()

    @property
    def store(self) -> FaissVectorStore:
        return self._store

    @property
    def embeddings(self) -> EmbeddingService:
        return self._embeddings

    def ensure_index_ready(self, db: Session) -> Dict[str, int | bool | str]:
        """Incrementally sync PostgreSQL documents with persistent FAISS without unnecessary work."""
        if not self._store.is_available:
            return {
                "faiss_available": False,
                "indexed_chunks": 0,
                "added": 0,
                "removed": 0,
                "mode": "unavailable",
            }

        docs = load_all_rag_documents(db)
        if not docs:
            return {
                "faiss_available": True,
                "indexed_chunks": self._store.count,
                "added": 0,
                "removed": 0,
                "mode": "empty_catalog",
            }

        current_map: Dict[str, tuple[RagSourceDocument, str]] = {
            doc.doc_id: (doc, _compute_doc_hash(doc)) for doc in docs
        }
        stored_hashes = self._store.doc_hashes

        to_remove = [doc_id for doc_id in stored_hashes if doc_id not in current_map]
        to_upsert: List[tuple[RagSourceDocument, str]] = []
        for doc_id, (doc, digest) in current_map.items():
            if stored_hashes.get(doc_id) != digest:
                if doc_id in stored_hashes:
                    to_remove.append(doc_id)
                to_upsert.append((doc, digest))

        if not to_remove and not to_upsert and self._loaded and self._store.count > 0:
            return {
                "faiss_available": True,
                "indexed_chunks": self._store.count,
                "added": 0,
                "removed": 0,
                "mode": "cached",
            }

        removed_chunks = 0
        for doc_id in to_remove:
            removed_chunks += self._store.remove_document(doc_id)

        added_chunks = 0
        if to_upsert:
            new_chunks: List[RagChunk] = []
            upsert_hashes: Dict[str, str] = {}
            for doc, digest in to_upsert:
                doc_chunks = chunk_document(
                    doc,
                    chunk_size=self._settings.rag_chunk_size,
                    chunk_overlap=self._settings.rag_chunk_overlap,
                )
                new_chunks.extend(doc_chunks)
                upsert_hashes[doc.doc_id] = digest

            if new_chunks:
                vectors = self._embeddings.embed_documents([c.content for c in new_chunks])
                added_chunks = self._store.add_chunks(
                    new_chunks,
                    vectors,
                    doc_hashes=upsert_hashes,
                )

        if removed_chunks > 0 and self._store.count > 0:
            # Keep compact if tombstones accumulate significantly
            self._store.compact(self._embeddings.embed_documents)
        else:
            self._store.save()

        self._loaded = True
        logger.info(
            "rag_index_synced mode=incremental added_chunks=%d removed_chunks=%d total_chunks=%d",
            added_chunks,
            removed_chunks,
            self._store.count,
        )
        return {
            "faiss_available": True,
            "indexed_chunks": self._store.count,
            "added": added_chunks,
            "removed": removed_chunks,
            "mode": "incremental",
        }

    def rebuild_index(self, db: Session) -> Dict[str, int | bool | str]:
        """Full deterministic reconstruction of the FAISS index from PostgreSQL."""
        if not self._store.is_available:
            return {
                "faiss_available": False,
                "indexed_chunks": 0,
                "added": 0,
                "removed": 0,
                "mode": "unavailable",
            }

        self._store.clear()
        docs = load_all_rag_documents(db)
        all_chunks: List[RagChunk] = []
        hashes: Dict[str, str] = {}
        for doc in docs:
            hashes[doc.doc_id] = _compute_doc_hash(doc)
            all_chunks.extend(
                chunk_document(
                    doc,
                    chunk_size=self._settings.rag_chunk_size,
                    chunk_overlap=self._settings.rag_chunk_overlap,
                )
            )

        added = 0
        if all_chunks:
            vectors = self._embeddings.embed_documents([c.content for c in all_chunks])
            added = self._store.add_chunks(all_chunks, vectors, doc_hashes=hashes)
        self._store.save()
        self._loaded = True
        logger.info("rag_index_rebuilt docs=%d chunks=%d", len(docs), added)
        return {
            "faiss_available": True,
            "indexed_chunks": self._store.count,
            "added": added,
            "removed": 0,
            "mode": "rebuild",
        }

    def remove_product_or_knowledge(self, doc_id: str) -> None:
        """Delete a catalog/knowledge document from persisted FAISS index."""
        if not self._store.is_available:
            return
        removed = self._store.remove_document(doc_id)
        if removed > 0:
            self._store.compact(self._embeddings.embed_documents)

    def upsert_product(self, db: Session, product_id: uuid.UUID) -> None:
        """Incrementally re-index a single modified product and its knowledge docs."""
        if not self._store.is_available:
            return
        self.ensure_index_ready(db)

    def verify_or_rebuild(self, db: Session) -> Dict[str, int | bool | str]:
        """Verify persisted FAISS integrity or trigger clean rebuild from PostgreSQL."""
        health = self._store.get_health_snapshot()
        if health["corrupted"] or not health["index_exists"] or not health["metadata_exists"]:
            logger.warning("FAISS index missing or corrupted; rebuilding from authoritative PostgreSQL data.")
            return self.rebuild_index(db)
        return self.ensure_index_ready(db)
