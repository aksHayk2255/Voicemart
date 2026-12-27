"""Export all ORM models so Alembic and metadata discovery find them."""

from app.models.catalog_intelligence import (
    AdminAuditLog,
    Brand,
    CatalogImportJob,
    ExternalCatalogSource,
    ProductExternalMapping,
    ProductPriceObservation,
    ProductReviewSummary,
    ProductVariant,
)
from app.models.knowledge import (
    ProductKnowledgeDocument,
    UserRecommendationPreference,
)
from app.models.product import Category, Product
from app.models.shopping import (
    CartItem,
    ConversationMessage,
    Order,
    OrderItem,
    ShoppingCart,
    ShoppingSession,
)
from app.models.user import User, UserPreference

__all__ = [
    "AdminAuditLog",
    "Brand",
    "CartItem",
    "CatalogImportJob",
    "Category",
    "ConversationMessage",
    "ExternalCatalogSource",
    "Order",
    "OrderItem",
    "Product",
    "ProductExternalMapping",
    "ProductKnowledgeDocument",
    "ProductPriceObservation",
    "ProductReviewSummary",
    "ProductVariant",
    "ShoppingCart",
    "ShoppingSession",
    "User",
    "UserPreference",
    "UserRecommendationPreference",
]
