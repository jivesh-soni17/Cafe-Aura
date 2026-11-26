-- CafeAIApp MySQL Database Schema (Rich Menu + Banners + Payments + Live Tracking)
-- Import this file in phpMyAdmin or MySQL CLI for production cPanel/VPS hosting.

CREATE DATABASE IF NOT EXISTS cafe_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE cafe_db;

CREATE TABLE IF NOT EXISTS admin_users (
    id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(60) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    role VARCHAR(30) NOT NULL DEFAULT 'owner',
    api_token VARCHAR(128) NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS customer_users (
    id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    email VARCHAR(160) NOT NULL UNIQUE,
    phone VARCHAR(30) DEFAULT '',
    password_hash VARCHAR(255) NOT NULL,
    firebase_uid VARCHAR(128) NULL,
    api_token VARCHAR(128) NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS cafe_settings (
    setting_key VARCHAR(80) PRIMARY KEY,
    setting_value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS categories (
    id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(60) NOT NULL UNIQUE,
    icon_name VARCHAR(60) NOT NULL DEFAULT 'cup.and.saucer.fill',
    sort_order INT NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS promo_banners (
    id INT AUTO_INCREMENT PRIMARY KEY,
    title VARCHAR(120) NOT NULL,
    subtitle VARCHAR(180) NOT NULL,
    badge_text VARCHAR(40) NOT NULL DEFAULT 'OFFER',
    accent_hex VARCHAR(12) NOT NULL DEFAULT '#7A3E1D',
    filter_category VARCHAR(60) DEFAULT 'All',
    is_active TINYINT(1) NOT NULL DEFAULT 1,
    sort_order INT NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS ai_prompts (
    id INT AUTO_INCREMENT PRIMARY KEY,
    mode VARCHAR(20) NOT NULL DEFAULT 'customer',
    label VARCHAR(80) NOT NULL,
    prompt_text VARCHAR(255) NOT NULL,
    sort_order INT NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS menu_items (
    id INT AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(120) NOT NULL,
    price DECIMAL(10,2) NOT NULL,
    original_price DECIMAL(10,2) NULL,
    category VARCHAR(60) NOT NULL DEFAULT 'Coffee',
    description TEXT,
    image_url VARCHAR(500) DEFAULT '',
    is_veg TINYINT(1) NOT NULL DEFAULT 1,
    rating DECIMAL(3,1) NOT NULL DEFAULT 4.6,
    prep_time_mins INT NOT NULL DEFAULT 10,
    tag VARCHAR(40) DEFAULT '',
    is_available TINYINT(1) NOT NULL DEFAULT 1,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS orders (
    id INT AUTO_INCREMENT PRIMARY KEY,
    customer_name VARCHAR(120) NOT NULL,
    customer_phone VARCHAR(30) DEFAULT '',
    delivery_address VARCHAR(255) DEFAULT 'Counter Pickup',
    delivery_lat DOUBLE NULL,
    delivery_lng DOUBLE NULL,
    rider_lat DOUBLE NULL,
    rider_lng DOUBLE NULL,
    rider_name VARCHAR(80) DEFAULT '',
    rider_phone VARCHAR(30) DEFAULT '',
    total_amount DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    status ENUM('Pending', 'Confirmed', 'Preparing', 'Out for Delivery', 'Completed', 'Cancelled') NOT NULL DEFAULT 'Pending',
    payment_status ENUM('Unpaid', 'Pending', 'Paid', 'COD', 'Failed') NOT NULL DEFAULT 'Unpaid',
    payment_method VARCHAR(40) DEFAULT '',
    payment_txn_id VARCHAR(100) DEFAULT '',
    eta_minutes INT NOT NULL DEFAULT 15,
    customer_rating INT NULL,
    customer_review TEXT,
    cancel_reason TEXT,
    notes TEXT,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS order_items (
    id INT AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    menu_item_id INT NOT NULL,
    item_name VARCHAR(120) NOT NULL,
    quantity INT NOT NULL DEFAULT 1,
    unit_price DECIMAL(10,2) NOT NULL,
    line_total DECIMAL(10,2) NOT NULL,
    CONSTRAINT fk_order_items_order FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE,
    CONSTRAINT fk_order_items_menu FOREIGN KEY (menu_item_id) REFERENCES menu_items(id) ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS payments (
    id INT AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    txn_ref VARCHAR(80) NOT NULL UNIQUE,
    gateway_txn_id VARCHAR(100) DEFAULT '',
    amount DECIMAL(10,2) NOT NULL,
    method VARCHAR(40) DEFAULT '',
    status VARCHAR(30) NOT NULL DEFAULT 'created',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_payments_order FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS ai_chat_logs (
    id INT AUTO_INCREMENT PRIMARY KEY,
    mode VARCHAR(20) NOT NULL DEFAULT 'customer',
    user_message TEXT NOT NULL,
    assistant_reply TEXT NOT NULL,
    provider VARCHAR(40) NOT NULL DEFAULT 'openai',
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO admin_users (username, password_hash, role)
SELECT 'admin', '$2y$10$92IXUNpkjO0rOQ5byMi.Ye4oKoEa3Ro9llC/.og/at2.uheWG/igi', 'owner'
WHERE NOT EXISTS (SELECT 1 FROM admin_users WHERE username = 'admin');

INSERT INTO cafe_settings (setting_key, setting_value)
SELECT * FROM (
    SELECT 'cafe_name', 'Cafe Aura' UNION ALL
    SELECT 'cafe_tagline', 'Freshly brewed in 10 mins' UNION ALL
    SELECT 'currency_symbol', '₹' UNION ALL
    SELECT 'customer_ai_welcome', 'Namaste! Main Cafe Aura AI Barista hoon. Budget, cravings ya combo batao — main live menu se best picks aur offers suggest karunga.'
) AS tmp
WHERE NOT EXISTS (SELECT 1 FROM cafe_settings LIMIT 1);

INSERT INTO categories (name, icon_name, sort_order)
SELECT * FROM (
    SELECT 'Coffee', 'cup.and.saucer.fill', 1 UNION ALL
    SELECT 'Cold Brews', 'snowflake', 2 UNION ALL
    SELECT 'Tea', 'leaf.fill', 3 UNION ALL
    SELECT 'Snacks', 'takeoutbag.and.cup.and.straw.fill', 4 UNION ALL
    SELECT 'Burgers & Wraps', 'fork.knife', 5 UNION ALL
    SELECT 'Desserts', 'birthday.cake.fill', 6
) AS tmp
WHERE NOT EXISTS (SELECT 1 FROM categories LIMIT 1);

INSERT INTO promo_banners (title, subtitle, badge_text, accent_hex, filter_category, is_active, sort_order)
SELECT * FROM (
    SELECT 'Fresh Brews in 10 Mins', 'Flat 20% OFF on Signature Coffees & Combos', 'FLASH DEAL', '#7A3E1D', 'Coffee', 1, 1 UNION ALL
    SELECT 'Chill & Sip Summer', 'Iced Lattes, Cold Brews & Thick Shakes', 'COOLERS', '#1B5E7A', 'Cold Brews', 1, 2 UNION ALL
    SELECT 'Evening Snack Cravings', 'Hot Sandwiches, Garlic Bread & Wraps', 'HOT & CRISPY', '#2F6F4E', 'Snacks', 1, 3
) AS tmp
WHERE NOT EXISTS (SELECT 1 FROM promo_banners LIMIT 1);

INSERT INTO ai_prompts (mode, label, prompt_text, sort_order)
SELECT * FROM (
    SELECT 'customer', '₹300 Combo', '₹300 ke andar coffee aur snacks suggest karo', 1 UNION ALL
    SELECT 'customer', 'Snacks < ₹150', 'Best snacks under ₹150', 2 UNION ALL
    SELECT 'customer', 'Cold Drinks', 'Cold coffee options dikhao', 3 UNION ALL
    SELECT 'customer', 'Bestsellers', 'Aaj ke bestseller items kaunse hain?', 4 UNION ALL
    SELECT 'admin', 'Sales Summary', 'Aaj ki sales summary aur revenue batao', 1 UNION ALL
    SELECT 'admin', 'Unavailable Items', 'Kaunse items unavailable hain?', 2 UNION ALL
    SELECT 'admin', 'Top Selling', 'Sabse zyada kaunse items sell ho rahe hain?', 3
) AS tmp
WHERE NOT EXISTS (SELECT 1 FROM ai_prompts LIMIT 1);

INSERT INTO menu_items (name, price, original_price, category, description, image_url, is_veg, rating, prep_time_mins, tag, is_available)
SELECT * FROM (
    SELECT 'Classic Cappuccino', 150.00, 180.00, 'Coffee', 'Double shot Arabica espresso topped with velvety micro-foam.', '', 1, 4.9, 6, 'Bestseller', 1 UNION ALL
    SELECT 'Hazelnut Latte', 190.00, 220.00, 'Coffee', 'Roasted Italian hazelnut syrup folded into silky steamed milk.', '', 1, 4.8, 7, 'Chef Pick', 1 UNION ALL
    SELECT 'Caramel Macchiato', 210.00, 240.00, 'Coffee', 'Espresso layered over vanilla milk with salted caramel drizzle.', '', 1, 4.7, 8, 'Popular', 1 UNION ALL
    SELECT 'Mocha Espresso', 180.00, NULL, 'Coffee', 'Dark Belgian cocoa blended with rich espresso & steamed milk.', '', 1, 4.6, 7, '', 1 UNION ALL
    SELECT 'Signature Cold Coffee', 180.00, 210.00, 'Cold Brews', 'Thick café-style blended cold coffee topped with choco dust.', '', 1, 4.9, 5, 'Bestseller', 1 UNION ALL
    SELECT 'Iced Americano', 130.00, NULL, 'Cold Brews', 'Double espresso poured over crystal ice and chilled water.', '', 1, 4.5, 4, 'Zero Sugar', 1 UNION ALL
    SELECT 'Vietnamese Iced Latte', 220.00, 250.00, 'Cold Brews', 'Bold dark roast over condensed milk and crushed ice.', '', 1, 4.8, 6, 'Trending', 1 UNION ALL
    SELECT 'Belgian Chocolate Shake', 230.00, 260.00, 'Cold Brews', 'Rich creamy dark chocolate thickshake with choco chips.', '', 1, 4.7, 7, '', 1 UNION ALL
    SELECT 'Adrak Masala Chai', 80.00, NULL, 'Tea', 'Slow-simmered Assam tea infused with ginger, cardamom & cloves.', '', 1, 4.9, 5, 'Bestseller', 1 UNION ALL
    SELECT 'Matcha Green Latte', 210.00, 240.00, 'Tea', 'Ceremonial Japanese matcha whisked with steamed oat/dairy milk.', '', 1, 4.6, 6, 'Antioxidant', 1 UNION ALL
    SELECT 'Peach Iced Tea', 140.00, NULL, 'Tea', 'Refreshing chilled black tea shaken with juicy peach & mint.', '', 1, 4.7, 4, '', 1 UNION ALL
    SELECT 'Bombay Grilled Sandwich', 140.00, 170.00, 'Snacks', 'Crispy 3-layer multigrain grill with mint chutney, cheese & veggies.', '', 1, 4.8, 10, 'Bestseller', 1 UNION ALL
    SELECT 'Cheese Garlic Bread', 150.00, NULL, 'Snacks', '4 toasted sourdough slices loaded with garlic herb butter & mozzarella.', '', 1, 4.7, 9, '', 1 UNION ALL
    SELECT 'Peri-Peri Crinkle Fries', 130.00, 160.00, 'Snacks', 'Golden crispy fries tossed in house spicy peri-peri seasoning.', '', 1, 4.6, 8, 'Spicy', 1 UNION ALL
    SELECT 'Paneer Tikka Panini', 220.00, 250.00, 'Burgers & Wraps', 'Smoky tandoori paneer, pickled onions & chipotle mayo in toasted ciabatta.', '', 1, 4.9, 12, 'Chef Pick', 1 UNION ALL
    SELECT 'Crispy Veggie Burger', 170.00, 199.00, 'Burgers & Wraps', 'Herb-crusted potato patty, cheddar slice, lettuce & jalapeño sauce.', '', 1, 4.6, 11, '', 1 UNION ALL
    SELECT 'Falafel Hummus Wrap', 190.00, NULL, 'Burgers & Wraps', 'Warm tortilla stuffed with crispy falafel, creamy hummus & tahini.', '', 1, 4.7, 10, 'High Protein', 1 UNION ALL
    SELECT 'Warm Choco Walnut Brownie', 160.00, 190.00, 'Desserts', 'Fudgy dark chocolate brownie loaded with roasted walnuts.', '', 1, 4.9, 5, 'Bestseller', 1 UNION ALL
    SELECT 'Blueberry Cream Muffin', 120.00, NULL, 'Desserts', 'Soft bakery muffin bursting with wild blueberries & sugar crumble.', '', 1, 4.6, 4, '', 1 UNION ALL
    SELECT 'Lotus Biscoff Cheesecake', 240.00, 280.00, 'Desserts', 'Velvety no-bake cheesecake topped with caramelized Biscoff spread.', '', 1, 4.9, 5, 'Trending', 1
) AS tmp
WHERE NOT EXISTS (SELECT 1 FROM menu_items LIMIT 1);
