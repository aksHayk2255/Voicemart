"""Modular Retrieval-Augmented Generation (RAG) & FAISS package for VoiceMart AI."""

from app.rag.document_chunker import RagChunk, chunk_document, chunk_documents
from app.rag.document_loader import (
    RagSourceDocument,
    load_all_rag_documents,
    sanitize_untrusted_text,
)
from app.rag.embedding_service import (
    EmbeddingProvider,
    EmbeddingService,
    GoogleGenAIEmbeddingProvider,
    LocalSemanticEmbeddingProvider,
    SentenceTransformerEmbeddingProvider,
)
from app.rag.index_manager import RagIndexManager
from app.rag.rag_service import GroundedEvidenceBundle, RagService, inspect_specification_coverage
from app.rag.retrieval_service import (
    RetrievalResponse,
    RetrievalService,
    RetrievedKnowledgeEvidence,
    RetrievedProductMatch,
)
from app.rag.vector_store import FaissVectorStore, VectorSearchHit

__all__ = [
    "EmbeddingProvider",
    "EmbeddingService",
    "FaissVectorStore",
    "GoogleGenAIEmbeddingProvider",
    "GroundedEvidenceBundle",
    "LocalSemanticEmbeddingProvider",
    "RagChunk",
    "RagIndexManager",
    "RagService",
    "RagSourceDocument",
    "RetrievalResponse",
    "RetrievalService",
    "RetrievedKnowledgeEvidence",
    "RetrievedProductMatch",
    "SentenceTransformerEmbeddingProvider",
    "VectorSearchHit",
    "chunk_document",
    "chunk_documents",
    "inspect_specification_coverage",
    "load_all_rag_documents",
    "sanitize_untrusted_text",
]
