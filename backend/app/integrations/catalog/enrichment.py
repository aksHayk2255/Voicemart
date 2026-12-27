"""Category-aware specification enrichment and product data quality scoring."""

import re
from typing import Any, Dict, List, Optional

from app.integrations.catalog.normalization import (
    normalize_specifications,
    normalize_unit_value,
)
from app.models.product import Product
from app.rag.document_loader import sanitize_untrusted_text

# Core specification schemas per official VoiceMart category
CATEGORY_SPEC_SCHEMAS: Dict[str, tuple[str, ...]] = {
    "Electronics": ("CPU", "RAM", "Storage", "Display", "Battery", "Weight", "Warranty", "Connectivity"),
    "Furniture": ("Material", "Dimensions", "Weight", "Ergonomics", "Warranty"),
    "Lighting": ("Brightness", "Power", "Material", "Dimensions", "Warranty"),
    "Home Appliances": ("Power", "Material", "Dimensions", "Weight", "Warranty"),
    "Accessories": ("Material", "Connectivity", "Dimensions", "Weight", "Warranty"),
}

_EXTRACTION_RULES: tuple[tuple[str, re.Pattern[str]], ...] = (
    ("CPU", re.compile(r"\b((?:Intel\s+Core\s+i[3579]|AMD\s+Ryzen\s+[3579]|Snapdragon\s+\w+|Apple\s+M[1-4])[^.,;]*)", re.IGNORECASE)),
    ("RAM", re.compile(r"\b(\d+\s*GB\s*(?:DDR\d|LPDDR\d\w*|RAM))\b", re.IGNORECASE)),
    ("Storage", re.compile(r"\b(\d+\s*(?:GB|TB)\s*(?:NVMe\s+)?(?:SSD|HDD|UFS|ROM|Storage))\b", re.IGNORECASE)),
    ("Display", re.compile(r"\b(\d{1,2}(?:\.\d+)?[\s-]*(?:inch|inches|\")\s*(?:FHD|HD|OLED|AMOLED|IPS|LED|Anti-Glare)?[^.,;]*)", re.IGNORECASE)),
    ("Battery", re.compile(r"\b(\d{4,5}\s*mAh|\d+\s*Wh|\d+\s*hours?\s*battery)\b", re.IGNORECASE)),
    ("Power", re.compile(r"\b(\d{1,4}\s*W(?:att)?)\b", re.IGNORECASE)),
    ("Weight", re.compile(r"\b(\d+(?:\.\d+)?\s*(?:kg|g))\b", re.IGNORECASE)),
    ("Warranty", re.compile(r"\b(\d+\s*(?:Year|Yr)s?\s*(?:warranty)?)\b", re.IGNORECASE)),
    ("Connectivity", re.compile(r"\b(Wi-Fi\s*\d?[a-zA-Z]*|Bluetooth\s*\d(?:\.\d)?|USB-C|HDMI)\b", re.IGNORECASE)),
)

_MATERIAL_WORDS = (
    "aluminum",
    "aluminium",
    "solid wood",
    "oak",
    "bamboo",
    "mesh",
    "stainless steel",
    "silicone",
    "braided nylon",
    "ceramic",
    "felt",
    "cork",
)


def extract_explicit_specs_from_text(
    text: str,
    *,
    category_name: Optional[str] = None,
) -> Dict[str, str]:
    """Extract only specifications explicitly mentioned in verified descriptions; never guess."""
    clean = sanitize_untrusted_text(text)
    if not clean:
        return {}

    extracted: Dict[str, str] = {}
    for spec_key, pattern in _EXTRACTION_RULES:
        match = pattern.search(clean)
        if match:
            extracted[spec_key] = normalize_unit_value(match.group(1))

    lower = clean.lower()
    mats = [mat.title() for mat in _MATERIAL_WORDS if mat in lower]
    if mats:
        extracted["Material"] = ", ".join(dict.fromkeys(mats))

    return extracted


def enrich_specifications(
    *,
    explicit_specs: Optional[Dict[str, Any]],
    description: str,
    category_name: Optional[str] = None,
    knowledge_snippets: Optional[List[str]] = None,
) -> Dict[str, Any]:
    """Merge explicit feed specs with conservative text extraction without fabricating missing fields."""
    merged = normalize_specifications(explicit_specs)
    text_blob = " ".join([description] + list(knowledge_snippets or []))
    from_text = extract_explicit_specs_from_text(text_blob, category_name=category_name)

    for key, val in from_text.items():
        if key not in merged and val:
            merged[key] = val

    schema = CATEGORY_SPEC_SCHEMAS.get(category_name or "", ("Material", "Dimensions", "Weight", "Warranty"))
    missing = [field for field in schema if field not in merged]
    completeness = round((len(schema) - len(missing)) / max(1, len(schema)), 2)

    return {
        "specifications": merged,
        "schema_fields": list(schema),
        "missing_specifications": missing,
        "completeness_score": completeness,
    }


def evaluate_product_data_quality(product: Product) -> Dict[str, Any]:
    """Inspect a live PostgreSQL product for specification completeness & metadata quality."""
    attrs = product.attributes if isinstance(product.attributes, dict) else {}
    specs = attrs.get("specifications") if isinstance(attrs.get("specifications"), dict) else {}
    cat_name = product.category.name if product.category else None
    enriched = enrich_specifications(
        explicit_specs=specs,
        description=product.description,
        category_name=cat_name,
    )
    issues: List[str] = []
    if not product.brand:
        issues.append("missing_brand")
    if not product.spoken_summary:
        issues.append("missing_spoken_summary")
    if not specs:
        issues.append("no_structured_specifications")
    if not product.image_url and not attrs.get("image_key"):
        issues.append("missing_image")

    return {
        "product_id": str(product.id),
        "sku": product.sku,
        "name": product.name,
        "category": cat_name,
        "completeness_score": enriched["completeness_score"],
        "known_specifications": enriched["specifications"],
        "missing_specifications": enriched["missing_specifications"],
        "quality_issues": issues,
    }
