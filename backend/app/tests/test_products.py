"""Automated tests for Phase 6 Product Catalog APIs, admin RBAC, and idempotent seeding."""

from decimal import Decimal

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

import app.models  # noqa: F401
from app.core.config import Settings, get_settings
from app.core.security import create_access_token, hash_password
from app.database.base import Base
from app.database.seed import seed_catalog
from app.database.session import get_db
from app.main import app
from app.models.product import Category, Product
from app.models.user import User


@pytest.fixture()
def test_settings() -> Settings:
    return Settings(
        environment="test",
        database_url="sqlite:///:memory:",
        jwt_secret_key="test-only-signing-secret-with-sufficient-entropy-0123456789",
        jwt_algorithm="HS256",
        access_token_expire_minutes=30,
    )


@pytest.fixture()
def db_session_factory():
    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    TestingSessionLocal = sessionmaker(
        bind=engine,
        autocommit=False,
        autoflush=False,
        expire_on_commit=False,
    )
    Base.metadata.create_all(bind=engine)
    with TestingSessionLocal() as db:
        seed_catalog(db)

    yield TestingSessionLocal

    Base.metadata.drop_all(bind=engine)


@pytest.fixture()
def client(db_session_factory, test_settings: Settings):
    def override_get_db():
        db: Session = db_session_factory()
        try:
            yield db
        finally:
            db.close()

    def override_get_settings() -> Settings:
        return test_settings

    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_settings] = override_get_settings

    with TestClient(app) as test_client:
        yield test_client

    app.dependency_overrides.clear()


def _create_user_token(
    db_session_factory,
    settings: Settings,
    *,
    email: str,
    role: str,
) -> str:
    with db_session_factory() as db:
        user = User(
            email=email,
            hashed_password=hash_password("Password123"),
            full_name=f"Test {role.title()}",
            role=role,
            is_active=True,
        )
        db.add(user)
        db.commit()
        db.refresh(user)
        return create_access_token(subject=str(user.id), settings=settings)


def test_repeated_seeding_is_idempotent(db_session_factory) -> None:
    with db_session_factory() as db:
        cats_1, prods_1 = seed_catalog(db)
        cats_2, prods_2 = seed_catalog(db)

        assert cats_1 == 5 and cats_2 == 5
        assert prods_1 == 45 and prods_2 == 45

        total_cats = db.scalar(select(func.count(Category.id)))
        total_prods = db.scalar(select(func.count(Product.id)))
        assert total_cats == 5
        assert total_prods == 45


def test_product_listing_and_pagination(client: TestClient) -> None:
    page1 = client.get("/api/v1/products?page=1&page_size=20")
    assert page1.status_code == 200
    body1 = page1.json()
    assert body1["total"] == 45
    assert body1["page"] == 1
    assert body1["page_size"] == 20
    assert body1["total_pages"] == 3
    assert len(body1["items"]) == 20

    page3 = client.get("/api/v1/products?page=3&page_size=20")
    assert page3.status_code == 200
    assert len(page3.json()["items"]) == 5


def test_product_details_and_unknown_404(client: TestClient) -> None:
    listing = client.get("/api/v1/products?page=1&page_size=1").json()
    product_id = listing["items"][0]["id"]

    details = client.get(f"/api/v1/products/{product_id}")
    assert details.status_code == 200
    data = details.json()
    assert data["id"] == product_id
    assert data["brand"]
    assert data["category"]["name"]
    assert "availability_status" in data

    missing_uuid = client.get(
        "/api/v1/products/00000000-0000-0000-0000-000000000000"
    )
    assert missing_uuid.status_code == 404

    malformed = client.get("/api/v1/products/not-a-valid-uuid")
    assert malformed.status_code == 404


def test_product_search_and_category_filtering(client: TestClient) -> None:
    search_resp = client.get("/api/v1/products/search?q=laptop")
    assert search_resp.status_code == 200
    items = search_resp.json()["items"]
    assert len(items) >= 4
    assert any("ASUS" in item["name"] for item in items)

    # Category list & category products
    cats_resp = client.get("/api/v1/products/categories")
    assert cats_resp.status_code == 200
    categories = cats_resp.json()
    assert len(categories) == 5

    lighting = next(c for c in categories if c["slug"] == "lighting")
    cat_prods = client.get(
        f"/api/v1/products/categories/{lighting['id']}/products"
    )
    assert cat_prods.status_code == 200
    assert cat_prods.json()["total"] == 9
    assert all(
        item["category"]["slug"] == "lighting"
        for item in cat_prods.json()["items"]
    )


