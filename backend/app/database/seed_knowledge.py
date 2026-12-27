"""Idempotent seeder for verified ProductKnowledgeDocument entries in PostgreSQL."""

from typing import Any, Dict, List, Optional

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.database.session import SessionLocal
from app.models.knowledge import ProductKnowledgeDocument
from app.models.product import Category, Product

CURATED_KNOWLEDGE_DOCS: List[Dict[str, Any]] = [
    {
        "title": "Programming Laptop Selection Guide for Students and Developers",
        "category_slug": "electronics",
        "sku": "VM-ELEC-001",
        "source": "VoiceMart Curated Hardware & Accessibility Guide v1",
        "source_type": "accessibility_guide",
        "content": (
            "ASUS VivoBook 15 Accessible Laptop provides 16GB RAM and 512GB NVMe SSD storage, "
            "making it reliable for Python, Flutter, VS Code, browser multitasking, and Docker study projects. "
            "Matte anti-glare finish reduces eye strain during long coding sessions."
        ),
        "use_cases": ["Programming and software engineering", "Flutter and backend development", "Screen-reader coding sessions"],
        "advantages": ["16GB RAM handles IDE and local databases smoothly", "Anti-glare 15.6-inch screen", "Dedicated tactile keyboard markings"],
        "limitations": ["No dedicated discrete GPU for 3D gaming", "Detailed battery runtime hours and chassis weight are not listed in catalog"],
    },
    {
        "title": "Budget Everyday & Coding Laptop Comparison Notes",
        "category_slug": "electronics",
        "sku": "VM-ELEC-002",
        "source": "VoiceMart Curated Hardware Guide v1",
        "source_type": "curated_editorial",
        "content": (
            "Lenovo IdeaPad Slim 3 Laptop offers lightweight portability and steady office/student performance under ₹50,000. "
            "Suitable for web programming, terminal tools, and online lectures, though heavier compilation workloads benefit from 16GB RAM models."
        ),
        "use_cases": ["College coursework", "Python scripting and web apps", "Portable daily work"],
        "advantages": ["Strong battery efficiency on travel days", "Balanced price-to-performance under ₹50,000"],
        "limitations": ["Base configuration has less multitasking headroom than 16GB developer laptops", "Exact nits brightness is unavailable"],
    },
    {
        "title": "Ergonomic Chair Guide for Long Working and Study Hours",
        "category_slug": "furniture",
        "sku": "VM-FURN-001",
        "source": "VoiceMart Ergonomics & Seating Guide v1",
        "source_type": "accessibility_guide",
        "content": (
            "ComfortMesh Ergonomic Study Chair features a breathable mesh backrest, contoured lumbar support, "
            "and pneumatic seat height adjustment designed to reduce lower-back fatigue during 6 to 8 hour study or coding sessions."
        ),
        "use_cases": ["Long working hours", "Daily studying at a desk", "Warm climates needing airflow"],
        "advantages": ["Breathable mesh prevents heat buildup", "Built-in lumbar curve supports posture", "Under ₹3,500 value price"],
        "limitations": ["Fixed armrests without 4D height adjustment", "Maximum weight rating is not published in catalog specifications"],
    },
    {
        "title": "Premium Task Seating for Full-Day Office Ergonomics",
        "category_slug": "furniture",
        "sku": "VM-FURN-006",
        "source": "VoiceMart Ergonomics & Seating Guide v1",
        "source_type": "manufacturer_spec",
        "content": (
            "ErgoRest Mesh Task Chair is engineered for extended full-day desk shifts with synchronized tilt tension "
            "and supportive lumbar cradle, offering firmer back support than entry-level visitor chairs."
        ),
        "use_cases": ["Full-day remote work", "Software engineering workstations", "Extended reading"],
        "advantages": ["Dedicated tilt-lock mechanism", "Higher ergonomic stability for long sessions"],
        "limitations": ["Higher cost than entry study chairs", "Detailed assembly dimensions unavailable in catalog"],
    },
    {
        "title": "Compact Study Seating Limitations for Extended Shifts",
        "category_slug": "furniture",
        "sku": "VM-FURN-007",
        "source": "VoiceMart Ergonomics & Seating Guide v1",
        "source_type": "curated_editorial",
        "content": (
            "BasicSeat Compact Visitor Chair prioritizes compact footprint and lowest budget price (₹2,199). "
            "Well suited for short guest seating or strict tight budgets, but lacks adjustable pneumatic height or lumbar padding."
        ),
        "use_cases": ["Tight under-₹8,000 multi-item study bundles", "Short study sessions", "Compact rooms"],
        "advantages": ["Lowest price among study chairs", "Lightweight to move around"],
        "limitations": ["No lumbar support or height lift for long 8-hour workdays"],
    },
    {
        "title": "Tactile Desk Lighting for Low-Vision Comfort",
        "category_slug": "lighting",
        "sku": "VM-LGHT-001",
        "source": "VoiceMart Low-Vision Lighting Guide v1",
        "source_type": "accessibility_guide",
        "content": (
            "LumiTouch Warm LED Desk Lamp pairs flicker-free warm illumination with distinct tactile controls, "
            "helping low-vision and sighted users orient task lighting safely beside laptops or oak study desks."
        ),
        "use_cases": ["Focused desk study", "Night reading without harsh glare", "Under-₹2,000 starter bundles"],
        "advantages": ["Energy-efficient warm LED", "Simple non-visual switch feel"],
        "limitations": ["Requires nearby wall outlet unless paired with rechargeable lamp models", "Exact lumen output is unlisted"],
    },
    {
        "title": "Accessible Home Appliances for Independent Kitchen Use",
        "category_slug": "home-appliances",
        "sku": "VM-APPL-001",
        "source": "VoiceMart Independent Living Guide v1",
        "source_type": "accessibility_guide",
        "content": (
            "VoiceWeigh Talking Kitchen Scale announces measurements aloud in clear voice prompts with raised tactile tare buttons, "
            "enabling blind and visually impaired cooks to measure ingredients independently."
        ),
        "use_cases": ["Non-visual cooking and baking", "Portion measurement", "TalkBack household routines"],
        "advantages": ["Clear spoken weight announcements", "Raised tactile tare control"],
        "limitations": ["Audio prompt volume customization details are not listed"],
    },
    {
        "title": "Smartphones & Mobile Camera/Battery Catalog Availability Notice",
        "category_slug": "electronics",
        "sku": None,
        "source": "VoiceMart Catalog Coverage Registry v1",
        "source_type": "verified_catalog",
        "content": (
            "The current VoiceMart catalog stocks laptops, ANC headphones, smart voice speakers, 20000mAh fast power banks, "
            "webcams, tactile keyboards, and protective phone cases (GripGuard Tactile Android Phone Case), "
            "but does not yet stock standalone smartphones with mobile cameras or internal phone batteries."
        ),
        "use_cases": ["Mobile protection", "Portable 20000mAh battery charging via power bank"],
        "advantages": ["Verified 20000mAh power banks and tactile phone cases are stocked in Electronics and Accessories"],
        "limitations": ["Standalone smartphones/phones with built-in cameras are not currently in the seeded catalog"],
    },
]


