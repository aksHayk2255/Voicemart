"""Persistent FAISS CPU vector store with metadata tracking and safe rebuild."""

from dataclasses import dataclass
import json
import logging
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

import numpy as np

from app.rag.document_chunker import RagChunk

logger = logging.getLogger("app.rag.vector_store")

try:
    import faiss  # type: ignore
except Exception:  # pragma: no cover - defensive import guard
    faiss = None


@dataclass(frozen=True)
class VectorSearchHit:
    """Ranked vector match linking similarity score with chunk provenance."""

    chunk: RagChunk
    score: float


class FaissVectorStore:
    """Manages FAISS IndexFlatIP persistence, deduplication, filtering, and rebuilds."""

    def __init__(
        self,
        *,
        index_dir: str | Path,
        dimension: int,
        model_name: str,
        index_version: str = "v1",
    ) -> None:
        self._dir = Path(index_dir)
        self._index_path = self._dir / "index.faiss"
        self._meta_path = self._dir / "metadata.json"
        self._dimension = int(dimension)
        self._model_name = model_name
        self._index_version = index_version

        self._index: Any = None
        self._chunks: List[RagChunk] = []
        self._chunk_pos_by_id: Dict[str, int] = {}
        self._doc_hashes: Dict[str, str] = {}
        self._deleted_chunk_ids: set[str] = set()
        self._corrupted: bool = False
        self._faiss_available = faiss is not None

        if self._faiss_available:
            self._init_empty_index()

    @property
    def is_available(self) -> bool:
        return self._faiss_available and self._index is not None

    @property
    def count(self) -> int:
        return len(self._chunks) - len(self._deleted_chunk_ids)

    @property
    def doc_hashes(self) -> Dict[str, str]:
        return dict(self._doc_hashes)

    def _init_empty_index(self) -> None:
        if not self._faiss_available:
            self._index = None
            return
        self._index = faiss.IndexFlatIP(self._dimension)
        self._chunks = []
        self._chunk_pos_by_id = {}
        self._deleted_chunk_ids = set()

    def clear(self) -> None:
        """Reset in-memory index & metadata cleanly."""
        self._doc_hashes = {}
        self._init_empty_index()

    def save(self) -> bool:
        """Persist FAISS binary index and metadata JSON atomically outside temp dirs."""
        if not self.is_available:
            return False
        self._dir.mkdir(parents=True, exist_ok=True)
        tmp_index = self._index_path.with_suffix(".faiss.tmp")
        faiss.write_index(self._index, str(tmp_index))
        tmp_index.replace(self._index_path)

        payload = {
            "index_version": self._index_version,
            "model_name": self._model_name,
            "dimension": self._dimension,
            "doc_hashes": self._doc_hashes,
            "deleted_chunk_ids": sorted(self._deleted_chunk_ids),
            "chunks": [c.to_dict() for c in self._chunks],
        }
        tmp_meta = self._meta_path.with_suffix(".json.tmp")
        tmp_meta.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
        tmp_meta.replace(self._meta_path)
        self._corrupted = False
        return True

    def load(self) -> bool:
        """Load persisted FAISS index if version, model, and dimension match current config."""
        if not self._faiss_available:
            return False
        if not self._index_path.exists() or not self._meta_path.exists():
            return False
        try:
            raw_meta = json.loads(self._meta_path.read_text(encoding="utf-8"))
            if (
                raw_meta.get("index_version") != self._index_version
                or int(raw_meta.get("dimension") or 0) != self._dimension
                or raw_meta.get("model_name") != self._model_name
            ):
                logger.info(
                    "FAISS index metadata mismatch (expected version=%s model=%s dim=%d); rebuild required.",
                    self._index_version,
                    self._model_name,
                    self._dimension,
                )
                self._corrupted = True
                return False

            loaded_index = faiss.read_index(str(self._index_path))
            chunks = [RagChunk.from_dict(item) for item in (raw_meta.get("chunks") or [])]
            if loaded_index.ntotal != len(chunks):
                logger.warning("FAISS index vector count differs from metadata; rebuild required.")
                self._corrupted = True
                return False

            self._index = loaded_index
            self._chunks = chunks
            self._chunk_pos_by_id = {c.chunk_id: i for i, c in enumerate(chunks)}
            self._doc_hashes = dict(raw_meta.get("doc_hashes") or {})
            self._deleted_chunk_ids = set(raw_meta.get("deleted_chunk_ids") or [])
            self._corrupted = False
            return True
        except Exception as exc:
            logger.warning("Failed to load persisted FAISS index (%s); starting fresh.", exc)
            self._corrupted = True
            self.clear()
            return False

    def get_health_snapshot(self) -> Dict[str, Any]:
        """Return safe non-sensitive FAISS index persistence and integrity status."""
        return {
            "faiss_available": self.is_available,
            "index_exists": self._index_path.exists(),
            "metadata_exists": self._meta_path.exists(),
            "corrupted": self._corrupted,
            "vector_count": int(self._index.ntotal) if self.is_available else 0,
            "active_chunk_count": self.count if self.is_available else 0,
            "doc_count": len(self._doc_hashes),
            "model_name": self._model_name,
            "index_version": self._index_version,
        }

    def add_chunks(
        self,
        chunks: Sequence[RagChunk],
        vectors: np.ndarray,
        *,
        doc_hashes: Optional[Dict[str, str]] = None,
    ) -> int:
        """Insert unique chunks/vectors into FAISS, preventing duplicates."""
        if not self.is_available or not chunks or len(vectors) == 0:
            return 0

        to_add_chunks: List[RagChunk] = []
        to_add_rows: List[np.ndarray] = []

        for chunk, vec in zip(chunks, vectors):
            existing_pos = self._chunk_pos_by_id.get(chunk.chunk_id)
            if existing_pos is not None and chunk.chunk_id not in self._deleted_chunk_ids:
                # Duplicate chunk_id with identical content_hash is skipped cleanly.
                if self._chunks[existing_pos].content_hash == chunk.content_hash:
                    continue
                self._deleted_chunk_ids.add(chunk.chunk_id)
            to_add_chunks.append(chunk)
            to_add_rows.append(np.asarray(vec, dtype=np.float32))

        if not to_add_chunks:
            if doc_hashes:
                self._doc_hashes.update(doc_hashes)
            return 0

        matrix = np.vstack(to_add_rows).astype(np.float32)
        self._index.add(matrix)
        start_pos = len(self._chunks)
        for offset, chunk in enumerate(to_add_chunks):
            self._chunks.append(chunk)
            self._chunk_pos_by_id[chunk.chunk_id] = start_pos + offset
            self._deleted_chunk_ids.discard(chunk.chunk_id)

        if doc_hashes:
            self._doc_hashes.update(doc_hashes)
        return len(to_add_chunks)

    def remove_document(self, doc_id: str) -> int:
        """Mark all chunks for a document as deleted and prune doc hash."""
        removed = 0
        for chunk in self._chunks:
            if chunk.doc_id == doc_id and chunk.chunk_id not in self._deleted_chunk_ids:
                self._deleted_chunk_ids.add(chunk.chunk_id)
                removed += 1
        self._doc_hashes.pop(doc_id, None)
        return removed

    def compact(self, re_embed_fn: Any) -> int:
        """Rebuild dense FAISS index excluding deleted tombstones."""
        if not self.is_available:
            return 0
        active_chunks = [c for c in self._chunks if c.chunk_id not in self._deleted_chunk_ids]
        hashes = dict(self._doc_hashes)
        self.clear()
        if not active_chunks:
            self._doc_hashes = hashes
            self.save()
            return 0
        vectors = re_embed_fn([c.content for c in active_chunks])
        self.add_chunks(active_chunks, vectors, doc_hashes=hashes)
        self.save()
        return len(active_chunks)

    def search(
        self,
        query_vector: np.ndarray,
        *,
        top_k: int = 8,
        similarity_threshold: float = 0.0,
        category_id: Optional[str] = None,
        category_name: Optional[str] = None,
        product_id: Optional[str] = None,
        exclude_product_id: Optional[str] = None,
    ) -> List[VectorSearchHit]:
        """Run FAISS similarity search with metadata filtering & threshold cutoff."""
        if not self.is_available or self._index.ntotal == 0:
            return []

        q = np.asarray(query_vector, dtype=np.float32).reshape(1, -1)
        # Oversample when filters/tombstones are active so post-filter yields up to top_k hits.
        fetch_k = min(self._index.ntotal, max(top_k * 6, 30))
        scores, indices = self._index.search(q, fetch_k)

        norm_cat_name = category_name.strip().lower() if category_name else None
        hits: List[VectorSearchHit] = []
        for score_val, idx in zip(scores[0], indices[0]):
            if idx < 0 or idx >= len(self._chunks):
                continue
            chunk = self._chunks[idx]
            if chunk.chunk_id in self._deleted_chunk_ids:
                continue
            score = float(score_val)
            if score < similarity_threshold:
                continue
            if category_id and chunk.category_id != category_id:
                continue
            if norm_cat_name and (chunk.category_name or "").lower() != norm_cat_name:
                continue
            if product_id and chunk.product_id != product_id:
                continue
            if exclude_product_id and chunk.product_id == exclude_product_id:
                continue
            hits.append(VectorSearchHit(chunk=chunk, score=score))
            if len(hits) >= top_k:
                break
        return hits
