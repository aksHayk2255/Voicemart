"""Configurable embedding provider abstraction with caching for RAG."""

from abc import ABC, abstractmethod
from collections import OrderedDict
import hashlib
import logging
import math
import re
from typing import Any, Dict, List, Optional, Sequence

import numpy as np
from google import genai
from google.genai import types as genai_types

from app.core.config import Settings, get_settings

logger = logging.getLogger("app.rag.embeddings")

# Domain concept synonyms bridging natural shopping speech to catalog terminology.
_DOMAIN_EXPANSIONS: Dict[str, tuple[str, ...]] = {
    "programming": ("coding", "developer", "software", "ide", "compiler", "ram", "ssd", "laptop"),
    "coding": ("programming", "developer", "software", "laptop", "keyboard"),
    "developer": ("programming", "coding", "laptop", "workstation"),
    "student": ("studying", "study", "school", "college", "homework", "affordable"),
    "studying": ("study", "student", "desk", "reading", "ergonomic"),
    "comfortable": ("ergonomic", "lumbar", "cushion", "padded", "support", "mesh"),
    "ergonomic": ("comfortable", "lumbar", "posture", "adjustable", "support"),
    "long": ("extended", "hours", "allday", "fatigue"),
    "hours": ("long", "extended", "work", "ergonomic", "lumbar"),
    "chair": ("seating", "seat", "task", "study", "office", "lumbar"),
    "table": ("desk", "workstation", "writing", "study"),
    "lamp": ("light", "lighting", "led", "brightness", "desk"),
    "laptop": ("notebook", "computer", "processor", "ram", "ssd", "portable"),
    "phone": ("smartphone", "mobile", "android", "handset", "camera", "battery"),
    "smartphone": ("phone", "mobile", "android", "camera", "battery"),
    "camera": ("megapixel", "ois", "lens", "photo", "sensor", "video"),
    "battery": ("mah", "backup", "charging", "fast", "endurance", "portable"),
    "affordable": ("budget", "cheap", "economical", "value", "under"),
    "cheap": ("affordable", "budget", "economical", "value"),
    "budget": ("affordable", "cheap", "economical", "cost"),
    "headphones": ("earphones", "audio", "anc", "noise", "wireless", "bluetooth"),
    "blind": ("accessible", "tactile", "braille", "voice", "talking", "audio"),
    "accessible": ("blind", "tactile", "voice", "talking", "highcontrast"),
}


class EmbeddingProvider(ABC):
    """Abstract interface allowing seamless switching across local or cloud embedding models."""

    @property
    @abstractmethod
    def model_name(self) -> str:
        """Identifier of the underlying embedding model."""

    @property
    @abstractmethod
    def dimension(self) -> int:
        """Output vector dimensionality."""

    @abstractmethod
    def embed_documents(self, texts: Sequence[str]) -> np.ndarray:
        """Return float32 matrix of shape (len(texts), dimension), L2-normalized."""

    def embed_query(self, text: str) -> np.ndarray:
        """Return L2-normalized 1D float32 query vector of shape (dimension,)."""
        mat = self.embed_documents([text])
        return mat[0] if len(mat) > 0 else np.zeros((self.dimension,), dtype=np.float32)


