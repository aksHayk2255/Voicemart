"""Cart & Order Agent: executes authenticated PostgreSQL cart, checkout, and order actions."""

from decimal import Decimal
import re
import uuid
from typing import Any, Dict, List, Optional

from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.agents.nodes import append_error, complete_node, enter_node
from app.agents.state import AgentGraphState
from app.core.exceptions import AppException
from app.models.user import User
from app.schemas.shopping import CheckoutRequest
from app.services import cart_service, order_service, product_service

_WORD_NUMBERS = {
    "one": 1,
    "a": 1,
    "an": 1,
    "two": 2,
    "three": 3,
    "four": 4,
    "five": 5,
    "six": 6,
    "seven": 7,
    "eight": 8,
    "nine": 9,
    "ten": 10,
}


def _extract_quantity(lower: str, default: int = 1) -> int:
    digit_match = re.search(r"\b(\d+)\b", lower)
    if digit_match:
        val = int(digit_match.group(1))
        return max(1, min(val, 50))
    for word, val in _WORD_NUMBERS.items():
        if re.search(rf"\b{word}\b", lower):
            return val
    return default


def _extract_target_phrase(lower: str) -> str:
    cleaned = re.sub(
        r"\b(please|add|put|remove|delete|drop|update|change|set|to my cart|to the cart|to cart|from my cart|from the cart|from cart|my cart|quantity|qty|to|previous|that|this|the|product|item)\b",
        " ",
        lower,
    )
    cleaned = re.sub(r"\b(one|two|three|four|five|six|seven|eight|nine|ten|\d+)\b", " ", cleaned)
    cleaned = re.sub(r"[^a-z0-9\s-]", " ", cleaned)
    return re.sub(r"\s+", " ", cleaned).strip()


def _format_inr(raw: Any) -> str:
    val = Decimal(str(raw or "0")).quantize(Decimal("1") if Decimal(str(raw or "0")) == Decimal(str(raw or "0")).to_integral_value() else Decimal("0.01"))
    return f"₹{val:,}"


def _resolve_context_product_id(
    db: Session,
    *,
    lower: str,
    target_phrase: str,
    previous_req: Dict[str, Any],
) -> Optional[uuid.UUID]:
    """Resolve references like 'this chair', 'previous chair', 'that lamp', or 'this product'."""
    selected_slots: List[Dict[str, Any]] = list(previous_req.get("selected_slots") or [])
    grounded: List[Dict[str, Any]] = list(previous_req.get("last_grounded_products") or [])

    # 1. Exact/substring match in previous selected slots
    if target_phrase:
        for slot in selected_slots:
            slot_query = str(slot.get("slot_query", "")).lower()
            prod = slot.get("product") or {}
            prod_name = str(prod.get("name", "")).lower()
            if (
                target_phrase in slot_query
                or slot_query in target_phrase
                or target_phrase in prod_name
            ) and prod.get("id"):
                return uuid.UUID(str(prod["id"]))

        # 2. Match in previous grounded products list
        for prod in grounded:
            name = str(prod.get("name", "")).lower()
            brand = str(prod.get("brand", "")).lower()
            if (target_phrase in name or target_phrase in brand) and prod.get("id"):
                return uuid.UUID(str(prod["id"]))

    # 3. Pronoun reference without noun ("this product", "add this", "add it")
    if (
        not target_phrase
        or any(p in lower for p in ("this product", "this item", "that item", "add it"))
    ):
        if selected_slots and (selected_slots[0].get("product") or {}).get("id"):
            return uuid.UUID(str(selected_slots[0]["product"]["id"]))
        if grounded and grounded[0].get("id"):
            return uuid.UUID(str(grounded[0]["id"]))

    # 4. Fallback: live search in PostgreSQL catalog
    search_term = target_phrase
    if search_term:
        page = product_service.list_products(
            db,
            page=1,
            page_size=4,
            search=search_term,
            in_stock=True,
        )
        if page.items:
            return page.items[0].id

    return None


def _match_cart_item(cart_dict: Dict[str, Any], target_phrase: str) -> Optional[Dict[str, Any]]:
    items = cart_dict.get("items") or []
    if not items:
        return None
    if not target_phrase and len(items) == 1:
        return items[0]
    for item in items:
        prod = item.get("product") or {}
        name = str(prod.get("name", "")).lower()
        brand = str(prod.get("brand", "")).lower()
        if target_phrase and (target_phrase in name or target_phrase in brand):
            return item
        for token in target_phrase.split():
            if len(token) > 2 and token in name:
                return item
    return None


