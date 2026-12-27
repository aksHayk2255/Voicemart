"""Text chunking preserving product IDs, provenance, and document versions."""

from dataclasses import dataclass, field
import hashlib
from typing import Any, Dict, List

from app.rag.document_loader import RagSourceDocument


@dataclass(frozen=True)
class RagChunk:
    """Single embedded text chunk stored alongside FAISS vector metadata."""

    chunk_id: str
    doc_id: str
    chunk_index: int
    version: int
    title: str
    content: str
    content_hash: str
    source: str
    source_type: str
    product_id: str | None = None
    category_id: str | None = None
    category_name: str | None = None
    brand: str | None = None
    metadata: Dict[str, Any] = field(default_factory=dict)

    def to_dict(self) -> Dict[str, Any]:
        return {
            "chunk_id": self.chunk_id,
            "doc_id": self.doc_id,
            "chunk_index": self.chunk_index,
            "version": self.version,
            "title": self.title,
            "content": self.content,
            "content_hash": self.content_hash,
            "source": self.source,
            "source_type": self.source_type,
            "product_id": self.product_id,
            "category_id": self.category_id,
            "category_name": self.category_name,
            "brand": self.brand,
            "metadata": self.metadata,
        }

    @classmethod
    def from_dict(cls, raw: Dict[str, Any]) -> "RagChunk":
        return cls(
            chunk_id=str(raw["chunk_id"]),
            doc_id=str(raw["doc_id"]),
            chunk_index=int(raw.get("chunk_index", 0)),
            version=int(raw.get("version", 1)),
            title=str(raw.get("title", "")),
            content=str(raw.get("content", "")),
            content_hash=str(raw.get("content_hash", "")),
            source=str(raw.get("source", "")),
            source_type=str(raw.get("source_type", "verified_catalog")),
            product_id=raw.get("product_id"),
            category_id=raw.get("category_id"),
            category_name=raw.get("category_name"),
            brand=raw.get("brand"),
            metadata=dict(raw.get("metadata") or {}),
        )


def chunk_document(
    document: RagSourceDocument,
    *,
    chunk_size: int = 420,
    chunk_overlap: int = 60,
) -> List[RagChunk]:
    """Split a normalized RagSourceDocument into overlapping, word-boundary-safe chunks."""
    text = document.text.strip()
    if not text:
        return []

    safe_size = max(120, int(chunk_size))
    safe_overlap = max(0, min(int(chunk_overlap), safe_size // 2))

    if len(text) <= safe_size:
        slices = [text]
    else:
        slices = []
        start = 0
        text_len = len(text)
        while start < text_len:
            end = min(text_len, start + safe_size)
            if end < text_len:
                # Prefer cutting cleanly at whitespace or sentence punctuation.
                boundary = max(text.rfind(". ", start, end), text.rfind(" ", start, end))
                if boundary > start + safe_size // 3:
                    end = boundary + 1
            segment = text[start:end].strip()
            if segment:
                slices.append(segment)
            if end >= text_len:
                break
            start = max(start + 1, end - safe_overlap)

    chunks: List[RagChunk] = []
    for idx, seg in enumerate(slices):
        digest = hashlib.sha256(f"{document.doc_id}:{document.version}:{seg}".encode("utf-8")).hexdigest()[:16]
        chunks.append(
            RagChunk(
                chunk_id=f"{document.doc_id}::v{document.version}::c{idx}",
                doc_id=document.doc_id,
                chunk_index=idx,
                version=document.version,
                title=document.title,
                content=seg,
                content_hash=digest,
                source=document.source,
                source_type=document.source_type,
                product_id=document.product_id,
                category_id=document.category_id,
                category_name=document.category_name,
                brand=document.brand,
                metadata=dict(document.metadata),
            )
        )
    return chunks


def chunk_documents(
    documents: List[RagSourceDocument],
    *,
    chunk_size: int = 420,
    chunk_overlap: int = 60,
) -> List[RagChunk]:
    """Chunk a collection of RagSourceDocuments sequentially."""
    all_chunks: List[RagChunk] = []
    for doc in documents:
        all_chunks.extend(
            chunk_document(doc, chunk_size=chunk_size, chunk_overlap=chunk_overlap)
        )
    return all_chunks