def test_price_stock_sorting_and_featured_filters(client: TestClient) -> None:
    # Price filtering + sorting ascending
    resp = client.get(
        "/api/v1/products?min_price=1000&max_price=2000&sort_by=price&sort_order=asc"
    )
    assert resp.status_code == 200
    items = resp.json()["items"]
    assert len(items) > 0
    prices = [Decimal(item["effective_price"]) for item in items]
    assert all(Decimal("1000") <= p <= Decimal("2000") for p in prices)
    assert prices == sorted(prices)

    # Invalid range
    bad_range = client.get("/api/v1/products?min_price=5000&max_price=1000")
    assert bad_range.status_code == 422

    # In-stock filtering
    in_stock = client.get("/api/v1/products?in_stock=true&page_size=100").json()
    out_of_stock = client.get("/api/v1/products?in_stock=false&page_size=100").json()
    assert in_stock["total"] == 43
    assert out_of_stock["total"] == 2
    assert all(item["is_available"] is True for item in in_stock["items"])
    assert all(item["stock_quantity"] == 0 for item in out_of_stock["items"])

    # Featured products
    featured = client.get("/api/v1/products/featured?limit=6")
    assert featured.status_code == 200
    featured_items = featured.json()
    assert len(featured_items) == 6
    assert all(item["is_featured"] is True for item in featured_items)


def test_admin_rbac_and_product_management(
    client: TestClient,
    db_session_factory,
    test_settings: Settings,
) -> None:
    # Registration cannot assign admin role even if attempted
    reg = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Regular Shopper",
            "email": "shopper.rbac@example.com",
            "password": "Password123",
            "role": "admin",
        },
    )
    assert reg.status_code == 201
    assert reg.json()["user"]["role"] == "customer"
    customer_token = reg.json()["access_token"]

    product_payload = {
        "sku": "VM-TEST-999",
        "name": "Braille Label Maker",
        "brand": "Perkins",
        "description": "Tactile Braille labeler for household organization.",
        "price": "2499.00",
        "currency": "INR",
        "stock_quantity": 10,
    }

    # Unauthenticated -> 401
    unauth = client.post("/api/v1/products", json=product_payload)
    assert unauth.status_code == 401

    # Customer -> 403
    cust_headers = {"Authorization": f"Bearer {customer_token}"}
    cust_resp = client.post(
        "/api/v1/products",
        json=product_payload,
        headers=cust_headers,
    )
    assert cust_resp.status_code == 403

    # Admin -> 201 create, 200 update, 200 stock update, 200 deactivate
    admin_token = _create_user_token(
        db_session_factory,
        test_settings,
        email="admin.catalog@example.com",
        role="admin",
    )
    admin_headers = {"Authorization": f"Bearer {admin_token}"}

    cat_create = client.post(
        "/api/v1/products/categories",
        json={"name": "Braille Tools", "slug": "braille-tools"},
        headers=admin_headers,
    )
    assert cat_create.status_code == 201
    cat_id = cat_create.json()["id"]

    product_payload["category_id"] = cat_id
    created = client.post(
        "/api/v1/products",
        json=product_payload,
        headers=admin_headers,
    )
    assert created.status_code == 201
    prod_id = created.json()["id"]
    assert created.json()["sku"] == "VM-TEST-999"

    updated = client.put(
        f"/api/v1/products/{prod_id}",
        json={"discount_price": "2199.00"},
        headers=admin_headers,
    )
    assert updated.status_code == 200
    assert Decimal(updated.json()["effective_price"]) == Decimal("2199.00")

    stock_updated = client.patch(
        f"/api/v1/products/{prod_id}/stock",
        json={"stock_quantity": 0},
        headers=admin_headers,
    )
    assert stock_updated.status_code == 200
    assert stock_updated.json()["availability_status"] == "Out of Stock"

    deleted = client.delete(
        f"/api/v1/products/{prod_id}",
        headers=admin_headers,
    )
    assert deleted.status_code == 200
    assert deleted.json()["product"]["is_active"] is False

    # Deactivated product is excluded from public detail endpoint
    hidden = client.get(f"/api/v1/products/{prod_id}")
    assert hidden.status_code == 404


def test_seeded_products_have_static_ecommerce_images(client: TestClient) -> None:
    from pathlib import Path

    listing = client.get("/api/v1/products?page=1&page_size=50")
    assert listing.status_code == 200
    items = listing.json()["items"]
    assert len(items) == 45

    static_root = Path(__file__).resolve().parents[2] / "static"
    for item in items:
        image_url = item["image_url"]
        assert image_url and image_url.startswith("/static/products/"), item["sku"]
        file_path = static_root / image_url.removeprefix("/static/")
        assert file_path.is_file(), f"Missing static image file: {file_path}"

    sample_resp = client.get(items[0]["image_url"])
    assert sample_resp.status_code == 200
    assert sample_resp.headers["content-type"].startswith("image/")
