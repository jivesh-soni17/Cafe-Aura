<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
    json_response(false, 'Method not allowed', null, 405);
}

$pdo = get_pdo();

$settingsRows = $pdo->query('SELECT setting_key, setting_value FROM cafe_settings')->fetchAll();
$settings = [];
foreach ($settingsRows as $row) {
    $settings[$row['setting_key']] = $row['setting_value'];
}

$categories = $pdo->query('SELECT id, name, icon_name, sort_order FROM categories ORDER BY sort_order ASC, id ASC')->fetchAll();
$categories = array_map(static fn(array $row): array => [
    'id' => (int)$row['id'],
    'name' => $row['name'],
    'icon_name' => $row['icon_name'],
    'sort_order' => (int)$row['sort_order'],
], $categories);

$banners = $pdo->query('SELECT id, title, subtitle, badge_text, accent_hex, filter_category FROM promo_banners WHERE is_active = 1 ORDER BY sort_order ASC, id ASC')->fetchAll();
$banners = array_map(static fn(array $row): array => [
    'id' => (int)$row['id'],
    'title' => $row['title'],
    'subtitle' => $row['subtitle'],
    'badge_text' => $row['badge_text'],
    'accent_hex' => $row['accent_hex'],
    'filter_category' => $row['filter_category'] ?? 'All',
], $banners);

$promptsRows = $pdo->query('SELECT id, mode, label, prompt_text FROM ai_prompts ORDER BY sort_order ASC, id ASC')->fetchAll();
$customerPrompts = [];
$adminPrompts = [];
foreach ($promptsRows as $row) {
    $item = [
        'id' => (int)$row['id'],
        'label' => $row['label'],
        'prompt' => $row['prompt_text'],
    ];
    if ($row['mode'] === 'admin') {
        $adminPrompts[] = $item;
    } else {
        $customerPrompts[] = $item;
    }
}

json_response(true, 'App configuration fetched', [
    'cafe_name' => $settings['cafe_name'] ?? 'Cafe Aura',
    'cafe_tagline' => $settings['cafe_tagline'] ?? 'Freshly brewed in 10 mins',
    'currency_symbol' => $settings['currency_symbol'] ?? '₹',
    'customer_ai_welcome' => $settings['customer_ai_welcome'] ?? 'Welcome to Cafe Aura! Ask me anything about our live menu.',
    'categories' => $categories,
    'banners' => $banners,
    'order_statuses' => ['Pending', 'Confirmed', 'Preparing', 'Out for Delivery', 'Completed', 'Cancelled'],
    'customer_ai_prompts' => $customerPrompts,
    'admin_ai_prompts' => $adminPrompts,
]);