def seed_knowledge_documents(db: Session) -> int:
    """Idempotently populate verified ProductKnowledgeDocument rows without duplicates."""
    categories = {c.slug: c for c in db.scalars(select(Category)).all()}
    products = {p.sku: p for p in db.scalars(select(Product)).all()}

    inserted_or_existing = 0
    for item in CURATED_KNOWLEDGE_DOCS:
        existing = db.scalar(
            select(ProductKnowledgeDocument).where(
                ProductKnowledgeDocument.title == item["title"]
            )
        )
        cat: Optional[Category] = categories.get(item["category_slug"])
        prod: Optional[Product] = products.get(item["sku"]) if item.get("sku") else None

        if existing is None:
            doc = ProductKnowledgeDocument(
                title=item["title"],
                content=item["content"],
                category_id=cat.id if cat else None,
                product_id=prod.id if prod else None,
                source=item["source"],
                source_type=item["source_type"],
                use_cases=item.get("use_cases") or [],
                advantages=item.get("advantages") or [],
                limitations=item.get("limitations") or [],
                version=1,
                is_active=True,
            )
            db.add(doc)
        inserted_or_existing += 1

    db.commit()
    return inserted_or_existing


def main() -> None:
    with SessionLocal() as db:
        count = seed_knowledge_documents(db)
        print(f"Seeded/verified {count} ProductKnowledgeDocument entries in PostgreSQL.")


if __name__ == "__main__":
    main()