class LocalSemanticEmbeddingProvider(EmbeddingProvider):
    """Lightweight CPU deterministic semantic embedder supporting arbitrary configurable dimensions."""

    def __init__(self, *, dimension: int = 384, model_name: str = "local-semantic-v1") -> None:
        self._dimension = max(64, int(dimension))
        self._model_name = model_name

    @property
    def model_name(self) -> str:
        return self._model_name

    @property
    def dimension(self) -> int:
        return self._dimension

    def _tokenize(self, text: str) -> List[tuple[str, float]]:
        lowered = re.sub(r"[^a-z0-9\s]", " ", text.lower())
        raw_tokens = [tok for tok in lowered.split() if len(tok) >= 2]
        weighted: List[tuple[str, float]] = []
        seen_expansions: set[str] = set()

        for idx, tok in enumerate(raw_tokens):
            weighted.append((f"w:{tok}", 1.4))
            # Stem simple plural/verb suffixes lightly
            stem = tok[:-1] if len(tok) > 4 and tok.endswith("s") else tok
            if stem != tok:
                weighted.append((f"w:{stem}", 1.1))
            # Adjacent bigrams capture compound specs (e.g., "16gb ram", "long hours", "study chair")
            if idx + 1 < len(raw_tokens):
                weighted.append((f"bg:{tok}_{raw_tokens[idx + 1]}", 1.25))
            # Domain synonym bridges
            expansions = _DOMAIN_EXPANSIONS.get(tok) or _DOMAIN_EXPANSIONS.get(stem)
            if expansions:
                for syn in expansions:
                    if syn not in seen_expansions:
                        seen_expansions.add(syn)
                        weighted.append((f"w:{syn}", 0.55))
            # Subword character trigrams catch morphology & partial product terms
            padded = f"^{tok}$"
            if len(padded) >= 3:
                for i in range(len(padded) - 2):
                    weighted.append((f"c:{padded[i:i + 3]}", 0.35))
        return weighted

    def _embed_single(self, text: str) -> np.ndarray:
        vec = np.zeros((self._dimension,), dtype=np.float32)
        features = self._tokenize(text)
        if not features:
            return vec

        # Signed feature projection into configurable vector space
        for token, weight in features:
            digest = hashlib.blake2b(token.encode("utf-8"), digest_size=8).digest()
            raw_int = int.from_bytes(digest, byteorder="little", signed=False)
            bucket = raw_int % self._dimension
            sign = 1.0 if ((raw_int >> 11) & 1) == 0 else -1.0
            vec[bucket] += sign * weight

        norm = float(math.sqrt(float(np.dot(vec, vec))))
        if norm > 1e-8:
            vec /= norm
        return vec

    def embed_documents(self, texts: Sequence[str]) -> np.ndarray:
        if not texts:
            return np.zeros((0, self._dimension), dtype=np.float32)
        rows = [self._embed_single(t) for t in texts]
        return np.vstack(rows).astype(np.float32)


class GoogleGenAIEmbeddingProvider(EmbeddingProvider):
    """Google Gemini text embedding provider via official google-genai SDK."""

    def __init__(
        self,
        *,
        api_key: str,
        model_name: str = "gemini-embedding-001",
        dimension: int = 384,
        timeout_seconds: float = 20.0,
        client: Optional[Any] = None,
    ) -> None:
        self._api_key = api_key
        self._model_name = model_name
        self._dimension = dimension
        self._timeout_seconds = timeout_seconds
        self._client = client

    @property
    def model_name(self) -> str:
        return self._model_name

    @property
    def dimension(self) -> int:
        return self._dimension

    def _get_client(self) -> Any:
        if self._client is not None:
            return self._client
        timeout_ms = max(1000, int(self._timeout_seconds * 1000))
        return genai.Client(
            api_key=self._api_key.strip(),
            http_options=genai_types.HttpOptions(timeout=timeout_ms),
        )

    def embed_documents(self, texts: Sequence[str]) -> np.ndarray:
        if not texts:
            return np.zeros((0, self._dimension), dtype=np.float32)
        client = self._get_client()
        vectors: List[np.ndarray] = []
        # Process in safe batches
        batch_size = 32
        for i in range(0, len(texts), batch_size):
            batch = list(texts[i : i + batch_size])
            response = client.models.embed_content(
                model=self._model_name,
                contents=batch,
                config=genai_types.EmbedContentConfig(
                    output_dimensionality=self._dimension,
                ),
            )
            embeddings = getattr(response, "embeddings", None) or []
            for emb in embeddings:
                arr = np.asarray(getattr(emb, "values", []), dtype=np.float32)
                if len(arr) != self._dimension:
                    padded = np.zeros((self._dimension,), dtype=np.float32)
                    copy_len = min(len(arr), self._dimension)
                    padded[:copy_len] = arr[:copy_len]
                    arr = padded
                norm = float(np.linalg.norm(arr))
                if norm > 1e-8:
                    arr = arr / norm
                vectors.append(arr)
        return np.vstack(vectors).astype(np.float32) if vectors else np.zeros((0, self._dimension), dtype=np.float32)


