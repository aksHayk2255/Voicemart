"""Application configuration loaded safely from environment variables."""

from functools import lru_cache
import json
from typing import Annotated, List

from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict


class Settings(BaseSettings):
    """Centralized backend settings. Secrets must be supplied via environment."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=False,
        extra="ignore",
    )

    app_name: str = "VoiceMart AI"
    app_version: str = "0.1.0"
    environment: str = "development"
    debug: bool = False
    api_v1_prefix: str = "/api/v1"
    log_level: str = "INFO"
    expose_docs_in_production: bool = False

    # CORS
    cors_origins: Annotated[List[str], NoDecode] = Field(
        default_factory=lambda: ["http://localhost", "http://10.0.2.2"]
    )

    # Database & Pooling
    database_url: str = Field(
        default="postgresql+psycopg://postgres:postgres@localhost:5432/voicemart_ai",
        description="PostgreSQL connection string supplied via DATABASE_URL.",
    )
    db_pool_size: int = Field(default=20, ge=1, le=100)
    db_max_overflow: int = Field(default=10, ge=0, le=100)
    db_pool_timeout: int = Field(default=30, ge=5, le=120)
    db_ssl_mode: str = Field(default="")

    # Security / JWT (placeholders only; never hardcode production secrets)
    jwt_secret_key: str = Field(default="CHANGE_ME_IN_ENV")
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 60

    # Rate Limiting
    rate_limit_enabled: bool = True
    rate_limit_login_per_minute: int = Field(default=60, ge=0, le=5000)
    rate_limit_register_per_minute: int = Field(default=30, ge=0, le=5000)
    rate_limit_assistant_per_minute: int = Field(default=120, ge=0, le=5000)
    rate_limit_catalog_import_per_minute: int = Field(default=30, ge=0, le=5000)
    rate_limit_checkout_per_minute: int = Field(default=60, ge=0, le=5000)

    # AI Integration (Phase 7: Google Gen AI SDK)
    gemini_api_key: str = Field(default="")
    gemini_model: str = Field(default="gemini-2.5-flash")
    gemini_timeout_seconds: float = Field(default=20.0, ge=1.0, le=120.0)
    gemini_max_retries: int = Field(default=2, ge=0, le=5)
    gemini_usage_logging_enabled: bool = Field(default=True)
    assistant_max_history_messages: int = Field(default=12, ge=2, le=50)

    # LangGraph Multi-Agent Orchestration (Phase 8 & Phase 10)
    agent_max_iterations: int = Field(default=14, ge=4, le=30)
    agent_max_budget_retries: int = Field(default=1, ge=0, le=3)
    agent_timeout_seconds: float = Field(default=25.0, ge=1.0, le=120.0)

    # RAG & FAISS Vector Recommendations (Phase 10)
    embedding_provider: str = Field(default="auto")
    embedding_model: str = Field(default="local-semantic-v1")
    gemini_embedding_model: str = Field(default="gemini-embedding-001")
    embedding_dimension: int = Field(default=384, ge=64, le=3072)
    faiss_index_dir: str = Field(default="data/faiss_index")
    rag_chunk_size: int = Field(default=420, ge=120, le=2000)
    rag_chunk_overlap: int = Field(default=60, ge=0, le=400)
    rag_top_k: int = Field(default=8, ge=1, le=50)
    rag_similarity_threshold: float = Field(default=0.12, ge=0.0, le=1.0)
    rag_index_version: str = Field(default="v1")

    # Real-Time Product Intelligence & External Catalog Integration (Phase 11)
    price_freshness_ttl_minutes: int = Field(default=1440, ge=1, le=43200)
    catalog_import_max_bytes: int = Field(default=2_097_152, ge=1024, le=10_485_760)
    catalog_external_sync_enabled: bool = Field(default=False)
    catalog_feed_url: str = Field(default="")
    catalog_feed_timeout_seconds: float = Field(default=10.0, ge=1.0, le=60.0)

    # Privacy & Data Retention (Phase 12)
    user_data_retention_days: int = Field(default=365, ge=30, le=3650)

    # Zero-cost ephemeral deployment lifecycle hooks (opt-in)
    auto_seed_empty_db: bool = False
    rebuild_faiss_on_start: bool = False

    @property
    def is_production(self) -> bool:
        return self.environment.strip().lower() == "production"

    @property
    def is_gemini_configured(self) -> bool:
        """Return True when GEMINI_API_KEY is present and not a template placeholder."""
        key = (self.gemini_api_key or "").strip()
        if not key:
            return False
        upper = key.upper()
        if "REPLACE" in upper or "YOUR_" in upper or upper.startswith("CHANGE_ME"):
            return False
        return True

    @field_validator("database_url", mode="before")
    @classmethod
    def normalize_database_url(cls, value: object) -> str:
        url = str(value or "").strip()
        if url.startswith("postgres://"):
            return "postgresql+psycopg://" + url[len("postgres://") :]
        if url.startswith("postgresql://"):
            return "postgresql+psycopg://" + url[len("postgresql://") :]
        return url

    @field_validator("cors_origins", mode="before")
    @classmethod
    def parse_cors_origins(cls, value: object) -> List[str]:
        if isinstance(value, str):
            stripped = value.strip()
            if stripped.startswith("["):
                parsed = json.loads(stripped)
                if isinstance(parsed, list):
                    return [str(item).strip() for item in parsed if str(item).strip()]
            return [origin.strip() for origin in stripped.split(",") if origin.strip()]
        if isinstance(value, list):
            return [str(item).strip() for item in value if str(item).strip()]
        return ["*"]

    @model_validator(mode="after")
    def validate_production_constraints(self) -> "Settings":
        self.environment = self.environment.strip().lower()
        self.log_level = self.log_level.strip().upper() or "INFO"

        if self.is_production:
            self.debug = False

            secret = (self.jwt_secret_key or "").strip()
            if (
                not secret
                or len(secret) < 32
                or secret.upper().startswith("CHANGE_ME")
                or "REPLACE" in secret.upper()
            ):
                raise ValueError(
                    "Production startup blocked: JWT_SECRET_KEY must be at least 32 characters and non-default."
                )

            db_clean = (self.database_url or "").strip()
            if (
                not db_clean
                or not db_clean.startswith("postgresql")
                or "YOUR_DB_PASSWORD" in db_clean
            ):
                raise ValueError(
                    "Production startup blocked: DATABASE_URL must be a configured PostgreSQL URL."
                )

            if not self.cors_origins or "*" in self.cors_origins:
                raise ValueError(
                    "Production startup blocked: CORS_ORIGINS must specify explicit origins without '*'."
                )

        return self


@lru_cache
def get_settings() -> Settings:
    """Return cached settings instance."""
    return Settings()
