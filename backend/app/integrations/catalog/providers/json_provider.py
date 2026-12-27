"""Authorized JSON catalog import provider with strict schema validation."""

import json
from typing import Any, Dict, List

from app.integrations.catalog.base_provider import (
    BaseCatalogProvider,
    ExternalProductRecord,
    ExternalVariantRecord,
    ParsedFeedResult,
    VerifiedReviewPayload,
)
from app.integrations.catalog.normalization import (
    normalize_brand,
    normalize_category,
    normalize_currency,
    normalize_image_url,
    normalize_product_name,
    normalize_sku,
    normalize_specifications,
    parse_decimal_price,
)
from app.rag.document_loader import sanitize_untrusted_text


class JsonCatalogProvider(BaseCatalogProvider):
    """Parses authorized JSON product arrays or `{products: [...]}` feeds."""

    provider_key = "json_import"
    display_name = "Admin JSON Import"
    is_authorized_by_default = True

    def parse_payload(
        self,
        raw_payload: bytes | str | Dict[str, Any] | List[Dict[str, Any]],
        *,
        source_name: str,
    ) -> ParsedFeedResult:
        try:
            if isinstance(raw_payload, bytes):
                decoded = json.loads(raw_payload.decode("utf-8", errors="strict"))
            elif isinstance(raw_payload, str):
                decoded = json.loads(raw_payload)
            else:
                decoded = raw_payload
        except Exception as exc:
            return ParsedFeedResult(
                records=[],
                row_errors=[{"row": 0, "error": f"Invalid JSON payload: {exc}"}],
                total_rows=0,
            )

        if isinstance(decoded, dict):
            raw_items = decoded.get("products") or decoded.get("items")
        elif isinstance(decoded, list):
            raw_items = decoded
        else:
            raw_items = None

        if not isinstance(raw_items, list):
            return ParsedFeedResult(
                records=[],
                row_errors=[{"row": 0, "error": "JSON payload must be a list or contain a 'products' array."}],
                total_rows=0,
            )

        records: List[ExternalProductRecord] = []
        row_errors: List[Dict[str, Any]] = []

        for idx, item in enumerate(raw_items, start=1):
            if not isinstance(item, dict):
                row_errors.append({"row": idx, "error": "Each catalog entry must be a JSON object."})
                continue
            try:
                sku = normalize_sku(str(item.get("sku") or ""))
                name = normalize_product_name(str(item.get("name") or ""))
                if not sku or not name:
                    raise ValueError("SKU and name are required.")

                price = parse_decimal_price(item.get("price"))
                discount = (
                    parse_decimal_price(item["discount_price"])
                    if item.get("discount_price") is not None and str(item.get("discount_price")).strip() != ""
                    else None
                )
                if discount is not None and discount > price:
                    raise ValueError("discount_price cannot exceed regular price.")

                stock = int(item.get("stock_quantity") or 0)
                if stock < 0:
                    raise ValueError("stock_quantity cannot be negative.")

                cat_title, _ = normalize_category(item.get("category"))
                brand = normalize_brand(item.get("brand"))
                currency = normalize_currency(item.get("currency"))
                desc = sanitize_untrusted_text(str(item.get("description") or f"{name} ({cat_title})"))

                variants: List[ExternalVariantRecord] = []
                for raw_v in (item.get("variants") or []):
                    if not isinstance(raw_v, dict):
                        continue
                    v_price = parse_decimal_price(raw_v.get("price", price))
                    v_disc = (
                        parse_decimal_price(raw_v["discount_price"])
                        if raw_v.get("discount_price") is not None
                        else None
                    )
                    variants.append(
                        ExternalVariantRecord(
                            sku=normalize_sku(str(raw_v.get("sku") or "")),
                            variant_name=sanitize_untrusted_text(str(raw_v.get("variant_name") or raw_v.get("name") or "Standard")),
                            color=sanitize_untrusted_text(raw_v.get("color")) or None,
                            size=sanitize_untrusted_text(raw_v.get("size")) or None,
                            price=v_price,
                            discount_price=v_disc,
                            stock_quantity=max(0, int(raw_v.get("stock_quantity") or 0)),
                        )
                    )

                review_payload = None
                raw_rev = item.get("verified_reviews") or item.get("review_data")
                if isinstance(raw_rev, dict) and raw_rev.get("verified_source"):
                    review_payload = VerifiedReviewPayload(
                        average_rating=raw_rev.get("average_rating"),
                        review_count=int(raw_rev.get("review_count") or 0),
                        positive_themes=[sanitize_untrusted_text(str(x)) for x in (raw_rev.get("positive_themes") or []) if str(x).strip()],
                        negative_themes=[sanitize_untrusted_text(str(x)) for x in (raw_rev.get("negative_themes") or []) if str(x).strip()],
                        common_complaints=[sanitize_untrusted_text(str(x)) for x in (raw_rev.get("common_complaints") or []) if str(x).strip()],
                        verified_source=sanitize_untrusted_text(str(raw_rev["verified_source"])),
                        generated_summary=sanitize_untrusted_text(raw_rev.get("summary")) or None,
                    )

                ext_id = str(item.get("external_id") or item.get("external_product_id") or sku).strip()
                records.append(
                    ExternalProductRecord(
                        external_product_id=ext_id[:120],
                        sku=sku,
                        name=name,
                        brand=brand,
                        category=cat_title,
                        description=desc or name,
                        price=price,
                        discount_price=discount,
                        currency=currency,
                        stock_quantity=stock,
                        image_url=normalize_image_url(item.get("image_url")),
                        specifications=normalize_specifications(item.get("specifications")),
                        features=[sanitize_untrusted_text(str(f)) for f in (item.get("features") or []) if str(f).strip()][:12],
                        variants=variants,
                        source_provenance=f"{self.provider_key}:{sanitize_untrusted_text(source_name)}",
                        review_data=review_payload,
                    )
                )
            except Exception as exc:
                row_errors.append({"row": idx, "sku": item.get("sku"), "error": str(exc)})

        return ParsedFeedResult(records=records, row_errors=row_errors, total_rows=len(raw_items))
