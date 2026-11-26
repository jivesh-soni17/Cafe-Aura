# CafeAIApp — Complete Full-Stack iOS + Admin Panel + AI Backend

A complete, runnable Cafe App built with the **hybrid UIKit + SwiftUI** architecture for iOS alongside a **Web Admin Panel**, **SQLite / MySQL Database**, **REST APIs**, and **LLM AI Assistant**.

## Project Structure

- `ios/` — Xcode project (`CafeAIApp.xcodeproj`)
  - **Hybrid UIKit + SwiftUI Architecture**:
    - `UIKit` `UITabBarController` + `UINavigationController` (`MainTabBarController.swift`, `SceneDelegate.swift`) manages navigation bars, tab badges, and lifecycle.
    - `SwiftUI` screens (`MenuView`, `AIChatView`, `CartView`, `OrdersView`, `OwnerPanelView`) are hosted via `UIHostingController`.
    - Native UIKit bridges (`UIActivityViewController` share sheet, `SFSafariViewController` web admin launcher, `UIImpactFeedbackGenerator` haptics) via `UIKitBridges.swift`.
- `backend/local_server/server.py` — Zero-dependency Python 3 + SQLite server that mirrors the PHP REST API contract, seeds sample menu items, serves the Web Admin Panel, and runs AI chat locally (or proxies to OpenAI Responses API if `OPENAI_API_KEY` is set).
- `backend/php_api/` — Production PHP + MySQL REST APIs ready for cPanel / VPS hosting.
- `database/schema.sql` — MySQL `cafe_db` schema & seed data for phpMyAdmin import.
- `admin_panel/` — Web Admin Dashboard (`index.html`, `styles.css`, `app.js`) for managing Menu Items, Prices, Availability, Orders, and AI Business Insights.

## Quick Start (Run Locally on Mac + Xcode Simulator)

### 1. Start the Backend + Database + Admin Panel
```bash
cd /Users/sagarmodi/Desktop/CafeAIApp/backend/local_server
python3 server.py
```
- **Web Admin Panel**: Open http://127.0.0.1:8080/admin/
- **Default Owner Login**: Username `admin` / Password `password123`
- **Optional OpenAI LLM**:
  ```bash
  export OPENAI_API_KEY="sk-..."
  python3 server.py
  ```
  (Without an OpenAI key, the built-in live-menu AI solver handles customer budget/combo queries and admin summaries automatically.)

### 2. Open & Run the Xcode iOS App
```bash
open /Users/sagarmodi/Desktop/CafeAIApp/ios/CafeAIApp.xcodeproj
```
1. Select an iPhone Simulator and press **Cmd + R**.
2. The iOS app connects to `http://127.0.0.1:8080/api` out of the box.
3. Update any price or availability in the Web Admin Panel and pull-to-refresh in the iOS **Menu** tab to see changes live.

## Production Deployment (cPanel / VPS with PHP & MySQL)
1. Import `database/schema.sql` in **phpMyAdmin**.
2. Upload `backend/php_api/` to `public_html/api/` and configure DB credentials (or environment variables `CAFE_DB_HOST`, `CAFE_DB_NAME`, `CAFE_DB_USER`, `CAFE_DB_PASS`, `OPENAI_API_KEY`).
3. Upload `admin_panel/` to `public_html/admin/`.
4. In `ios/CafeAIApp/Core/Config/APIConstants.swift` (or inside the app's **Admin** tab), set the API Base URL to `https://yourcafe.com/api`.
