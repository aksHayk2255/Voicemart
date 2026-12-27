"""Authorized CSV catalog import provider with strict row validation."""

import csv
import io
import json
from typing import Any, Dict, List

from app.integrations.catalog.base_provider import (
    BaseCatalogProvider,
    ExternalProductRecord,
    ParsedFeedResult,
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


class CsvCatalogProvider(BaseCatalogProvider):
    """Parses UTF-8 CSV uploads containing catalog products."""

    provider_key = "csv_import"
    display_name = "Admin CSV Import"
    is_authorized_by_default = True

    def parse_payload(
        self,
        raw_payload: bytes | str | Dict[str, Any] | List[Dict[str, Any]],
        *,
        source_name: str,
    ) -> ParsedFeedResult:
        text = (
            raw_payload.decode("utf-8", errors="strict")
            if isinstance(raw_payload, bytes)
            else str(raw_payload)
        )
        reader = csv.DictReader(io.StringIO(text))
        if not reader.fieldnames:
            return ParsedFeedResult(
                records=[],
                row_errors=[{"row": 0, "error": "CSV file is missing a header row."}],
                total_rows=0,
            )

        required_cols = {"sku", "name", "price"}
        lower_cols = {c.strip().lower() for c in reader.fieldnames if c}
        missing_cols = sorted(required_cols - lower_cols)
        if missing_cols:
            return ParsedFeedResult(
                records=[],
                row_errors=[{"row": 0, "error": f"Missing required CSV columns: {', '.join(missing_cols)}"}],
                total_rows=0,
            )

        records: List[ExternalProductRecord] = []
        row_errors: List[Dict[str, Any]] = []
        total_rows = 0

        for row_num, raw_row in enumerate(reader, start=1):
            total_rows += 1
            row = {str(k).strip().lower(): (v.strip() if isinstance(v, str) else v) for k, v in raw_row.items() if k}
            try:
                sku = normalize_sku(str(row.get("sku") or ""))
                name = normalize_product_name(str(row.get("name") or ""))
                if not sku or not name:
                    raise ValueError("SKU and name must be non-empty.")

                price = parse_decimal_price(row.get("price"))
                discount_raw = row.get("discount_price")
                discount = parse_decimal_price(discount_raw) if discount_raw else None
                if discount is not None and discount > price:
                    raise ValueError("discount_price cannot exceed regular price.")

                stock = int(row.get("stock_quantity") or 0)
                if stock < 0:
                    raise ValueError("stock_quantity cannot be negative.")

                cat_title, _ = normalize_category(row.get("category"))
                brand = normalize_brand(row.get("brand"))
                currency = normalize_currency(row.get("currency"))
                desc = sanitize_untrusted_text(row.get("description") or f"{name} in {cat_title}")

                specs_raw: Dict[str, Any] = {}
                if row.get("specifications"):
                    try:
                        parsed_specs = json.loads(str(row["specifications"]))
                        if isinstance(parsed_specs, dict):
                            specs_raw = parsed_specs
                    except Exception:
                        pass
                # Also accept flat spec columns cleanly if supplied in CSV
                for col in ("cpu", "ram", "storage", "display", "battery", "weight", "dimensions", "material", "warranty", "connectivity"):
                    if row.get(col):
                        specs_raw[col] = row[col]

                features = [
                    sanitize_untrusted_text(part)
                    for part in str(row.get("features") or "").split("|")
                    if part.strip()
                ]
                ext_id = str(row.get("external_id") or sku).strip()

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
                        image_url=normalize_image_url(row.get("image_url")),
                        specifications=normalize_specifications(specs_raw),
                        features=features[:12],
                        source_provenance=f"csv:{sanitize_untrusted_text(source_name)}",
                    )
                )
            except Exception as exc:
                row_errors.append({"row": row_num, "sku": row.get("sku"), "error": str(exc)})

        return ParsedFeedResult(records=records, row_errors=row_errors, total_rows=total_rows)
