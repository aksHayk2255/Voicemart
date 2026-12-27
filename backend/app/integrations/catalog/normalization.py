"""Catalog data normalization, deduplication guardrails, and provenance helpers."""

import re
from decimal import Decimal, InvalidOperation
from typing import Any, Dict, List, Optional, Tuple

from app.rag.document_loader import sanitize_untrusted_text

_BRAND_CANONICAL_MAP: Dict[str, str] = {
    "asus": "ASUS",
    "hp": "HP",
    "lg": "LG",
    "lenovo": "Lenovo",
    "acer": "Acer",
    "dell": "Dell",
    "apple": "Apple",
    "samsung": "Samsung",
    "sony": "Sony",
    "greensoul": "GreenSoul",
    "green soul": "GreenSoul",
    "urbanladder": "UrbanLadder",
    "urban ladder": "UrbanLadder",
    "wakefit": "Wakefit",
    "nilkamal": "Nilkamal",
    "hometown": "HomeTown",
    "featherlite": "Featherlite",
    "philips": "Philips",
    "wipro": "Wipro",
    "logitech": "Logitech",
    "anker": "Anker",
    "spigen": "Spigen",
    "mi": "Mi",
    "xiaomi": "Mi",
    "amazon basics": "Amazon Basics",
    "amazonbasics": "Amazon Basics",
    "portronics": "Portronics",
    "prestige": "Prestige",
    "bajaj": "Bajaj",
    "atomberg": "Atomberg",
    "havells": "Havells",
    "syska": "Syska",
}

_CATEGORY_CANONICAL_MAP: Dict[str, Tuple[str, str]] = {
    "furniture": ("Furniture", "furniture"),
    "chair": ("Furniture", "furniture"),
    "chairs": ("Furniture", "furniture"),
    "table": ("Furniture", "furniture"),
    "tables": ("Furniture", "furniture"),
    "desk": ("Furniture", "furniture"),
    "desks": ("Furniture", "furniture"),
    "office furniture": ("Furniture", "furniture"),
    "electronics": ("Electronics", "electronics"),
    "laptop": ("Electronics", "electronics"),
    "laptops": ("Electronics", "electronics"),
    "computer": ("Electronics", "electronics"),
    "computers": ("Electronics", "electronics"),
    "phone": ("Electronics", "electronics"),
    "phones": ("Electronics", "electronics"),
    "smartphone": ("Electronics", "electronics"),
    "smartphones": ("Electronics", "electronics"),
    "audio": ("Electronics", "electronics"),
    "lighting": ("Lighting", "lighting"),
    "lamp": ("Lighting", "lighting"),
    "lamps": ("Lighting", "lighting"),
    "lights": ("Lighting", "lighting"),
    "home appliances": ("Home Appliances", "home-appliances"),
    "home-appliances": ("Home Appliances", "home-appliances"),
    "appliances": ("Home Appliances", "home-appliances"),
    "kitchen": ("Home Appliances", "home-appliances"),
    "accessories": ("Accessories", "accessories"),
    "accessory": ("Accessories", "accessories"),
    "mobile accessories": ("Accessories", "accessories"),
}

_SPEC_KEY_ALIASES: Dict[str, str] = {
    "cpu": "CPU",
    "processor": "CPU",
    "chipset": "CPU",
    "ram": "RAM",
    "memory": "RAM",
    "storage": "Storage",
    "ssd": "Storage",
    "rom": "Storage",
    "display": "Display",
    "screen": "Display",
    "panel": "Display",
    "battery": "Battery",
    "battery_capacity": "Battery",
    "dimensions": "Dimensions",
    "size": "Dimensions",
    "material": "Material",
    "build_material": "Material",
    "weight": "Weight",
    "warranty": "Warranty",
    "connectivity": "Connectivity",
    "ports": "Connectivity",
    "color": "Color",
    "colour": "Color",
    "ergonomics": "Ergonomics",
    "lumbar": "Ergonomics",
    "brightness": "Brightness",
    "power": "Power",
}


def slugify(raw: str) -> str:
    cleaned = re.sub(r"[^a-z0-9]+", "-", raw.strip().lower()).strip("-")
    return cleaned or "item"


def normalize_brand(raw_brand: Optional[str]) -> Optional[str]:
    if not raw_brand:
        return None
    cleaned = sanitize_untrusted_text(raw_brand)
    if not cleaned:
        return None
    key = re.sub(r"\s+", " ", cleaned.lower()).strip()
    if key in _BRAND_CANONICAL_MAP:
        return _BRAND_CANONICAL_MAP[key]
    return cleaned.title() if cleaned.islower() or cleaned.isupper() else cleaned


