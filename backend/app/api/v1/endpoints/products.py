"""Product catalog and admin product-management endpoints under /api/v1/products."""

from decimal import Decimal
from typing import List, Optional
import uuid

from fastapi import APIRouter, Depends, Query, status
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, get_rag_service, require_admin
from app.database.session import get_db
from app.models.product import Product
from app.models.user import User
from app.rag.rag_service import RagService
from app.schemas.product import (
    CategoryCreate,
    CategoryRead,
    CategoryUpdate,
    ProductCreate,
    ProductDeleteResponse,
    ProductListResponse,
    ProductRead,
    ProductUpdate,
    StockUpdateRequest,
)
from app.schemas.recommendation import SimilarProductsResponse
from app.services import product_intelligence_service, product_service, recommendation_service


def _maybe_sync_rag(db: Session, rag_service: RagService) -> None:
    """Incrementally sync FAISS when running on PostgreSQL or with an isolated test store."""
    try:
        dialect = db.bind.dialect.name if db.bind is not None else ""
        index_dir = str(rag_service.retrieval_service.index_manager.store._dir)
        is_default_disk = index_dir.replace("\\", "/").endswith("/data/faiss_index")
        if dialect == "sqlite" and is_default_disk:
            return
        rag_service.retrieval_service.index_manager.ensure_index_ready(db)
    except Exception:
        pass

router = APIRouter(prefix="/products", tags=["Products"])


@router.get(
    "/categories",
    response_model=List[CategoryRead],
    summary="List active product categories",
)
def get_categories(db: Session = Depends(get_db)) -> List[CategoryRead]:
    return product_service.list_categories(db=db)


@router.post(
    "/categories",
    response_model=CategoryRead,
    status_code=status.HTTP_201_CREATED,
    summary="Create a product category (Admin only)",
)
def create_category_endpoint(
    payload: CategoryCreate,
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
) -> CategoryRead:
    return product_service.create_category(db=db, payload=payload)


@router.put(
    "/categories/{category_id}",
    response_model=CategoryRead,
    summary="Update a product category (Admin only)",
)
def update_category_endpoint(
    category_id: str,
    payload: CategoryUpdate,
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
) -> CategoryRead:
    return product_service.update_category(
        db=db,
        category_id=category_id,
        payload=payload,
    )


@router.get(
    "/categories/{category_id}/products",
    response_model=ProductListResponse,
    summary="List paginated products in a category",
)
def get_category_products(
    category_id: str,
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    min_price: Optional[Decimal] = Query(default=None, ge=0),
    max_price: Optional[Decimal] = Query(default=None, ge=0),
    sort_by: product_service.SortByField = Query(default="created_at"),
    sort_order: product_service.SortOrder = Query(default="desc"),
    in_stock: Optional[bool] = Query(default=None),
    db: Session = Depends(get_db),
) -> ProductListResponse:
    return product_service.list_products(
        db=db,
        page=page,
        page_size=page_size,
        category_id=category_id,
        min_price=min_price,
        max_price=max_price,
        sort_by=sort_by,
        sort_order=sort_order,
        in_stock=in_stock,
    )


@router.get(
    "/search",
    response_model=ProductListResponse,
    summary="Search products across name, brand, description, and category",
)
def search_products(
    q: str = Query(default="", max_length=200),
    category_id: Optional[str] = Query(default=None),
    min_price: Optional[Decimal] = Query(default=None, ge=0),
    max_price: Optional[Decimal] = Query(default=None, ge=0),
    sort_by: product_service.SortByField = Query(default="created_at"),
    sort_order: product_service.SortOrder = Query(default="desc"),
    in_stock: Optional[bool] = Query(default=None),
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    db: Session = Depends(get_db),
) -> ProductListResponse:
    return product_service.list_products(
        db=db,
        page=page,
        page_size=page_size,
        category_id=category_id,
        search=q,
        min_price=min_price,
        max_price=max_price,
        sort_by=sort_by,
        sort_order=sort_order,
        in_stock=in_stock,
    )


@router.get(
    "/featured",
    response_model=List[ProductRead],
    summary="List featured and in-stock catalog products",
)
def get_featured_products(
    limit: int = Query(default=8, ge=1, le=20),
    db: Session = Depends(get_db),
) -> List[ProductRead]:
    return product_service.list_featured_products(db=db, limit=limit)