class SentenceTransformerEmbeddingProvider(EmbeddingProvider):
    """Optional Sentence Transformers embedding backend when sentence-transformers is installed."""

    def __init__(self, model_name: str = "all-MiniLM-L6-v2", dimension: int = 384) -> None:
        from sentence_transformers import SentenceTransformer  # type: ignore

        self._model = SentenceTransformer(model_name)
        self._model_name = model_name
        self._dimension = int(self._model.get_sentence_embedding_dimension() or dimension)

    @property
    def model_name(self) -> str:
        return self._model_name

    @property
    def dimension(self) -> int:
        return self._dimension

    def embed_documents(self, texts: Sequence[str]) -> np.ndarray:
        if not texts:
            return np.zeros((0, self._dimension), dtype=np.float32)
        arr = self._model.encode(list(texts), normalize_embeddings=True)
        return np.asarray(arr, dtype=np.float32)


class EmbeddingService:
    """High-level cached embedding orchestrator supporting fallback across providers."""

    def __init__(
        self,
        settings: Optional[Settings] = None,
        *,
        provider: Optional[EmbeddingProvider] = None,
        cache_capacity: int = 256,
    ) -> None:
        self._settings = settings or get_settings()
        self._provider = provider or self._build_provider(self._settings)
        self._cache: OrderedDict[str, np.ndarray] = OrderedDict()
        self._cache_capacity = max(16, int(cache_capacity))

    def _build_provider(self, settings: Settings) -> EmbeddingProvider:
        choice = (settings.embedding_provider or "auto").strip().lower()
        if choice == "google_genai" and settings.is_gemini_configured:
            return GoogleGenAIEmbeddingProvider(
                api_key=settings.gemini_api_key,
                model_name=settings.gemini_embedding_model,
                dimension=settings.embedding_dimension,
                timeout_seconds=settings.gemini_timeout_seconds,
            )
        if choice == "sentence_transformers":
            try:
                return SentenceTransformerEmbeddingProvider(
                    model_name=settings.embedding_model,
                    dimension=settings.embedding_dimension,
                )
            except Exception as exc:
                logger.warning("sentence_transformers unavailable (%s); falling back to local_semantic", exc)

        # In auto or local_semantic mode, default cleanly to offline CPU embeddings when Gemini isn't forced.
        return LocalSemanticEmbeddingProvider(
            dimension=settings.embedding_dimension,
            model_name=settings.embedding_model or "local-semantic-v1",
        )

    @property
    def model_name(self) -> str:
        return self._provider.model_name

    @property
    def dimension(self) -> int:
        return self._provider.dimension

    def embed_documents(self, texts: Sequence[str]) -> np.ndarray:
        if not texts:
            return np.zeros((0, self.dimension), dtype=np.float32)
        try:
            return self._provider.embed_documents(texts)
        except Exception as exc:
            logger.warning(
                "Primary embedding provider %s failed (%s); falling back cleanly to local_semantic",
                self.model_name,
                exc,
            )
            fallback = LocalSemanticEmbeddingProvider(dimension=self.dimension)
            self._provider = fallback
            return fallback.embed_documents(texts)

    def embed_query(self, query: str) -> np.ndarray:
        key = f"{self.model_name}:{self.dimension}:{query.strip().lower()}"
        cached = self._cache.get(key)
        if cached is not None:
            self._cache.move_to_end(key)
            return cached
        vec = self.embed_documents([query])[0]
        self._cache[key] = vec
        if len(self._cache) > self._cache_capacity:
            self._cache.popitem(last=False)
        return vec