def normalize_category(raw_category: Optional[str]) -> Tuple[str, str]:
    cleaned = sanitize_untrusted_text(raw_category or "Electronics")
    key = re.sub(r"\s+", " ", cleaned.lower()).strip()
    if key in _CATEGORY_CANONICAL_MAP:
        return _CATEGORY_CANONICAL_MAP[key]
    title = cleaned.title() if cleaned else "General"
    return title, slugify(title)


def normalize_sku(raw_sku: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9_-]", "-", raw_sku.strip().upper())
    cleaned = re.sub(r"-+", "-", cleaned).strip("-")
    return cleaned[:64]


def normalize_product_name(raw_name: str) -> str:
    return re.sub(r"\s+", " ", sanitize_untrusted_text(raw_name)).strip()[:200]


def normalize_currency(raw_currency: Optional[str]) -> str:
    raw = (raw_currency or "INR").strip().upper()
    if raw in {"₹", "RS", "RS.", "INR"}:
        return "INR"
    if len(raw) == 3 and raw.isalpha():
        return raw
    raise ValueError(f"Unsupported currency code: {raw_currency}")


def parse_decimal_price(raw_value: Any) -> Decimal:
    if raw_value is None or str(raw_value).strip() == "":
        raise ValueError("Price is required.")
    cleaned = re.sub(r"[₹$,\s]|rs\.?", "", str(raw_value).strip(), flags=re.IGNORECASE)
    try:
        dec = Decimal(cleaned).quantize(Decimal("0.01"))
    except (InvalidOperation, ValueError) as exc:
        raise ValueError(f"Invalid numeric price: {raw_value}") from exc
    if dec < 0:
        raise ValueError("Price cannot be negative.")
    return dec


def normalize_unit_value(raw_val: Any) -> str:
    text = sanitize_untrusted_text(str(raw_val or ""))
    if not text:
        return ""
    text = re.sub(r"\b(\d+(?:\.\d+)?)\s*(gb|tb|mb)\b", lambda m: f"{m.group(1)}{m.group(2).upper()}", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(\d+(?:\.\d+)?)\s*mah\b", lambda m: f"{m.group(1)}mAh", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(\d+(?:\.\d+)?)\s*(kg|g|cm|mm|w)\b", lambda m: f"{m.group(1)}{m.group(2).lower()}", text, flags=re.IGNORECASE)
    text = re.sub(r'\b(\d+(?:\.\d+)?)\s*(?:inch|inches|")\b', lambda m: f"{m.group(1)}-inch", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(\d+)\s*(?:yr|yrs|year|years)\b", lambda m: f"{m.group(1)} Year" if m.group(1) == "1" else f"{m.group(1)} Years", text, flags=re.IGNORECASE)
    return text


def normalize_specifications(raw_specs: Optional[Dict[str, Any]]) -> Dict[str, str]:
    if not isinstance(raw_specs, dict):
        return {}
    normalized: Dict[str, str] = {}
    for raw_k, raw_v in raw_specs.items():
        if raw_v is None:
            continue
        val_str = normalize_unit_value(raw_v)
        if not val_str:
            continue
        key_clean = re.sub(r"\s+", "_", sanitize_untrusted_text(str(raw_k)).lower()).strip("_")
        canonical_key = _SPEC_KEY_ALIASES.get(key_clean) or sanitize_untrusted_text(str(raw_k)).title()
        normalized[canonical_key] = val_str
    return normalized


def normalize_image_url(raw_url: Optional[str]) -> Optional[str]:
    if not raw_url:
        return None
    cleaned = str(raw_url).strip()
    if not cleaned:
        return None
    if cleaned.startswith(("https://", "http://")):
        return cleaned[:500]
    return None


def compute_name_token_similarity(name_a: str, name_b: str) -> float:
    """Compute Jaccard similarity over normalized words for duplicate-review flagging ONLY."""
    tokens_a = {t for t in re.sub(r"[^a-z0-9\s]", " ", name_a.lower()).split() if len(t) >= 2}
    tokens_b = {t for t in re.sub(r"[^a-z0-9\s]", " ", name_b.lower()).split() if len(t) >= 2}
    if not tokens_a or not tokens_b:
        return 0.0
    return round(len(tokens_a & tokens_b) / len(tokens_a | tokens_b), 4)