def run_cart_order_agent(
    state: AgentGraphState,
    *,
    db: Optional[Session],
    user: Optional[User] = None,
) -> Dict[str, Any]:
    """Handle persistent PostgreSQL cart, checkout confirmation, and order commands."""
    base = enter_node(state, "cart_order_agent")
    intent = state.get("intent", "view_cart")
    original = state.get("original_message", "")
    lower = original.strip().lower()
    previous_req = dict(state.get("previous_requirements") or {})
    errors = list(state.get("errors") or [])

    raw_uid = state.get("user_id")
    user_id: Optional[uuid.UUID] = None
    if user is not None:
        user_id = user.id
    elif raw_uid:
        try:
            user_id = uuid.UUID(str(raw_uid))
        except ValueError:
            user_id = None

    if db is None or user_id is None:
        errors = append_error(
            state,
            code="database_unavailable",
            message="Authenticated database session is required for cart and order operations.",
        )
        complete_node("cart_order_agent", summary="db_or_user_unavailable")
        return {
            **base,
            "errors": errors,
            "fallback_reason": "database_unavailable",
            "cart_action_result": {
                "reply": "I could not access your persistent cart right now.",
            },
        }

    req_payload = {
        "intent": intent,
        "message": f"Handling {intent.replace('_', ' ')}",
        "budget": previous_req.get("budget"),
        "currency": previous_req.get("currency", "INR"),
        "preferred_brand": previous_req.get("preferred_brand"),
        "items": previous_req.get("items") or [],
    }

    try:
        if intent == "add_to_cart":
            qty = _extract_quantity(lower, default=1)
            target = _extract_target_phrase(lower)
            product_id = _resolve_context_product_id(
                db,
                lower=lower,
                target_phrase=target,
                previous_req=previous_req,
            )
            if product_id is None:
                return {
                    **base,
                    "shopping_requirements": req_payload,
                    "clarification_required": True,
                    "clarification_question": "Which product from the catalog would you like to add to your cart?",
                    "cart_action_result": {
                        "reply": "Which product would you like me to add to your cart?",
                    },
                }
            cart = cart_service.add_item_to_cart(
                db,
                user_id=user_id,
                product_id=product_id,
                quantity=qty,
            )
            added = next((i for i in cart.items if i.product_id == product_id), None)
            prod_name = (
                added.product.name if (added and added.product) else "Product"
            )
            reply = (
                f"{prod_name} added to your cart. Your cart contains "
                f"{cart.summary.item_count} {'item' if cart.summary.item_count == 1 else 'items'}, "
                f"totaling {_format_inr(cart.summary.total_amount)}."
            )
            complete_node("cart_order_agent", summary=f"added qty={qty}")
            return {
                **base,
                "shopping_requirements": req_payload,
                "cart_action_result": {
                    "reply": reply,
                    "cart": cart.model_dump(mode="json"),
                    "cart_summary": cart.summary.model_dump(mode="json"),
                    "suggested_route": "/cart",
                },
            }

        if intent == "remove_from_cart":
            cart = cart_service.get_cart(db, user_id=user_id)
            cart_dict = cart.model_dump(mode="json")
            target = _extract_target_phrase(lower)
            matched = _match_cart_item(cart_dict, target)
            if matched is None:
                reply = (
                    "Your cart is empty."
                    if not cart.items
                    else f"I could not find '{target or 'that item'}' in your shopping cart."
                )
                complete_node("cart_order_agent", summary="remove_not_found")
                return {
                    **base,
                    "shopping_requirements": req_payload,
                    "cart_action_result": {
                        "reply": reply,
                        "cart": cart_dict,
                        "cart_summary": cart.summary.model_dump(mode="json"),
                    },
                }
            removed_name = (matched.get("product") or {}).get("name", "Item")
            updated = cart_service.remove_cart_item(
                db,
                user_id=user_id,
                item_id=uuid.UUID(str(matched["id"])),
            )
            reply = (
                f"Removed {removed_name} from your cart. "
                f"Your cart total is now {_format_inr(updated.summary.total_amount)}."
            )
            complete_node("cart_order_agent", summary="removed_from_cart")
            return {
                **base,
                "shopping_requirements": req_payload,
                "cart_action_result": {
                    "reply": reply,
                    "cart": updated.model_dump(mode="json"),
                    "cart_summary": updated.summary.model_dump(mode="json"),
                    "suggested_route": "/cart",
                },
            }

        if intent == "update_cart_quantity":
            qty = _extract_quantity(lower, default=1)
            cart = cart_service.get_cart(db, user_id=user_id)
            cart_dict = cart.model_dump(mode="json")
            target = _extract_target_phrase(lower)
            matched = _match_cart_item(cart_dict, target)
            if matched is None:
                return {
                    **base,
                    "shopping_requirements": req_payload,
                    "cart_action_result": {
                        "reply": "I could not find that item in your shopping cart to update.",
                        "cart_summary": cart.summary.model_dump(mode="json"),
                    },
                }
            updated = cart_service.update_cart_item(
                db,
                user_id=user_id,
                item_id=uuid.UUID(str(matched["id"])),
                quantity=qty,
            )
            prod_name = (matched.get("product") or {}).get("name", "Item")
            reply = (
                f"Updated {prod_name} quantity to {qty}. "
                f"Your cart total is {_format_inr(updated.summary.total_amount)}."
            )
            complete_node("cart_order_agent", summary=f"updated_qty={qty}")
            return {
                **base,
                "shopping_requirements": req_payload,
                "cart_action_result": {
                    "reply": reply,
                    "cart": updated.model_dump(mode="json"),
                    "cart_summary": updated.summary.model_dump(mode="json"),
                    "suggested_route": "/cart",
                },
            }

        if intent in ("view_cart", "cart_total"):
            cart = cart_service.get_cart(db, user_id=user_id)
            if not cart.items:
                reply = "Your shopping cart is currently empty."
            else:
                names = ", ".join(
                    f"{i.product.name if i.product else 'Item'} x{i.quantity}"
                    for i in cart.items[:4]
                )
                reply = (
                    f"Your cart contains {cart.summary.item_count} "
                    f"{'item' if cart.summary.item_count == 1 else 'items'}: {names}. "
                    f"Your total is {_format_inr(cart.summary.total_amount)}."
                )
            complete_node("cart_order_agent", summary=f"cart_items={cart.summary.item_count}")
            return {
                **base,
                "shopping_requirements": req_payload,
                "cart_action_result": {
                    "reply": reply,
                    "cart": cart.model_dump(mode="json"),
                    "cart_summary": cart.summary.model_dump(mode="json"),
                    "suggested_route": "/cart",
                },
            }

        if intent == "checkout":
            cart = cart_service.get_cart(db, user_id=user_id)
            if not cart.items:
                return {
                    **base,
                    "shopping_requirements": req_payload,
                    "cart_action_result": {
                        "reply": "Your shopping cart is empty. Add products before checking out.",
                        "cart_summary": cart.summary.model_dump(mode="json"),
                    },
                }

            pending = previous_req.get("pending_checkout")
            is_confirmation = bool(
                pending
                and any(
                    k in lower
                    for k in ("yes", "confirm", "place it", "proceed")
                )
            )
            wants_payment_method = (
                "simulated_online_payment"
                if any(k in lower for k in ("online", "simulated", "upi", "card"))
                else "cash_on_delivery"
            )

            if is_confirmation and user is not None:
                method = pending.get("payment_method", wants_payment_method)
                addr = pending.get(
                    "delivery_address",
                    "42 Indiranagar 100 Feet Road, Bengaluru 560038",
                )
                order = order_service.checkout_cart(
                    db,
                    user=user,
                    payload=CheckoutRequest(
                        delivery_address=addr,
                        payment_method=method,
                        idempotency_key=pending.get("idempotency_key"),
                    ),
                )
                method_label = (
                    "Simulated Online Payment"
                    if order.payment_method == "simulated_online_payment"
                    else "Cash on Delivery"
                )
                reply = (
                    f"Your order {order.order_number} has been placed successfully! "
                    f"Total {_format_inr(order.total_amount)} via {method_label}."
                )
                req_payload["pending_checkout"] = None
                complete_node("cart_order_agent", summary=f"order_placed={order.order_number}")
                return {
                    **base,
                    "shopping_requirements": req_payload,
                    "cart_action_result": {
                        "reply": reply,
                        "order": order.model_dump(mode="json"),
                        "suggested_route": "/order-confirmation",
                    },
                }

            # Always require explicit confirmation before placing a real database order
            if any(k in lower for k in ("cash on delivery", "simulated online", "online payment", "place my order", "place order")):
                idempotency_key = f"voice-{uuid.uuid4().hex[:12]}"
                method_label = (
                    "Simulated Online Payment"
                    if wants_payment_method == "simulated_online_payment"
                    else "Cash on Delivery"
                )
                pending_obj = {
                    "payment_method": wants_payment_method,
                    "delivery_address": "42 Indiranagar 100 Feet Road, Bengaluru 560038",
                    "idempotency_key": idempotency_key,
                }
                req_payload["pending_checkout"] = pending_obj
                question = (
                    f"Please confirm: place your {method_label} order for "
                    f"{cart.summary.item_count} {'item' if cart.summary.item_count == 1 else 'items'} "
                    f"totaling {_format_inr(cart.summary.total_amount)}? Say 'Yes, confirm order' to proceed."
                )
                complete_node("cart_order_agent", summary="awaiting_checkout_confirmation")
                return {
                    **base,
                    "shopping_requirements": req_payload,
                    "clarification_required": True,
                    "clarification_question": question,
                    "cart_action_result": {
                        "reply": question,
                        "cart": cart.model_dump(mode="json"),
                        "cart_summary": cart.summary.model_dump(mode="json"),
                        "suggested_route": "/checkout",
                    },
                }

            reply = (
                f"Proceeding to checkout with {cart.summary.item_count} "
                f"{'item' if cart.summary.item_count == 1 else 'items'}, "
                f"total {_format_inr(cart.summary.total_amount)}. Review delivery details and confirm your payment method."
            )
            complete_node("cart_order_agent", summary="open_checkout")
            return {
                **base,
                "shopping_requirements": req_payload,
                "cart_action_result": {
                    "reply": reply,
                    "cart": cart.model_dump(mode="json"),
                    "cart_summary": cart.summary.model_dump(mode="json"),
                    "suggested_route": "/checkout",
                },
            }

        if intent in ("order_history", "order_status"):
            orders = order_service.list_orders(db, user_id=user_id)
            if not orders:
                reply = "You have not placed any orders yet."
            else:
                latest = orders[0]
                reply = (
                    f"You have {len(orders)} {'order' if len(orders) == 1 else 'orders'}. "
                    f"Your latest order {latest.order_number} is {latest.order_status} "
                    f"for {_format_inr(latest.total_amount)} ({latest.payment_status})."
                )
            complete_node("cart_order_agent", summary=f"orders={len(orders)}")
            return {
                **base,
                "shopping_requirements": req_payload,
                "cart_action_result": {
                    "reply": reply,
                    "orders": [o.model_dump(mode="json") for o in orders[:5]],
                    "suggested_route": "/orders",
                },
            }

        if intent == "cancel_order":
            orders = order_service.list_orders(db, user_id=user_id)
            active = [o for o in orders if o.status not in ("cancelled", "shipped", "delivered")]
            if not active:
                reply = "There are no active cancellable orders on your account."
                complete_node("cart_order_agent", summary="no_cancellable_orders")
                return {
                    **base,
                    "shopping_requirements": req_payload,
                    "cart_action_result": {"reply": reply},
                }
            cancelled = order_service.cancel_order(
                db,
                user_id=user_id,
                order_id=active[0].id,
                reason="Cancelled via voice assistant",
            )
            reply = f"Order {cancelled.order_number} has been cancelled and product stock was restored."
            complete_node("cart_order_agent", summary=f"cancelled={cancelled.order_number}")
            return {
                **base,
                "shopping_requirements": req_payload,
                "cart_action_result": {
                    "reply": reply,
                    "order": cancelled.model_dump(mode="json"),
                    "suggested_route": "/orders",
                },
            }

    except AppException as exc:
        errors = append_error(state, code=exc.error_code, message=exc.message)
        complete_node("cart_order_agent", summary=f"app_error={exc.error_code}")
        return {
            **base,
            "shopping_requirements": req_payload,
            "errors": errors,
            "cart_action_result": {"reply": exc.message},
        }
    except SQLAlchemyError:
        errors = append_error(
            state,
            code="database_unavailable",
            message="Database error during cart/order operation.",
        )
        complete_node("cart_order_agent", summary="db_error")
        return {
            **base,
            "shopping_requirements": req_payload,
            "errors": errors,
            "fallback_reason": "database_unavailable",
            "cart_action_result": {
                "reply": "A database error occurred while accessing your cart or orders.",
            },
        }

    complete_node("cart_order_agent", summary="noop")
    return {**base, "shopping_requirements": req_payload}
