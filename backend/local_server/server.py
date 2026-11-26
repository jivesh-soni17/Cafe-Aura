#!/usr/bin/env python3
"""Local CafeAIApp REST API server + SQLite database + Admin Panel + Payment Gateway static host.

Runs with zero external dependencies on Python 3.9+.
Mirrors the exact /api/*.php contract used by the production PHP + MySQL backend.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import sqlite3
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parents[2]
ADMIN_DIR = ROOT_DIR / "admin_panel"
PAYMENT_DIR = ROOT_DIR / "payment"
UPLOADS_DIR = ROOT_DIR / "uploads"
DEFAULT_DB_PATH = Path(__file__).resolve().parent / "cafe.db"

ALLOWED_ORDER_STATUSES = ("Pending", "Confirmed", "Preparing", "Out for Delivery", "Completed", "Cancelled")

# (name, price, original_price, category, description, image_url, is_veg, rating, prep_time_mins, tag, is_available)
SEED_MENU = [
    ("Classic Cappuccino", 150.0, 180.0, "Coffee", "Double shot Arabica espresso topped with velvety micro-foam.", "", 1, 4.9, 6, "Bestseller", 1),
    ("Hazelnut Latte", 190.0, 220.0, "Coffee", "Roasted Italian hazelnut syrup folded into silky steamed milk.", "", 1, 4.8, 7, "Chef Pick", 1),
    ("Caramel Macchiato", 210.0, 240.0, "Coffee", "Espresso layered over vanilla milk with salted caramel drizzle.", "", 1, 4.7, 8, "Popular", 1),
    ("Mocha Espresso", 180.0, None, "Coffee", "Dark Belgian cocoa blended with rich espresso & steamed milk.", "", 1, 4.6, 7, "", 1),
    ("Signature Cold Coffee", 180.0, 210.0, "Cold Brews", "Thick cafe-style blended cold coffee topped with choco dust.", "", 1, 4.9, 5, "Bestseller", 1),
    ("Iced Americano", 130.0, None, "Cold Brews", "Double espresso poured over crystal ice and chilled water.", "", 1, 4.5, 4, "Zero Sugar", 1),
    ("Vietnamese Iced Latte", 220.0, 250.0, "Cold Brews", "Bold dark roast over condensed milk and crushed ice.", "", 1, 4.8, 6, "Trending", 1),
    ("Belgian Chocolate Shake", 230.0, 260.0, "Cold Brews", "Rich creamy dark chocolate thickshake with choco chips.", "", 1, 4.7, 7, "", 1),
    ("Adrak Masala Chai", 80.0, None, "Tea", "Slow-simmered Assam tea infused with ginger, cardamom & cloves.", "", 1, 4.9, 5, "Bestseller", 1),
    ("Matcha Green Latte", 210.0, 240.0, "Tea", "Ceremonial Japanese matcha whisked with steamed milk.", "", 1, 4.6, 6, "Antioxidant", 1),
    ("Peach Iced Tea", 140.0, None, "Tea", "Refreshing chilled black tea shaken with juicy peach & mint.", "", 1, 4.7, 4, "", 1),
    ("Bombay Grilled Sandwich", 140.0, 170.0, "Snacks", "Crispy 3-layer multigrain grill with mint chutney, cheese & veggies.", "", 1, 4.8, 10, "Bestseller", 1),
    ("Cheese Garlic Bread", 150.0, None, "Snacks", "4 toasted sourdough slices loaded with garlic herb butter & mozzarella.", "", 1, 4.7, 9, "", 1),
    ("Peri-Peri Crinkle Fries", 130.0, 160.0, "Snacks", "Golden crispy fries tossed in house spicy peri-peri seasoning.", "", 1, 4.6, 8, "Spicy", 1),
    ("Paneer Tikka Panini", 220.0, 250.0, "Burgers & Wraps", "Smoky tandoori paneer, pickled onions & chipotle mayo in toasted ciabatta.", "", 1, 4.9, 12, "Chef Pick", 1),
    ("Crispy Veggie Burger", 170.0, 199.0, "Burgers & Wraps", "Herb-crusted potato patty, cheddar slice, lettuce & jalapeno sauce.", "", 1, 4.6, 11, "", 1),
    ("Falafel Hummus Wrap", 190.0, None, "Burgers & Wraps", "Warm tortilla stuffed with crispy falafel, creamy hummus & tahini.", "", 1, 4.7, 10, "High Protein", 1),
    ("Warm Choco Walnut Brownie", 160.0, 190.0, "Desserts", "Fudgy dark chocolate brownie loaded with roasted walnuts.", "", 1, 4.9, 5, "Bestseller", 1),
    ("Blueberry Cream Muffin", 120.0, None, "Desserts", "Soft bakery muffin bursting with wild blueberries & sugar crumble.", "", 1, 4.6, 4, "", 1),
    ("Lotus Biscoff Cheesecake", 240.0, 280.0, "Desserts", "Velvety no-bake cheesecake topped with caramelized Biscoff spread.", "", 1, 4.9, 5, "Trending", 1),
]


def hash_password(password: str, salt: str | None = None) -> str:
    salt = salt or secrets.token_hex(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt.encode("utf-8"), 100_000).hex()
    return f"pbkdf2_sha256${salt}${digest}"


def verify_password(password: str, stored: str) -> bool:
    parts = stored.split("$")
    if len(parts) != 3 or parts[0] != "pbkdf2_sha256":
        return False
    _, salt, expected = parts
    candidate = hash_password(password, salt).split("$")[2]
    return hmac.compare_digest(candidate, expected)


def _ensure_column(conn: sqlite3.Connection, table: str, column: str, definition: str) -> None:
    cols = {row[1] for row in conn.execute(f"PRAGMA table_info({table})").fetchall()}
    if column not in cols:
        conn.execute(f"ALTER TABLE {table} ADD COLUMN {column} {definition}")


def init_db(db_path: Path) -> None:
    conn = sqlite3.connect(db_path)
    try:
        conn.executescript(
            """
            PRAGMA foreign_keys = ON;

            CREATE TABLE IF NOT EXISTS admin_users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                username TEXT NOT NULL UNIQUE,
                password_hash TEXT NOT NULL,
                role TEXT NOT NULL DEFAULT 'owner',
                api_token TEXT,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS customer_users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                phone TEXT DEFAULT '',
                password_hash TEXT NOT NULL,
                firebase_uid TEXT DEFAULT '',
                api_token TEXT,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS cafe_settings (
                setting_key TEXT PRIMARY KEY,
                setting_value TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS categories (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE,
                icon_name TEXT NOT NULL DEFAULT 'cup.and.saucer.fill',
                sort_order INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS promo_banners (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                subtitle TEXT NOT NULL,
                badge_text TEXT NOT NULL DEFAULT 'OFFER',
                accent_hex TEXT NOT NULL DEFAULT '#7A3E1D',
                filter_category TEXT DEFAULT 'All',
                is_active INTEGER NOT NULL DEFAULT 1,
                sort_order INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS ai_prompts (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                mode TEXT NOT NULL DEFAULT 'customer',
                label TEXT NOT NULL,
                prompt_text TEXT NOT NULL,
                sort_order INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS menu_items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                price REAL NOT NULL,
                original_price REAL,
                category TEXT NOT NULL DEFAULT 'Coffee',
                description TEXT DEFAULT '',
                image_url TEXT DEFAULT '',
                is_veg INTEGER NOT NULL DEFAULT 1,
                rating REAL NOT NULL DEFAULT 4.6,
                prep_time_mins INTEGER NOT NULL DEFAULT 10,
                tag TEXT DEFAULT '',
                is_available INTEGER NOT NULL DEFAULT 1,
                created_at TEXT DEFAULT CURRENT_TIMESTAMP,
                updated_at TEXT DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS orders (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                customer_name TEXT NOT NULL,
                customer_phone TEXT DEFAULT '',
                delivery_address TEXT DEFAULT 'Counter Pickup',
                delivery_lat REAL,
                delivery_lng REAL,
                rider_lat REAL,
                rider_lng REAL,
                rider_name TEXT DEFAULT 'Rohan (Cafe Aura Rider)',
                rider_phone TEXT DEFAULT '+91 98765 00112',
                total_amount REAL NOT NULL DEFAULT 0.0,
                status TEXT NOT NULL DEFAULT 'Pending',
                payment_status TEXT NOT NULL DEFAULT 'Pending',
                payment_method TEXT DEFAULT '',
                payment_txn_id TEXT DEFAULT '',
                eta_minutes INTEGER NOT NULL DEFAULT 15,
                customer_rating INTEGER,
                customer_review TEXT DEFAULT '',
                cancel_reason TEXT DEFAULT '',
                notes TEXT DEFAULT '',
                created_at TEXT DEFAULT CURRENT_TIMESTAMP,
                updated_at TEXT DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS order_items (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                order_id INTEGER NOT NULL,
                menu_item_id INTEGER NOT NULL,
                item_name TEXT NOT NULL,
                quantity INTEGER NOT NULL DEFAULT 1,
                unit_price REAL NOT NULL,
                line_total REAL NOT NULL,
                FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE,
                FOREIGN KEY (menu_item_id) REFERENCES menu_items(id) ON DELETE RESTRICT
            );

            CREATE TABLE IF NOT EXISTS payments (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                order_id INTEGER NOT NULL,
                txn_ref TEXT NOT NULL UNIQUE,
                gateway_txn_id TEXT DEFAULT '',
                amount REAL NOT NULL,
                method TEXT DEFAULT '',
                status TEXT NOT NULL DEFAULT 'created',
                created_at TEXT DEFAULT CURRENT_TIMESTAMP,
                FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS ai_chat_logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                mode TEXT NOT NULL DEFAULT 'customer',
                user_message TEXT NOT NULL,
                assistant_reply TEXT NOT NULL,
                provider TEXT NOT NULL DEFAULT 'local-menu-ai',
                created_at TEXT DEFAULT CURRENT_TIMESTAMP
            );
            """
        )

        # Safe migrations for pre-existing cafe.db files
        _ensure_column(conn, "menu_items", "original_price", "REAL")
        _ensure_column(conn, "menu_items", "is_veg", "INTEGER NOT NULL DEFAULT 1")
        _ensure_column(conn, "menu_items", "rating", "REAL NOT NULL DEFAULT 4.6")
        _ensure_column(conn, "menu_items", "prep_time_mins", "INTEGER NOT NULL DEFAULT 10")
        _ensure_column(conn, "menu_items", "tag", "TEXT DEFAULT ''")
        _ensure_column(conn, "orders", "delivery_address", "TEXT DEFAULT 'Counter Pickup'")
        _ensure_column(conn, "orders", "delivery_lat", "REAL")
        _ensure_column(conn, "orders", "delivery_lng", "REAL")
        _ensure_column(conn, "orders", "rider_lat", "REAL")
        _ensure_column(conn, "orders", "rider_lng", "REAL")
        _ensure_column(conn, "orders", "rider_name", "TEXT DEFAULT 'Rohan (Cafe Aura Rider)'")
        _ensure_column(conn, "orders", "rider_phone", "TEXT DEFAULT '+91 98765 00112'")
        _ensure_column(conn, "orders", "payment_status", "TEXT NOT NULL DEFAULT 'Pending'")
        _ensure_column(conn, "orders", "payment_method", "TEXT DEFAULT ''")
        _ensure_column(conn, "orders", "payment_txn_id", "TEXT DEFAULT ''")
        _ensure_column(conn, "orders", "eta_minutes", "INTEGER NOT NULL DEFAULT 15")
        _ensure_column(conn, "orders", "customer_rating", "INTEGER")
        _ensure_column(conn, "orders", "customer_review", "TEXT DEFAULT ''")
        _ensure_column(conn, "orders", "cancel_reason", "TEXT DEFAULT ''")
        _ensure_column(conn, "orders", "updated_at", "TEXT DEFAULT CURRENT_TIMESTAMP")

        if conn.execute("SELECT COUNT(*) FROM admin_users").fetchone()[0] == 0:
            conn.execute(
                "INSERT INTO admin_users (username, password_hash, role) VALUES (?, ?, ?)",
                ("admin", hash_password("password123"), "owner"),
            )

        conn.executemany(
            "INSERT OR IGNORE INTO cafe_settings (setting_key, setting_value) VALUES (?, ?)",
            [
                ("cafe_name", "Cafe Aura"),
                ("cafe_tagline", "Freshly brewed in 10 mins"),
                ("cafe_lat", "28.6315"),
                ("cafe_lng", "77.2167"),
                ("currency_symbol", "₹"),
                (
                    "customer_ai_welcome",
                    "Namaste! Main Cafe Aura AI Barista hoon. Budget, cravings ya combo batao — main live menu se best picks aur offers suggest karunga.",
                ),
            ],
        )
        # Upgrade legacy default name to Cafe Aura if unchanged
        conn.execute(
            "UPDATE cafe_settings SET setting_value = 'Cafe Aura' WHERE setting_key = 'cafe_name' AND setting_value IN ('CafeAI', 'CafeAI Express')"
        )

        conn.executemany(
            "INSERT OR IGNORE INTO categories (name, icon_name, sort_order) VALUES (?, ?, ?)",
            [
                ("Coffee", "cup.and.saucer.fill", 1),
                ("Cold Brews", "snowflake", 2),
                ("Tea", "leaf.fill", 3),
                ("Snacks", "takeoutbag.and.cup.and.straw.fill", 4),
                ("Burgers & Wraps", "fork.knife", 5),
                ("Desserts", "birthday.cake.fill", 6),
            ],
        )

        if conn.execute("SELECT COUNT(*) FROM promo_banners").fetchone()[0] == 0:
            conn.executemany(
                "INSERT INTO promo_banners (title, subtitle, badge_text, accent_hex, filter_category, is_active, sort_order) VALUES (?, ?, ?, ?, ?, ?, ?)",
                [
                    ("Fresh Brews in 10 Mins", "Flat 20% OFF on Signature Coffees & Combos", "FLASH DEAL", "#7A3E1D", "Coffee", 1, 1),
                    ("Chill & Sip Summer", "Iced Lattes, Cold Brews & Thick Shakes", "COOLERS", "#1B5E7A", "Cold Brews", 1, 2),
                    ("Evening Snack Cravings", "Hot Sandwiches, Garlic Bread & Wraps", "HOT & CRISPY", "#2F6F4E", "Snacks", 1, 3),
                ],
            )

        if conn.execute("SELECT COUNT(*) FROM ai_prompts").fetchone()[0] == 0:
            conn.executemany(
                "INSERT INTO ai_prompts (mode, label, prompt_text, sort_order) VALUES (?, ?, ?, ?)",
                [
                    ("customer", "₹300 Combo", "₹300 ke andar coffee aur snacks suggest karo", 1),
                    ("customer", "Snacks < ₹150", "Best snacks under ₹150", 2),
                    ("customer", "Cold Drinks", "Cold coffee options dikhao", 3),
                    ("customer", "Bestsellers", "Aaj ke bestseller items kaunse hain?", 4),
                    ("admin", "Sales Summary", "Aaj ki sales summary aur revenue batao", 1),
                    ("admin", "Unavailable Items", "Kaunse items unavailable hain?", 2),
                    ("admin", "Top Selling", "Sabse zyada kaunse items sell ho rahe hain?", 3),
                ],
            )

        # Seed rich menu if empty or still on small legacy 8-item seed without ratings
        existing_names = {r[0] for r in conn.execute("SELECT name FROM menu_items").fetchall()}
        if len(existing_names) == 0:
            conn.executemany(
                """INSERT INTO menu_items
                   (name, price, original_price, category, description, image_url, is_veg, rating, prep_time_mins, tag, is_available)
                   VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                SEED_MENU,
            )
        elif len(existing_names) <= 8:
            for item in SEED_MENU:
                if item[0] not in existing_names:
                    conn.execute(
                        """INSERT INTO menu_items
                           (name, price, original_price, category, description, image_url, is_veg, rating, prep_time_mins, tag, is_available)
                           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                        item,
                    )

        conn.commit()
    finally:
        conn.close()


def format_menu_row(row: sqlite3.Row) -> dict[str, Any]:
    return {
        "id": int(row["id"]),
        "name": row["name"],
        "price": float(row["price"]),
        "original_price": float(row["original_price"]) if row["original_price"] is not None else None,
        "category": row["category"],
        "description": row["description"] or "",
        "image_url": row["image_url"] or "",
        "is_veg": int(row["is_veg"] if row["is_veg"] is not None else 1) == 1,
        "rating": float(row["rating"] if row["rating"] is not None else 4.6),
        "prep_time_mins": int(row["prep_time_mins"] if row["prep_time_mins"] is not None else 10),
        "tag": row["tag"] or "",
        "is_available": int(row["is_available"]) == 1,
    }


def _cafe_coords(conn: sqlite3.Connection) -> tuple[float, float]:
    rows = conn.execute(
        "SELECT setting_key, setting_value FROM cafe_settings WHERE setting_key IN ('cafe_lat', 'cafe_lng')"
    ).fetchall()
    mapping = {r["setting_key"]: r["setting_value"] for r in rows}
    try:
        return float(mapping.get("cafe_lat", 28.6315)), float(mapping.get("cafe_lng", 77.2167))
    except ValueError:
        return 28.6315, 77.2167


def maybe_advance_order(conn: sqlite3.Connection, row: sqlite3.Row) -> sqlite3.Row:
    """Automatically progresses active confirmed orders and interpolates live rider GPS."""
    transitions = {
        "Confirmed": ("Preparing", 8, 5),
        "Preparing": ("Out for Delivery", 3, 6),
        "Out for Delivery": ("Completed", 0, 8),
    }
    status = row["status"]
    if status not in transitions:
        return row
    stamp = row["updated_at"] or row["created_at"]
    if not stamp:
        return row
    try:
        updated_dt = datetime.strptime(stamp, "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
    except ValueError:
        return row
    elapsed = (datetime.now(timezone.utc) - updated_dt).total_seconds()
    next_status, next_eta, threshold = transitions[status]

    cafe_lat, cafe_lng = _cafe_coords(conn)
    deliv_lat = float(row["delivery_lat"]) if row["delivery_lat"] is not None else (cafe_lat + 0.0085)
    deliv_lng = float(row["delivery_lng"]) if row["delivery_lng"] is not None else (cafe_lng + 0.0072)

    if elapsed >= threshold:
        new_rider_lat = deliv_lat if next_status == "Completed" else cafe_lat
        new_rider_lng = deliv_lng if next_status == "Completed" else cafe_lng
        if next_status == "Out for Delivery":
            new_rider_lat = cafe_lat + (deliv_lat - cafe_lat) * 0.2
            new_rider_lng = cafe_lng + (deliv_lng - cafe_lng) * 0.2
        conn.execute(
            "UPDATE orders SET status = ?, eta_minutes = ?, rider_lat = ?, rider_lng = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
            (next_status, next_eta, new_rider_lat, new_rider_lng, row["id"]),
        )
        conn.commit()
        refreshed = conn.execute("SELECT * FROM orders WHERE id = ?", (row["id"],)).fetchone()
        return refreshed or row

    # While Out for Delivery, smoothly move rider closer on every poll
    if status == "Out for Delivery":
        fraction = min(0.95, max(0.2, elapsed / threshold))
        interp_lat = cafe_lat + (deliv_lat - cafe_lat) * fraction
        interp_lng = cafe_lng + (deliv_lng - cafe_lng) * fraction
        conn.execute(
            "UPDATE orders SET rider_lat = ?, rider_lng = ? WHERE id = ?",
            (interp_lat, interp_lng, row["id"]),
        )
        conn.commit()
        refreshed = conn.execute("SELECT * FROM orders WHERE id = ?", (row["id"],)).fetchone()
        return refreshed or row
    return row


def format_order(conn: sqlite3.Connection, row: sqlite3.Row) -> dict[str, Any]:
    cafe_lat, cafe_lng = _cafe_coords(conn)
    deliv_lat = float(row["delivery_lat"]) if row["delivery_lat"] is not None else (cafe_lat + 0.0085)
    deliv_lng = float(row["delivery_lng"]) if row["delivery_lng"] is not None else (cafe_lng + 0.0072)
    rider_lat = float(row["rider_lat"]) if row["rider_lat"] is not None else cafe_lat
    rider_lng = float(row["rider_lng"]) if row["rider_lng"] is not None else cafe_lng
    items = conn.execute(
        "SELECT menu_item_id, item_name AS name, quantity, unit_price, line_total FROM order_items WHERE order_id = ?",
        (row["id"],),
    ).fetchall()
    return {
        "id": int(row["id"]),
        "customer_name": row["customer_name"],
        "customer_phone": row["customer_phone"] or "",
        "delivery_address": row["delivery_address"] or "Counter Pickup",
        "cafe_lat": cafe_lat,
        "cafe_lng": cafe_lng,
        "delivery_lat": deliv_lat,
        "delivery_lng": deliv_lng,
        "rider_lat": rider_lat,
        "rider_lng": rider_lng,
        "rider_name": row["rider_name"] or "Rohan (Cafe Aura Rider)",
        "rider_phone": row["rider_phone"] or "+91 98765 00112",
        "total_amount": float(row["total_amount"]),
        "status": row["status"],
        "payment_status": row["payment_status"] or "Pending",
        "payment_method": row["payment_method"] or "",
        "payment_txn_id": row["payment_txn_id"] or "",
        "eta_minutes": int(row["eta_minutes"] if row["eta_minutes"] is not None else 15),
        "customer_rating": int(row["customer_rating"]) if row["customer_rating"] is not None else None,
        "customer_review": row["customer_review"] or "",
        "cancel_reason": row["cancel_reason"] or "",
        "notes": row["notes"] or "",
        "created_at": row["created_at"],
        "updated_at": row["updated_at"] or row["created_at"],
        "items": [
            {
                "menu_item_id": int(i["menu_item_id"]),
                "name": i["name"],
                "quantity": int(i["quantity"]),
                "unit_price": float(i["unit_price"]),
                "line_total": float(i["line_total"]),
            }
            for i in items
        ],
    }


def call_openai_responses(
    api_key: str,
    model: str,
    mode: str,
    user_message: str,
    available_menu: list[dict[str, Any]],
    sales_summary: dict[str, Any] | None,
) -> tuple[str, list[dict[str, Any]]] | None:
    system_prompt = (
        "You are an intelligent Cafe Admin Business Assistant. Answer concisely using ONLY the live menu and sales JSON."
        if mode == "admin"
        else "You are a friendly Cafe AI Barista & Ordering Assistant (respond naturally in Hinglish or English matching the user). "
        "Recommend items ONLY from the provided available_menu JSON with exact INR prices. "
        "If recommending items, append a fenced block ```suggested_json [{\"menu_item_id\": 1, \"name\": \"...\", \"price\": 150, \"quantity\": 1}] ``` at the end."
    )
    context_json = json.dumps({"available_menu": available_menu, "sales_summary": sales_summary}, ensure_ascii=False)
    payload = json.dumps(
        {
            "model": model,
            "instructions": system_prompt,
            "input": f"Live Cafe Data:\n{context_json}\n\nUser Question: {user_message}",
        }
    ).encode("utf-8")

    req = urllib.request.Request(
        "https://api.openai.com/v1/responses",
        data=payload,
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {api_key}"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=25) as resp:
            data = json.loads(resp.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError):
        return None

    text = data.get("output_text") or ""
    if not text and isinstance(data.get("output"), list):
        for item in data["output"]:
            for block in item.get("content", []):
                if block.get("text"):
                    text += block["text"]
    if not text:
        return None

    suggested: list[dict[str, Any]] = []
    match = re.search(r"```suggested_json\s*(\[.*?\])\s*```", text, re.S)
    if match:
        try:
            parsed = json.loads(match.group(1))
            if isinstance(parsed, list):
                suggested = parsed
        except json.JSONDecodeError:
            pass
        text = text.replace(match.group(0), "").strip()
    return text, suggested


def local_cafe_ai(
    mode: str,
    user_message: str,
    all_menu: list[dict[str, Any]],
    sales_summary: dict[str, Any] | None,
) -> tuple[str, list[dict[str, Any]]]:
    available = [m for m in all_menu if m["is_available"]]
    if mode == "admin" and sales_summary is not None:
        top_items = ", ".join(
            f"{t['item_name']} ({t['qty_sold']} sold)" for t in sales_summary.get("top_items", [])
        ) or "No orders yet"
        unavailable = ", ".join(sales_summary.get("unavailable_items", [])) or "None"
        reply = (
            f"Cafe Business Summary:\n"
            f"• Total Active Orders: {sales_summary['total_orders']}\n"
            f"• Live Open Orders: {sales_summary['open_orders']}\n"
            f"• Total Revenue: ₹{sales_summary['total_revenue']:.0f}\n"
            f"• Top Selling Items: {top_items}\n"
            f"• Unavailable Items: {unavailable}"
        )
        return reply, []

    lower = user_message.lower()
    budget_match = re.search(r"(?:under|andar|below|within|rs\.?|₹)\s*(\d+)", lower)
    if not budget_match:
        budget_match = re.search(r"(\d+)\s*(?:ke andar|rupees|rs|inr|₹)", lower)
    budget = float(budget_match.group(1)) if budget_match else None

    wants_coffee = any(k in lower for k in ("coffee", "cappuccino", "latte", "espresso", "mocha", "americano", "cold brew"))
    wants_tea = any(k in lower for k in ("chai", "tea", "matcha"))
    wants_cold = any(k in lower for k in ("cold", "iced", "chill", "shake"))
    wants_snacks = any(k in lower for k in ("snack", "sandwich", "bread", "food", "burger", "wrap", "fries", "pizza", "panini", "khana"))
    wants_dessert = any(k in lower for k in ("sweet", "dessert", "brownie", "muffin", "cake", "cheesecake"))
    wants_drinks_generic = any(k in lower for k in ("drink", "beverage")) and not wants_coffee and not wants_tea
    wants_bestseller = "bestseller" in lower or "popular" in lower or "best" in lower

    if budget is not None and ((wants_coffee or wants_tea or wants_drinks_generic) and wants_snacks):
        if wants_coffee and not wants_tea:
            drinks = [m for m in available if m["category"] in ("Coffee", "Cold Brews") and "shake" not in m["name"].lower()]
        elif wants_tea and not wants_coffee:
            drinks = [m for m in available if m["category"] == "Tea"]
        else:
            drinks = [m for m in available if m["category"] in ("Coffee", "Cold Brews", "Tea")]
        drinks = sorted(drinks, key=lambda x: x["price"])
        snacks = sorted([m for m in available if m["category"] in ("Snacks", "Burgers & Wraps")], key=lambda x: x["price"])
        best_combo: tuple[float, list[dict[str, Any]]] | None = None
        for d in drinks:
            for s in snacks:
                total = d["price"] + s["price"]
                if total <= budget and (best_combo is None or total > best_combo[0]):
                    best_combo = (total, [d, s])
        if best_combo:
            total, combo = best_combo
            suggested = [{"menu_item_id": i["id"], "name": i["name"], "price": i["price"], "quantity": 1} for i in combo]
            names = " + ".join(f"{i['name']} (₹{i['price']:.0f})" for i in combo)
            return (
                f"₹{budget:.0f} ke andar best combo ye rahega:\n• {names}\nTotal: ₹{total:.0f}\n\nNeeche 'Add All to Cart' tap karke direct order kar sakte ho!",
                suggested,
            )

    filtered = list(available)
    if wants_coffee and not wants_tea and not wants_snacks and not wants_dessert:
        filtered = [
            m
            for m in filtered
            if (
                m["category"] == "Coffee"
                or ("coffee" in m["name"].lower() or "latte" in m["name"].lower() or "americano" in m["name"].lower())
            )
            and m["category"] != "Tea"
            and ("shake" not in m["name"].lower() or "shake" in lower)
        ]
        if wants_cold:
            cold_only = [m for m in filtered if m["category"] == "Cold Brews" or "cold" in m["name"].lower() or "iced" in m["name"].lower()]
            if cold_only:
                filtered = cold_only
    elif wants_tea and not wants_coffee and not wants_snacks:
        filtered = [m for m in filtered if m["category"] == "Tea" or "chai" in m["name"].lower() or "tea" in m["name"].lower()]
    elif wants_drinks_generic and not wants_snacks and not wants_dessert:
        filtered = [m for m in filtered if m["category"] in ("Coffee", "Cold Brews", "Tea")]
    elif wants_snacks and not wants_coffee and not wants_tea:
        filtered = [m for m in filtered if m["category"] in ("Snacks", "Burgers & Wraps") or any(w in m["name"].lower() or w in m["category"].lower() for w in ("pizza", "sandwich", "burger", "wrap", "fries", "bread"))]
    elif wants_dessert and not wants_coffee and not wants_tea:
        filtered = [m for m in filtered if m["category"] == "Desserts"]
    else:
        # Dynamic keyword match against live categories & item names (handles custom Admin categories like Pizza, Pasta, etc.)
        tokens = [t for t in re.findall(r"[a-z]{3,}", lower) if t not in ("best", "good", "suggest", "batao", "dikhao", "under", "andar", "for", "with", "want", "need", "please", "menu", "item", "items", "what", "which")]
        kw_matches = [
            m
            for m in filtered
            if any(t in m["name"].lower() or t in m["category"].lower() or t in m["description"].lower() for t in tokens)
        ]
        if kw_matches:
            filtered = kw_matches

    if wants_bestseller and not budget:
        bests = [m for m in filtered if m.get("tag")]
        if bests:
            filtered = sorted(bests, key=lambda x: x.get("rating", 4.5), reverse=True)

    if budget is not None:
        under_budget = [m for m in filtered if m["price"] <= budget]
        if under_budget:
            filtered = under_budget

    picks = sorted(filtered or available, key=lambda x: (-x.get("rating", 4.5), x["price"]))[:3]
    suggested = [{"menu_item_id": i["id"], "name": i["name"], "price": i["price"], "quantity": 1} for i in picks]
    lines = "\n".join(f"• {i['name']} — ₹{i['price']:.0f} (★ {i.get('rating', 4.6)} • {i['prep_time_mins']} mins)" for i in picks)
    header = f"₹{budget:.0f} budget ke hisaab se live menu picks:" if budget else "Live menu se top recommendations:"
    return f"{header}\n{lines}\n\nTap karke seedha cart mein add kar sakte ho!", suggested


class CafeAppHandler(BaseHTTPRequestHandler):
    db_path: Path = DEFAULT_DB_PATH

    def log_message(self, format: str, *args: Any) -> None:  # noqa: A002
        if os.environ.get("CAFE_VERBOSE") == "1":
            super().log_message(format, *args)

    def _conn(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.db_path)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON")
        return conn

    def _send_json(self, status_code: int, ok: bool, message: str, data: Any = None) -> None:
        body = json.dumps({"status": ok, "message": message, "data": data}, ensure_ascii=False).encode("utf-8")
        self.send_response(status_code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")
        self.end_headers()
        self.wfile.write(body)

    def _read_json(self) -> dict[str, Any]:
        length = int(self.headers.get("Content-Length", "0") or 0)
        if length <= 0:
            return {}
        raw = self.rfile.read(length).decode("utf-8")
        try:
            parsed = json.loads(raw)
            return parsed if isinstance(parsed, dict) else {}
        except json.JSONDecodeError:
            return {}

    def _require_admin(self, conn: sqlite3.Connection) -> sqlite3.Row | None:
        auth = self.headers.get("Authorization", "")
        match = re.match(r"Bearer\s+(.+)", auth, re.I)
        if not match:
            self._send_json(HTTPStatus.UNAUTHORIZED, False, "Unauthorized: Missing Bearer token")
            return None
        token = match.group(1).strip()
        user = conn.execute("SELECT id, username, role FROM admin_users WHERE api_token = ?", (token,)).fetchone()
        if not user:
            self._send_json(HTTPStatus.UNAUTHORIZED, False, "Unauthorized: Invalid token")
            return None
        return user

    def _serve_static(self, base_dir: Path, rel_path: str) -> None:
        target = (base_dir / rel_path.lstrip("/")).resolve()
        if not str(target).startswith(str(base_dir.resolve())) or not target.is_file():
            self.send_error(HTTPStatus.NOT_FOUND, "Not Found")
            return
        ext_map = {
            ".html": "text/html; charset=utf-8",
            ".css": "text/css; charset=utf-8",
            ".js": "application/javascript; charset=utf-8",
            ".json": "application/json; charset=utf-8",
            ".svg": "image/svg+xml",
            ".png": "image/png",
            ".jpg": "image/jpeg",
            ".jpeg": "image/jpeg",
            ".webp": "image/webp",
            ".gif": "image/gif",
        }
        content = target.read_bytes()
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", ext_map.get(target.suffix, "application/octet-stream"))
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_OPTIONS(self) -> None:  # noqa: N802
        self.send_response(HTTPStatus.NO_CONTENT)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, Authorization")
        self.end_headers()

    def do_GET(self) -> None:  # noqa: N802
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path
        query = urllib.parse.parse_qs(parsed.query)

        if path in ("/", "/admin", "/admin/"):
            self._serve_static(ADMIN_DIR, "index.html")
            return
        if path.startswith("/admin/"):
            self._serve_static(ADMIN_DIR, path[len("/admin/") :])
            return
        if path in ("/styles.css", "/app.js"):
            self._serve_static(ADMIN_DIR, path)
            return
        if path.startswith("/payment/"):
            self._serve_static(PAYMENT_DIR, path[len("/payment/") :] or "checkout.html")
            return
        if path.startswith("/uploads/"):
            UPLOADS_DIR.mkdir(parents=True, exist_ok=True)
            self._serve_static(UPLOADS_DIR, path[len("/uploads/") :])
            return

        if path == "/api/health":
            self._send_json(HTTPStatus.OK, True, "CafeAIApp local server running", {"db": str(self.db_path)})
            return

        if path == "/api/app_config.php":
            conn = self._conn()
            try:
                settings_rows = conn.execute("SELECT setting_key, setting_value FROM cafe_settings").fetchall()
                settings = {r["setting_key"]: r["setting_value"] for r in settings_rows}
                cat_rows = conn.execute(
                    "SELECT id, name, icon_name, sort_order FROM categories ORDER BY sort_order ASC, id ASC"
                ).fetchall()
                categories = [
                    {
                        "id": int(r["id"]),
                        "name": r["name"],
                        "icon_name": r["icon_name"],
                        "sort_order": int(r["sort_order"]),
                    }
                    for r in cat_rows
                ]
                banner_rows = conn.execute(
                    "SELECT id, title, subtitle, badge_text, accent_hex, filter_category FROM promo_banners WHERE is_active = 1 ORDER BY sort_order ASC, id ASC"
                ).fetchall()
                banners = [
                    {
                        "id": int(r["id"]),
                        "title": r["title"],
                        "subtitle": r["subtitle"],
                        "badge_text": r["badge_text"],
                        "accent_hex": r["accent_hex"],
                        "filter_category": r["filter_category"] or "All",
                    }
                    for r in banner_rows
                ]
                prompt_rows = conn.execute(
                    "SELECT id, mode, label, prompt_text FROM ai_prompts ORDER BY sort_order ASC, id ASC"
                ).fetchall()
                customer_prompts = [
                    {"id": int(r["id"]), "label": r["label"], "prompt": r["prompt_text"]}
                    for r in prompt_rows
                    if r["mode"] == "customer"
                ]
                admin_prompts = [
                    {"id": int(r["id"]), "label": r["label"], "prompt": r["prompt_text"]}
                    for r in prompt_rows
                    if r["mode"] == "admin"
                ]
                self._send_json(
                    HTTPStatus.OK,
                    True,
                    "App configuration fetched",
                    {
                        "cafe_name": settings.get("cafe_name", "CafeAI Express"),
                        "cafe_tagline": settings.get("cafe_tagline", "Freshly brewed in 10 mins"),
                        "currency_symbol": settings.get("currency_symbol", "₹"),
                        "customer_ai_welcome": settings.get(
                            "customer_ai_welcome", "Welcome! Ask me anything about our live menu."
                        ),
                        "categories": categories,
                        "banners": banners,
                        "order_statuses": list(ALLOWED_ORDER_STATUSES),
                        "customer_ai_prompts": customer_prompts,
                        "admin_ai_prompts": admin_prompts,
                    },
                )
            finally:
                conn.close()
            return

        if path == "/api/menu_list.php":
            include_unavailable = query.get("include_unavailable", ["0"])[0] == "1"
            category = query.get("category", [""])[0].strip()
            conn = self._conn()
            try:
                sql = "SELECT * FROM menu_items WHERE 1=1"
                params: list[Any] = []
                if not include_unavailable:
                    sql += " AND is_available = 1"
                if category and category.lower() != "all":
                    sql += " AND category = ?"
                    params.append(category)
                sql += " ORDER BY id ASC"
                rows = conn.execute(sql, params).fetchall()
                self._send_json(HTTPStatus.OK, True, "Menu fetched successfully", [format_menu_row(r) for r in rows])
            finally:
                conn.close()
            return

        if path == "/api/order_list.php":
            status_filter = query.get("status", [""])[0].strip()
            conn = self._conn()
            try:
                sql = "SELECT * FROM orders"
                params = []
                if status_filter and status_filter.lower() != "all":
                    sql += " WHERE status = ?"
                    params.append(status_filter)
                sql += " ORDER BY id DESC LIMIT 100"
                rows = [maybe_advance_order(conn, r) for r in conn.execute(sql, params).fetchall()]
                self._send_json(HTTPStatus.OK, True, "Orders fetched", [format_order(conn, r) for r in rows])
            finally:
                conn.close()
            return

        if path == "/api/order_detail.php":
            try:
                order_id = int(query.get("id", ["0"])[0])
            except ValueError:
                order_id = 0
            if order_id <= 0:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid order id required")
                return
            conn = self._conn()
            try:
                row = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                if not row:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Order not found")
                    return
                row = maybe_advance_order(conn, row)
                self._send_json(HTTPStatus.OK, True, "Order detail fetched", format_order(conn, row))
            finally:
                conn.close()
            return

        self._send_json(HTTPStatus.NOT_FOUND, False, f"Unknown endpoint: {path}")

    def do_POST(self) -> None:  # noqa: N802
        path = urllib.parse.urlparse(self.path).path
        data = self._read_json()

        if path == "/api/login.php":
            username = str(data.get("username", "")).strip()
            password = str(data.get("password", ""))
            if not username or not password:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "Username and password are required")
                return
            conn = self._conn()
            try:
                user = conn.execute("SELECT id, username, password_hash, role FROM admin_users WHERE username = ?", (username,)).fetchone()
                if not user or not verify_password(password, user["password_hash"]):
                    self._send_json(HTTPStatus.UNAUTHORIZED, False, "Invalid username or password")
                    return
                token = secrets.token_hex(32)
                conn.execute("UPDATE admin_users SET api_token = ? WHERE id = ?", (token, user["id"]))
                conn.commit()
                self._send_json(HTTPStatus.OK, True, "Login successful", {"token": token, "username": user["username"], "role": user["role"]})
            finally:
                conn.close()
            return

        if path == "/api/customer_auth.php":
            action = str(data.get("action", "login")).strip().lower()
            email = str(data.get("email", "")).strip().lower()
            password = str(data.get("password", ""))
            name = str(data.get("name", "")).strip()
            phone = str(data.get("phone", "")).strip()
            firebase_uid = str(data.get("firebase_uid", "")).strip()
            conn = self._conn()
            try:
                if action == "firebase_sync":
                    if not email or not firebase_uid:
                        self._send_json(HTTPStatus.BAD_REQUEST, False, "Email and firebase_uid are required")
                        return
                    user = conn.execute("SELECT * FROM customer_users WHERE email = ?", (email,)).fetchone()
                    token = secrets.token_hex(32)
                    if not user:
                        display_name = name or email.split("@")[0]
                        cur = conn.execute(
                            "INSERT INTO customer_users (name, email, phone, password_hash, firebase_uid, api_token) VALUES (?, ?, ?, ?, ?, ?)",
                            (display_name, email, phone, hash_password(secrets.token_hex(16)), firebase_uid, token),
                        )
                        conn.commit()
                        self._send_json(
                            HTTPStatus.OK,
                            True,
                            "Firebase account synced",
                            {"id": cur.lastrowid, "name": display_name, "email": email, "phone": phone, "token": token, "role": "customer", "firebase_uid": firebase_uid},
                        )
                        return
                    conn.execute("UPDATE customer_users SET firebase_uid = ?, api_token = ? WHERE id = ?", (firebase_uid, token, user["id"]))
                    conn.commit()
                    self._send_json(
                        HTTPStatus.OK,
                        True,
                        "Firebase account synced",
                        {"id": int(user["id"]), "name": user["name"], "email": user["email"], "phone": user["phone"] or "", "token": token, "role": "customer", "firebase_uid": firebase_uid},
                    )
                    return

                if action == "phone_login":
                    if not phone or len(re.sub(r"\D", "", phone)) < 8:
                        self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid mobile number is required")
                        return
                    norm_phone = re.sub(r"\s+", "", phone)
                    user = conn.execute("SELECT * FROM customer_users WHERE phone = ?", (norm_phone,)).fetchone()
                    token = secrets.token_hex(32)
                    if not user:
                        display_name = name or f"Guest {norm_phone[-4:]}"
                        pseudo_email = f"{re.sub(r'[^0-9]', '', norm_phone)}@mobile.cafeaura"
                        cur = conn.execute(
                            "INSERT INTO customer_users (name, email, phone, password_hash, firebase_uid, api_token) VALUES (?, ?, ?, ?, ?, ?)",
                            (display_name, pseudo_email, norm_phone, hash_password(secrets.token_hex(16)), firebase_uid, token),
                        )
                        conn.commit()
                        self._send_json(
                            HTTPStatus.OK,
                            True,
                            "Mobile login successful",
                            {"id": cur.lastrowid, "name": display_name, "email": pseudo_email, "phone": norm_phone, "token": token, "role": "customer", "firebase_uid": firebase_uid},
                        )
                        return
                    conn.execute("UPDATE customer_users SET api_token = ?, firebase_uid = COALESCE(NULLIF(?, ''), firebase_uid) WHERE id = ?", (token, firebase_uid, user["id"]))
                    conn.commit()
                    self._send_json(
                        HTTPStatus.OK,
                        True,
                        "Mobile login successful",
                        {"id": int(user["id"]), "name": user["name"], "email": user["email"], "phone": user["phone"] or norm_phone, "token": token, "role": "customer", "firebase_uid": user["firebase_uid"] or firebase_uid},
                    )
                    return

                if not email or not password:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Email and password are required")
                    return

                if action == "register":
                    if not name:
                        self._send_json(HTTPStatus.BAD_REQUEST, False, "Name is required for registration")
                        return
                    if conn.execute("SELECT id FROM customer_users WHERE email = ?", (email,)).fetchone():
                        self._send_json(HTTPStatus.CONFLICT, False, "Account with this email already exists")
                        return
                    token = secrets.token_hex(32)
                    cur = conn.execute(
                        "INSERT INTO customer_users (name, email, phone, password_hash, firebase_uid, api_token) VALUES (?, ?, ?, ?, ?, ?)",
                        (name, email, phone, hash_password(password), firebase_uid, token),
                    )
                    conn.commit()
                    self._send_json(
                        HTTPStatus.CREATED,
                        True,
                        "Account created successfully",
                        {"id": cur.lastrowid, "name": name, "email": email, "phone": phone, "token": token, "role": "customer", "firebase_uid": firebase_uid},
                    )
                    return

                user = conn.execute("SELECT * FROM customer_users WHERE email = ?", (email,)).fetchone()
                if not user or not verify_password(password, user["password_hash"]):
                    self._send_json(HTTPStatus.UNAUTHORIZED, False, "Invalid email or password")
                    return
                token = secrets.token_hex(32)
                conn.execute("UPDATE customer_users SET api_token = ? WHERE id = ?", (token, user["id"]))
                conn.commit()
                self._send_json(
                    HTTPStatus.OK,
                    True,
                    "Login successful",
                    {"id": int(user["id"]), "name": user["name"], "email": user["email"], "phone": user["phone"] or "", "token": token, "role": "customer", "firebase_uid": user["firebase_uid"] or ""},
                )
            finally:
                conn.close()
            return

        if path == "/api/menu_add.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                name = str(data.get("name", "")).strip()
                try:
                    price = float(data.get("price", -1))
                except (TypeError, ValueError):
                    price = -1
                if not name or price < 0:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid name and non-negative price are required")
                    return
                original_price = float(data["original_price"]) if data.get("original_price") not in (None, "") else None
                category = str(data.get("category", "Coffee")).strip() or "Coffee"
                description = str(data.get("description", "")).strip()
                image_url = str(data.get("image_url", "")).strip()
                is_veg = 1 if data.get("is_veg", True) else 0
                rating = float(data.get("rating", 4.6) or 4.6)
                prep_time_mins = int(data.get("prep_time_mins", 10) or 10)
                tag = str(data.get("tag", "")).strip()
                is_available = 1 if data.get("is_available", True) else 0
                cur = conn.execute(
                    """INSERT INTO menu_items
                       (name, price, original_price, category, description, image_url, is_veg, rating, prep_time_mins, tag, is_available)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""",
                    (name, price, original_price, category, description, image_url, is_veg, rating, prep_time_mins, tag, is_available),
                )
                conn.commit()
                row = conn.execute("SELECT * FROM menu_items WHERE id = ?", (cur.lastrowid,)).fetchone()
                self._send_json(HTTPStatus.CREATED, True, "Menu item added", format_menu_row(row))
            finally:
                conn.close()
            return

        if path == "/api/menu_update.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                item_id = int(data.get("id", 0) or 0)
                existing = conn.execute("SELECT * FROM menu_items WHERE id = ?", (item_id,)).fetchone()
                if not existing:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Menu item not found")
                    return
                name = str(data["name"]).strip() if "name" in data else existing["name"]
                price = float(data["price"]) if "price" in data else float(existing["price"])
                if not name or price < 0:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid name and non-negative price are required")
                    return
                original_price = (
                    (float(data["original_price"]) if data["original_price"] not in (None, "") else None)
                    if "original_price" in data
                    else existing["original_price"]
                )
                category = str(data["category"]).strip() if "category" in data else existing["category"]
                description = str(data["description"]).strip() if "description" in data else (existing["description"] or "")
                image_url = str(data["image_url"]).strip() if "image_url" in data else (existing["image_url"] or "")
                is_veg = (1 if data["is_veg"] else 0) if "is_veg" in data else int(existing["is_veg"] if existing["is_veg"] is not None else 1)
                rating = float(data["rating"]) if "rating" in data else float(existing["rating"] or 4.6)
                prep_time_mins = int(data["prep_time_mins"]) if "prep_time_mins" in data else int(existing["prep_time_mins"] or 10)
                tag = str(data["tag"]).strip() if "tag" in data else (existing["tag"] or "")
                is_available = (1 if data["is_available"] else 0) if "is_available" in data else int(existing["is_available"])
                conn.execute(
                    """
                    UPDATE menu_items
                    SET name = ?, price = ?, original_price = ?, category = ?, description = ?, image_url = ?,
                        is_veg = ?, rating = ?, prep_time_mins = ?, tag = ?, is_available = ?, updated_at = CURRENT_TIMESTAMP
                    WHERE id = ?
                    """,
                    (name, price, original_price, category or "Coffee", description, image_url, is_veg, rating, prep_time_mins, tag, is_available, item_id),
                )
                conn.commit()
                row = conn.execute("SELECT * FROM menu_items WHERE id = ?", (item_id,)).fetchone()
                self._send_json(HTTPStatus.OK, True, "Menu item updated", format_menu_row(row))
            finally:
                conn.close()
            return

        if path == "/api/menu_delete.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                item_id = int(data.get("id", 0) or 0)
                hard_delete = bool(data.get("hard_delete", False))
                existing = conn.execute("SELECT id FROM menu_items WHERE id = ?", (item_id,)).fetchone()
                if not existing:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Menu item not found")
                    return
                if hard_delete:
                    try:
                        conn.execute("DELETE FROM menu_items WHERE id = ?", (item_id,))
                        conn.commit()
                        self._send_json(HTTPStatus.OK, True, "Menu item permanently deleted", {"id": item_id, "deleted": True})
                        return
                    except sqlite3.IntegrityError:
                        conn.execute("UPDATE menu_items SET is_available = 0 WHERE id = ?", (item_id,))
                        conn.commit()
                        self._send_json(
                            HTTPStatus.OK,
                            True,
                            "Item has order history, marked unavailable instead",
                            {"id": item_id, "is_available": False, "deleted": False},
                        )
                        return
                conn.execute("UPDATE menu_items SET is_available = 0 WHERE id = ?", (item_id,))
                conn.commit()
                self._send_json(HTTPStatus.OK, True, "Menu item marked unavailable", {"id": item_id, "is_available": False, "deleted": False})
            finally:
                conn.close()
            return

        if path == "/api/place_order.php":
            customer_name = str(data.get("customer_name", "Walk-in Guest")).strip() or "Walk-in Guest"
            customer_phone = str(data.get("customer_phone", "")).strip()
            delivery_address = str(data.get("delivery_address", "Counter Pickup")).strip() or "Counter Pickup"
            deliv_lat_in = data.get("delivery_lat")
            deliv_lng_in = data.get("delivery_lng")
            notes = str(data.get("notes", "")).strip()
            items_input = data.get("items", [])
            if not isinstance(items_input, list) or len(items_input) == 0:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "Order must contain at least one item")
                return
            conn = self._conn()
            try:
                resolved: list[dict[str, Any]] = []
                total_amount = 0.0
                max_prep = 8
                for entry in items_input:
                    menu_id = int(entry.get("menu_item_id", 0) or 0)
                    qty = max(1, int(entry.get("quantity", 1) or 1))
                    row = conn.execute("SELECT id, name, price, prep_time_mins, is_available FROM menu_items WHERE id = ?", (menu_id,)).fetchone()
                    if not row or int(row["is_available"]) != 1:
                        self._send_json(HTTPStatus.BAD_REQUEST, False, f"Item #{menu_id} is unavailable or does not exist")
                        return
                    unit_price = float(row["price"])
                    line_total = round(unit_price * qty, 2)
                    total_amount += line_total
                    max_prep = max(max_prep, int(row["prep_time_mins"] or 10))
                    resolved.append(
                        {
                            "menu_item_id": int(row["id"]),
                            "name": row["name"],
                            "quantity": qty,
                            "unit_price": unit_price,
                            "line_total": line_total,
                        }
                    )
                eta_minutes = max_prep + (2 if "pickup" in delivery_address.lower() else 8)
                cafe_lat, cafe_lng = _cafe_coords(conn)
                d_lat = float(deliv_lat_in) if deliv_lat_in not in (None, "") else (cafe_lat + 0.0085)
                d_lng = float(deliv_lng_in) if deliv_lng_in not in (None, "") else (cafe_lng + 0.0072)
                cur = conn.execute(
                    """INSERT INTO orders
                       (customer_name, customer_phone, delivery_address, delivery_lat, delivery_lng, rider_lat, rider_lng, total_amount, status, payment_status, eta_minutes, notes)
                       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'Pending', 'Pending', ?, ?)""",
                    (customer_name, customer_phone, delivery_address, d_lat, d_lng, cafe_lat, cafe_lng, round(total_amount, 2), eta_minutes, notes),
                )
                order_id = cur.lastrowid
                conn.executemany(
                    "INSERT INTO order_items (order_id, menu_item_id, item_name, quantity, unit_price, line_total) VALUES (?, ?, ?, ?, ?, ?)",
                    [(order_id, i["menu_item_id"], i["name"], i["quantity"], i["unit_price"], i["line_total"]) for i in resolved],
                )
                conn.commit()
                order_row = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                self._send_json(HTTPStatus.CREATED, True, "Order placed successfully", format_order(conn, order_row))
            finally:
                conn.close()
            return

        if path == "/api/create_payment.php":
            order_id = int(data.get("order_id", 0) or 0)
            if order_id <= 0:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid order_id required")
                return
            conn = self._conn()
            try:
                order_row = conn.execute("SELECT id, total_amount FROM orders WHERE id = ?", (order_id,)).fetchone()
                if not order_row:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Order not found")
                    return
                txn_ref = "TXN_" + secrets.token_hex(5).upper()
                amount = float(order_row["total_amount"])
                conn.execute(
                    "INSERT INTO payments (order_id, txn_ref, amount, status) VALUES (?, ?, ?, 'created')",
                    (order_id, txn_ref, amount),
                )
                conn.commit()
                host_hdr = self.headers.get("Host") or "127.0.0.1:8080"
                currency_row = conn.execute(
                    "SELECT setting_value FROM cafe_settings WHERE setting_key = 'currency_symbol'"
                ).fetchone()
                curr = currency_row["setting_value"] if currency_row else "₹"
                checkout_url = (
                    f"http://{host_hdr}/payment/checkout.html"
                    f"?txn={urllib.parse.quote(txn_ref)}&order_id={order_id}&amount={amount:.2f}&currency={urllib.parse.quote(curr)}"
                )
                self._send_json(
                    HTTPStatus.CREATED,
                    True,
                    "Payment session created",
                    {"order_id": order_id, "txn_ref": txn_ref, "amount": amount, "checkout_url": checkout_url},
                )
            finally:
                conn.close()
            return

        if path == "/api/verify_payment.php":
            txn_ref = str(data.get("txn_ref", "")).strip()
            method = str(data.get("method", "UPI")).strip() or "UPI"
            outcome = str(data.get("outcome", "success")).strip().lower()
            if not txn_ref:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "txn_ref required")
                return
            conn = self._conn()
            try:
                payment = conn.execute("SELECT id, order_id FROM payments WHERE txn_ref = ?", (txn_ref,)).fetchone()
                if not payment:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Payment session not found")
                    return
                order_id = int(payment["order_id"])
                if outcome == "failed":
                    conn.execute("UPDATE payments SET status = 'failed', method = ? WHERE id = ?", (method, payment["id"]))
                    conn.execute(
                        "UPDATE orders SET payment_status = 'Failed', payment_method = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                        (method, order_id),
                    )
                    conn.commit()
                    self._send_json(
                        HTTPStatus.PAYMENT_REQUIRED,
                        False,
                        "Payment failed",
                        {"order_id": order_id, "txn_ref": txn_ref, "payment_status": "Failed", "payment_method": method, "gateway_txn_id": ""},
                    )
                    return

                gateway_txn_id = "GW_" + secrets.token_hex(5).upper()
                pay_status = "COD" if method.upper() == "COD" else "Paid"
                conn.execute(
                    "UPDATE payments SET status = 'paid', method = ?, gateway_txn_id = ? WHERE id = ?",
                    (method, gateway_txn_id, payment["id"]),
                )
                conn.execute(
                    "UPDATE orders SET status = 'Confirmed', eta_minutes = 12, payment_status = ?, payment_method = ?, payment_txn_id = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                    (pay_status, method, gateway_txn_id, order_id),
                )
                conn.commit()
                self._send_json(
                    HTTPStatus.OK,
                    True,
                    "Payment verified & order confirmed",
                    {
                        "order_id": order_id,
                        "txn_ref": txn_ref,
                        "gateway_txn_id": gateway_txn_id,
                        "payment_status": pay_status,
                        "payment_method": method,
                        "status": "Confirmed",
                    },
                )
            finally:
                conn.close()
            return

        if path == "/api/rate_order.php":
            order_id = int(data.get("order_id", 0) or 0)
            rating = int(data.get("rating", 0) or 0)
            review = str(data.get("review", "")).strip()
            if order_id <= 0 or rating < 1 or rating > 5:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid order_id and rating (1-5) required")
                return
            conn = self._conn()
            try:
                existing = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                if not existing:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Order not found")
                    return
                conn.execute(
                    "UPDATE orders SET customer_rating = ?, customer_review = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                    (rating, review, order_id),
                )
                conn.commit()
                updated = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                self._send_json(HTTPStatus.OK, True, "Thank you for rating your order!", format_order(conn, updated))
            finally:
                conn.close()
            return

        if path == "/api/cancel_order.php":
            order_id = int(data.get("order_id", 0) or 0)
            reason = str(data.get("reason", "Cancelled by customer")).strip() or "Cancelled by customer"
            if order_id <= 0:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid order_id is required")
                return
            conn = self._conn()
            try:
                existing = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                if not existing:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Order not found")
                    return
                if existing["status"] in ("Out for Delivery", "Completed", "Cancelled"):
                    self._send_json(HTTPStatus.BAD_REQUEST, False, f"Order cannot be cancelled once {existing['status']}")
                    return
                new_pay_status = "Refunded" if existing["payment_status"] == "Paid" else existing["payment_status"]
                conn.execute(
                    "UPDATE orders SET status = 'Cancelled', eta_minutes = 0, payment_status = ?, cancel_reason = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                    (new_pay_status, reason, order_id),
                )
                conn.commit()
                updated = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                self._send_json(HTTPStatus.OK, True, "Order cancelled successfully", format_order(conn, updated))
            finally:
                conn.close()
            return

        if path == "/api/update_rider_location.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                order_id = int(data.get("order_id", 0) or 0)
                r_lat = float(data.get("rider_lat", 0))
                r_lng = float(data.get("rider_lng", 0))
                if order_id <= 0:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid order_id required")
                    return
                conn.execute(
                    "UPDATE orders SET rider_lat = ?, rider_lng = ? WHERE id = ?",
                    (r_lat, r_lng, order_id),
                )
                conn.commit()
                updated = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                self._send_json(HTTPStatus.OK, True, "Rider location updated", format_order(conn, updated))
            finally:
                conn.close()
            return

        if path == "/api/order_status.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                order_id = int(data.get("id", 0) or 0)
                status = str(data.get("status", "")).strip()
                if order_id <= 0 or status not in ALLOWED_ORDER_STATUSES:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Valid order id and status required")
                    return
                existing = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                if not existing:
                    self._send_json(HTTPStatus.NOT_FOUND, False, "Order not found")
                    return
                eta_map = {"Pending": 15, "Confirmed": 12, "Preparing": 8, "Out for Delivery": 4, "Completed": 0, "Cancelled": 0}
                conn.execute(
                    "UPDATE orders SET status = ?, eta_minutes = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?",
                    (status, eta_map.get(status, 0), order_id),
                )
                conn.commit()
                updated = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
                self._send_json(HTTPStatus.OK, True, "Order status updated", format_order(conn, updated))
            finally:
                conn.close()
            return

        if path == "/api/ai_chat.php":
            user_message = str(data.get("message", "")).strip()
            mode = "admin" if data.get("mode") == "admin" else "customer"
            if not user_message:
                self._send_json(HTTPStatus.BAD_REQUEST, False, "Message is required")
                return
            conn = self._conn()
            try:
                if mode == "admin" and not self._require_admin(conn):
                    return
                all_menu = [format_menu_row(r) for r in conn.execute("SELECT * FROM menu_items ORDER BY id").fetchall()]
                available_menu = [m for m in all_menu if m["is_available"]]
                sales_summary = None
                if mode == "admin":
                    stats = conn.execute(
                        "SELECT COUNT(*) AS total_orders, COALESCE(SUM(total_amount), 0) AS revenue FROM orders WHERE status != 'Cancelled'"
                    ).fetchone()
                    open_cnt = conn.execute(
                        "SELECT COUNT(*) AS cnt FROM orders WHERE status IN ('Pending', 'Preparing', 'Out for Delivery')"
                    ).fetchone()
                    top_rows = conn.execute(
                        "SELECT item_name, SUM(quantity) AS qty_sold, SUM(line_total) AS item_revenue "
                        "FROM order_items GROUP BY item_name ORDER BY qty_sold DESC LIMIT 5"
                    ).fetchall()
                    sales_summary = {
                        "total_orders": int(stats["total_orders"]),
                        "open_orders": int(open_cnt["cnt"]),
                        "total_revenue": float(stats["revenue"]),
                        "top_items": [dict(r) for r in top_rows],
                        "unavailable_items": [m["name"] for m in all_menu if not m["is_available"]],
                    }

                api_key = os.environ.get("OPENAI_API_KEY", "").strip()
                model = os.environ.get("OPENAI_MODEL", "gpt-4o-mini").strip() or "gpt-4o-mini"
                provider = "local-menu-ai"
                reply = ""
                suggested: list[dict[str, Any]] = []

                if api_key:
                    ai_res = call_openai_responses(api_key, model, mode, user_message, available_menu, sales_summary)
                    if ai_res is not None:
                        reply, suggested = ai_res
                        provider = "openai-responses"

                if not reply:
                    reply, suggested = local_cafe_ai(mode, user_message, all_menu, sales_summary)

                conn.execute(
                    "INSERT INTO ai_chat_logs (mode, user_message, assistant_reply, provider) VALUES (?, ?, ?, ?)",
                    (mode, user_message, reply, provider),
                )
                conn.commit()
                self._send_json(
                    HTTPStatus.OK,
                    True,
                    "AI response generated",
                    {"reply": reply, "suggested_items": suggested, "provider": provider},
                )
            finally:
                conn.close()
            return

        if path == "/api/upload_image.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                orig_name = str(data.get("filename", "photo.jpg")).strip()
                data_b64 = str(data.get("data_base64", "")).strip()
                if not data_b64:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Image data is required")
                    return
                match = re.match(r"^data:image/([a-zA-Z0-9+]+);base64,(.+)$", data_b64)
                if match:
                    ext = match.group(1).lower()
                    if ext == "jpeg":
                        ext = "jpg"
                    b64_payload = match.group(2)
                else:
                    ext = Path(orig_name).suffix.lstrip(".").lower() or "jpg"
                    b64_payload = data_b64
                if ext not in ("jpg", "jpeg", "png", "webp", "gif"):
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Unsupported image format")
                    return
                try:
                    raw_bytes = base64.b64decode(b64_payload, validate=True)
                except Exception:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Invalid base64 image payload")
                    return
                if len(raw_bytes) == 0 or len(raw_bytes) > 5 * 1024 * 1024:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Image must be under 5MB")
                    return
                menu_upload_dir = UPLOADS_DIR / "menu"
                menu_upload_dir.mkdir(parents=True, exist_ok=True)
                filename = f"item_{secrets.token_hex(6)}.{ext}"
                (menu_upload_dir / filename).write_bytes(raw_bytes)
                self._send_json(HTTPStatus.CREATED, True, "Image uploaded", {"image_url": f"/uploads/menu/{filename}"})
            finally:
                conn.close()
            return

        if path == "/api/category_add.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                name = str(data.get("name", "")).strip()
                icon_name = str(data.get("icon_name", "cup.and.saucer.fill")).strip() or "cup.and.saucer.fill"
                if not name:
                    self._send_json(HTTPStatus.BAD_REQUEST, False, "Category name is required")
                    return
                try:
                    cur = conn.execute(
                        "INSERT INTO categories (name, icon_name) VALUES (?, ?)",
                        (name, icon_name),
                    )
                    conn.commit()
                except sqlite3.IntegrityError:
                    self._send_json(HTTPStatus.CONFLICT, False, "Category already exists")
                    return
                self._send_json(
                    HTTPStatus.CREATED,
                    True,
                    "Category added",
                    {"id": cur.lastrowid, "name": name, "icon_name": icon_name, "sort_order": 0},
                )
            finally:
                conn.close()
            return

        if path == "/api/settings_update.php":
            conn = self._conn()
            try:
                if not self._require_admin(conn):
                    return
                for key in ("cafe_name", "cafe_tagline", "currency_symbol", "customer_ai_welcome"):
                    if key in data:
                        val = str(data[key]).strip()
                        if val:
                            conn.execute(
                                "INSERT INTO cafe_settings (setting_key, setting_value) VALUES (?, ?) "
                                "ON CONFLICT(setting_key) DO UPDATE SET setting_value = excluded.setting_value",
                                (key, val),
                            )
                conn.commit()
                self._send_json(HTTPStatus.OK, True, "Settings updated")
            finally:
                conn.close()
            return

        self._send_json(HTTPStatus.NOT_FOUND, False, f"Unknown endpoint: {path}")


def run_server(host: str = "0.0.0.0", port: int = 8080, db_path: Path = DEFAULT_DB_PATH) -> None:
    init_db(db_path)
    CafeAppHandler.db_path = db_path
    server = ThreadingHTTPServer((host, port), CafeAppHandler)
    print(f"CafeAIApp server running on http://127.0.0.1:{port} (listening on {host}:{port})")
    print(f"  - Web Admin Panel: http://127.0.0.1:{port}/admin/")
    print(f"  - API Base URL:    http://127.0.0.1:{port}/api/")
    print(f"  - Default Admin:   username=admin  password=password123")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down server...")
        server.server_close()


if __name__ == "__main__":
    port_env = int(os.environ.get("CAFE_PORT", "8080"))
    host_env = os.environ.get("CAFE_HOST", "0.0.0.0")
    run_server(host=host_env, port=port_env)