@router.get(
    "",
    response_model=ProductListResponse,
    summary="List paginated products with filtering and sorting",
)
def list_products_endpoint(
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    category_id: Optional[str] = Query(default=None),
    search: Optional[str] = Query(default=None, max_length=200),
    min_price: Optional[Decimal] = Query(default=None, ge=0),
    max_price: Optional[Decimal] = Query(default=None, ge=0),
    sort_by: product_service.SortByField = Query(default="created_at"),
    sort_order: product_service.SortOrder = Query(default="desc"),
    in_stock: Optional[bool] = Query(default=None),
    db: Session = Depends(get_db),
) -> ProductListResponse:
    return product_service.list_products(
        db=db,
        page=page,
        page_size=page_size,
        category_id=category_id,
        search=search,
        min_price=min_price,
        max_price=max_price,
        sort_by=sort_by,
        sort_order=sort_order,
        in_stock=in_stock,
    )


@router.post(
    "",
    response_model=ProductRead,
    status_code=status.HTTP_201_CREATED,
    summary="Create a product (Admin only)",
)
def create_product_endpoint(
    payload: ProductCreate,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    rag_service: RagService = Depends(get_rag_service),
) -> ProductRead:
    created = product_service.create_product(db=db, payload=payload)
    product_row = db.get(Product, created.id)
    if product_row is not None:
        product_intelligence_service.record_price_observation(
            db,
            product=product_row,
            source="admin_catalog_create",
            is_authorized=True,
        )
        product_intelligence_service.log_admin_action(
            db,
            user=admin,
            action="create_product",
            target_type="product",
            target_id=str(product_row.id),
            details={"sku": product_row.sku},
        )
        db.commit()
    _maybe_sync_rag(db, rag_service)
    return created


@router.get(
    "/{product_id}/similar",
    response_model=SimilarProductsResponse,
    summary="List semantically similar products retrieved from FAISS & grounded in PostgreSQL",
)
def get_similar_products_endpoint(
    product_id: uuid.UUID,
    limit: int = Query(default=5, ge=1, le=15),
    _user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    rag_service: RagService = Depends(get_rag_service),
) -> SimilarProductsResponse:
    return recommendation_service.get_similar_products(
        db,
        product_id=product_id,
        limit=limit,
        rag_service=rag_service,
    )


@router.get(
    "/{product_id}",
    response_model=ProductRead,
    summary="Get complete product details by ID",
)
def get_product_endpoint(
    product_id: str,
    db: Session = Depends(get_db),
) -> ProductRead:
    return product_service.get_product_by_id(db=db, product_id=product_id)


@router.put(
    "/{product_id}",
    response_model=ProductRead,
    summary="Update product details (Admin only)",
)
def update_product_endpoint(
    product_id: str,
    payload: ProductUpdate,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    rag_service: RagService = Depends(get_rag_service),
) -> ProductRead:
    prev_product = product_service.get_product_by_id(db=db, product_id=product_id)
    prev_price = prev_product.price
    updated = product_service.update_product(
        db=db,
        product_id=product_id,
        payload=payload,
    )
    product_row = db.get(Product, updated.id)
    if product_row is not None:
        product_intelligence_service.record_price_observation(
            db,
            product=product_row,
            previous_price=prev_price,
            source="admin_catalog_update",
            is_authorized=True,
        )
        product_intelligence_service.log_admin_action(
            db,
            user=admin,
            action="update_product",
            target_type="product",
            target_id=str(product_row.id),
            details={"sku": product_row.sku},
        )
        db.commit()
    _maybe_sync_rag(db, rag_service)
    return updated


@router.patch(
    "/{product_id}/stock",
    response_model=ProductRead,
    summary="Update product stock quantity (Admin only)",
)
def update_product_stock_endpoint(
    product_id: str,
    payload: StockUpdateRequest,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    rag_service: RagService = Depends(get_rag_service),
) -> ProductRead:
    updated = product_service.update_product_stock(
        db=db,
        product_id=product_id,
        stock_quantity=payload.stock_quantity,
    )
    product_row = db.get(Product, updated.id)
    if product_row is not None:
        product_intelligence_service.record_price_observation(
            db,
            product=product_row,
            previous_price=product_row.price,
            source="admin_stock_update",
            is_authorized=True,
        )
        product_intelligence_service.log_admin_action(
            db,
            user=admin,
            action="update_product_stock",
            target_type="product",
            target_id=str(product_row.id),
            details={"stock_quantity": payload.stock_quantity},
        )
        db.commit()
    _maybe_sync_rag(db, rag_service)
    return updated


@router.delete(
    "/{product_id}",
    response_model=ProductDeleteResponse,
    summary="Deactivate a product (Admin only)",
)
def delete_product_endpoint(
    product_id: str,
    db: Session = Depends(get_db),
    admin: User = Depends(require_admin),
    rag_service: RagService = Depends(get_rag_service),
) -> ProductDeleteResponse:
    deleted = product_service.deactivate_product(db=db, product_id=product_id)
    product_intelligence_service.log_admin_action(
        db,
        user=admin,
        action="deactivate_product",
        target_type="product",
        target_id=str(product_id),
    )
    db.commit()
    _maybe_sync_rag(db, rag_service)
    return deleted
