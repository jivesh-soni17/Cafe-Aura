#!/usr/bin/env python3
"""Integration tests for CafeAIApp local backend + SQLite DB + Payment Gateway + Live Tracking."""

from __future__ import annotations

import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
from pathlib import Path

from server import CafeAppHandler, init_db


class CafeServerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.tmpdir = tempfile.TemporaryDirectory()
        cls.db_path = Path(cls.tmpdir.name) / "test_cafe.db"
        init_db(cls.db_path)
        CafeAppHandler.db_path = cls.db_path
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), CafeAppHandler)
        cls.port = cls.server.server_address[1]
        cls.base_url = f"http://127.0.0.1:{cls.port}"
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls) -> None:
        cls.server.shutdown()
        cls.server.server_close()
        cls.tmpdir.cleanup()

    def request(self, method: str, path: str, body: dict | None = None, token: str | None = None) -> tuple[int, dict]:
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        raw = json.dumps(body).encode("utf-8") if body is not None else None
        req = urllib.request.Request(f"{self.base_url}{path}", data=raw, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=5) as resp:
                return resp.status, json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as err:
            return err.code, json.loads(err.read().decode("utf-8"))

    def test_full_cafe_flow(self) -> None:
        # 0. Dynamic app config is served from DB with banners, categories, statuses
        code, cfg = self.request("GET", "/api/app_config.php")
        self.assertEqual(code, 200)
        self.assertTrue(cfg["status"])
        self.assertEqual(cfg["data"]["cafe_name"], "Cafe Aura")
        self.assertGreaterEqual(len(cfg["data"]["categories"]), 6)
        self.assertGreaterEqual(len(cfg["data"]["banners"]), 3)
        self.assertIn("Confirmed", cfg["data"]["order_statuses"])
        self.assertIn("Out for Delivery", cfg["data"]["order_statuses"])

        # 1. Public menu list has 20 rich seeded items
        code, res = self.request("GET", "/api/menu_list.php")
        self.assertEqual(code, 200)
        self.assertTrue(res["status"])
        self.assertGreaterEqual(len(res["data"]), 20)
        self.assertIn("rating", res["data"][0])
        self.assertIn("prep_time_mins", res["data"][0])

        # 2. Admin login, upload photo, & add item
        code, res = self.request("POST", "/api/login.php", {"username": "admin", "password": "password123"})
        self.assertEqual(code, 200)
        token = res["data"]["token"]

        tiny_png_b64 = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        code, up = self.request("POST", "/api/upload_image.php", {"filename": "brew.png", "data_base64": tiny_png_b64}, token=token)
        self.assertEqual(code, 201)
        self.assertTrue(up["data"]["image_url"].startswith("/uploads/menu/"))
        with urllib.request.urlopen(f"{self.base_url}{up['data']['image_url']}", timeout=5) as img_resp:
            self.assertEqual(img_resp.status, 200)

        code, res = self.request(
            "POST",
            "/api/menu_add.php",
            {"name": "Tiramisu Cold Brew", "price": 240, "original_price": 270, "category": "Cold Brews", "tag": "New", "rating": 4.9, "prep_time_mins": 6},
            token=token,
        )
        self.assertEqual(code, 201)
        new_id = res["data"]["id"]

        # 3. Place customer order
        code, res = self.request(
            "POST",
            "/api/place_order.php",
            {"customer_name": "Riya", "customer_phone": "9999999999", "delivery_address": "Table 4", "items": [{"menu_item_id": new_id, "quantity": 2}]},
        )
        self.assertEqual(code, 201)
        order_id = res["data"]["id"]
        self.assertEqual(res["data"]["total_amount"], 480.0)
        self.assertEqual(res["data"]["payment_status"], "Pending")

        # 4. Create & verify payment gateway session
        code, pay = self.request("POST", "/api/create_payment.php", {"order_id": order_id})
        self.assertEqual(code, 201)
        self.assertIn("/payment/checkout.html", pay["data"]["checkout_url"])
        txn_ref = pay["data"]["txn_ref"]

        code, ver = self.request("POST", "/api/verify_payment.php", {"txn_ref": txn_ref, "method": "UPI", "outcome": "success"})
        self.assertEqual(code, 200)
        self.assertEqual(ver["data"]["payment_status"], "Paid")
        self.assertEqual(ver["data"]["status"], "Confirmed")

        # 4b. Auto-progression advances Confirmed -> Preparing when elapsed >= 5s
        import sqlite3
        conn = sqlite3.connect(self.db_path)
        conn.execute("UPDATE orders SET updated_at = datetime('now', '-10 seconds') WHERE id = ?", (order_id,))
        conn.commit()
        conn.close()
        code, auto_detail = self.request("GET", f"/api/order_detail.php?id={order_id}")
        self.assertEqual(code, 200)
        self.assertEqual(auto_detail["data"]["status"], "Preparing")

        # 5. Live order detail, Blinkit/Zomato progression, and post-completion rating
        code, res = self.request("POST", "/api/order_status.php", {"id": order_id, "status": "Completed"}, token=token)
        self.assertEqual(code, 200)
        self.assertEqual(res["data"]["status"], "Completed")

        code, rated = self.request("POST", "/api/rate_order.php", {"order_id": order_id, "rating": 5, "review": "Awesome coffee!"})
        self.assertEqual(code, 200)
        self.assertEqual(rated["data"]["customer_rating"], 5)

        code, detail = self.request("GET", f"/api/order_detail.php?id={order_id}")
        self.assertEqual(code, 200)
        self.assertEqual(detail["data"]["payment_status"], "Paid")
        self.assertEqual(detail["data"]["payment_method"], "UPI")
        self.assertEqual(detail["data"]["status"], "Completed")
        self.assertEqual(detail["data"]["customer_rating"], 5)
        self.assertIn("rider_lat", detail["data"])
        self.assertIn("delivery_lat", detail["data"])

        # 5b. Customer can cancel an active Confirmed/Preparing order (with refund if Paid)
        code, cancel_test_order = self.request(
            "POST",
            "/api/place_order.php",
            {"customer_name": "CancelUser", "items": [{"menu_item_id": new_id, "quantity": 1}]},
        )
        self.assertEqual(code, 201)
        cancel_oid = cancel_test_order["data"]["id"]
        code, cancelled = self.request("POST", "/api/cancel_order.php", {"order_id": cancel_oid, "reason": "Changed my mind"})
        self.assertEqual(code, 200)
        self.assertEqual(cancelled["data"]["status"], "Cancelled")
        self.assertEqual(cancelled["data"]["cancel_reason"], "Changed my mind")

        # 6. Soft-disable menu item
        code, res = self.request("POST", "/api/menu_delete.php", {"id": new_id}, token=token)
        self.assertEqual(code, 200)
        self.assertFalse(res["data"]["is_available"])

        # 7. AI chat works & keeps coffee vs tea strictly separated
        code, res = self.request("POST", "/api/ai_chat.php", {"message": "300 ke andar coffee aur snacks suggest karo", "mode": "customer"})
        self.assertEqual(code, 200)
        self.assertGreater(len(res["data"]["suggested_items"]), 0)

        code, coffee_only = self.request("POST", "/api/ai_chat.php", {"message": "best coffee", "mode": "customer"})
        self.assertEqual(code, 200)
        names = [i["name"].lower() for i in coffee_only["data"]["suggested_items"]]
        self.assertGreater(len(names), 0)
        self.assertFalse(any("chai" in n or "tea" in n for n in names))

        # 8. Customer register + login + firebase sync
        code, reg = self.request(
            "POST",
            "/api/customer_auth.php",
            {"action": "register", "name": "Aarav", "email": "aarav@cafe.test", "phone": "9876543210", "password": "secret123"},
        )
        self.assertEqual(code, 201)
        self.assertEqual(reg["data"]["role"], "customer")
        code, log = self.request(
            "POST",
            "/api/customer_auth.php",
            {"action": "login", "email": "aarav@cafe.test", "password": "secret123"},
        )
        self.assertEqual(code, 200)
        self.assertTrue(log["data"]["token"])


if __name__ == "__main__":
    unittest.main()
