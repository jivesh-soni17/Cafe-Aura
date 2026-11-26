<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$userMessage = trim((string)($input['message'] ?? ''));
$mode = ($input['mode'] ?? 'customer') === 'admin' ? 'admin' : 'customer';

if ($userMessage === '') {
    json_response(false, 'Message is required', null, 400);
}

$pdo = get_pdo();
if ($mode === 'admin') {
    require_admin($pdo);
}

$menuStmt = $pdo->query('SELECT id, name, price, category, description, is_available FROM menu_items ORDER BY category, id');
$allMenu = array_map('format_menu_item', $menuStmt->fetchAll());
$availableMenu = array_values(array_filter($allMenu, static fn($m) => $m['is_available']));

$salesSummary = null;
if ($mode === 'admin') {
    $statsStmt = $pdo->query("SELECT COUNT(*) AS total_orders, COALESCE(SUM(total_amount), 0) AS revenue FROM orders WHERE status != 'Cancelled'");
    $stats = $statsStmt->fetch();
    $topStmt = $pdo->query("SELECT item_name, SUM(quantity) AS qty_sold, SUM(line_total) AS item_revenue FROM order_items GROUP BY item_name ORDER BY qty_sold DESC LIMIT 5");
    $salesSummary = [
        'total_orders' => (int)$stats['total_orders'],
        'total_revenue' => (float)$stats['revenue'],
        'top_items' => $topStmt->fetchAll(),
        'unavailable_items' => array_values(array_map(static fn($m) => $m['name'], array_filter($allMenu, static fn($m) => !$m['is_available']))),
    ];
}

$reply = '';
$suggestedItems = [];
$provider = 'local-menu-ai';

if (OPENAI_API_KEY !== '') {
    $systemPrompt = $mode === 'admin'
        ? 'You are an intelligent Cafe Admin Business Assistant. Answer using ONLY the provided live menu and sales JSON. Be concise and actionable.'
        : 'You are a friendly Cafe AI Barista & Ordering Assistant. Recommend items ONLY from the provided available menu JSON with exact INR (₹) prices. Always end with a JSON block ```suggested_json [...] ``` containing objects with menu_item_id, name, price, quantity if recommending items.';

    $contextPayload = json_encode([
        'available_menu' => $availableMenu,
        'all_menu_count' => count($allMenu),
        'sales_summary' => $salesSummary,
    ], JSON_UNESCAPED_UNICODE);

    $payload = [
        'model' => OPENAI_MODEL,
        'instructions' => $systemPrompt,
        'input' => "Live Cafe Data:\n{$contextPayload}\n\nUser Question: {$userMessage}",
    ];

    $ch = curl_init('https://api.openai.com/v1/responses');
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_POST => true,
        CURLOPT_HTTPHEADER => [
            'Content-Type: application/json',
            'Authorization: Bearer ' . OPENAI_API_KEY,
        ],
        CURLOPT_POSTFIELDS => json_encode($payload),
        CURLOPT_TIMEOUT => 25,
    ]);
    $rawResponse = curl_exec($ch);
    $httpCode = (int)curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    if ($rawResponse !== false && $httpCode >= 200 && $httpCode < 300) {
        $decoded = json_decode($rawResponse, true);
        $text = $decoded['output_text'] ?? '';
        if ($text === '' && !empty($decoded['output'][0]['content'][0]['text'])) {
            $text = $decoded['output'][0]['content'][0]['text'];
        }
        if ($text !== '') {
            $provider = 'openai-responses';
            if (preg_match('/```suggested_json\s*(\[.*?\])\s*```/s', $text, $m)) {
                $parsed = json_decode($m[1], true);
                if (is_array($parsed)) {
                    $suggestedItems = $parsed;
                }
                $text = trim(str_replace($m[0], '', $text));
            }
            $reply = $text;
        }
    }
}

if ($reply === '') {
    // Deterministic live-menu AI fallback when OPENAI_API_KEY is not configured
    if ($mode === 'admin') {
        $topList = array_map(static fn($t) => "{$t['item_name']} ({$t['qty_sold']} sold)", $salesSummary['top_items']);
        $unavail = count($salesSummary['unavailable_items']) > 0 ? implode(', ', $salesSummary['unavailable_items']) : 'None';
        $reply = sprintf(
            "Cafe Summary: %d active orders, Total Revenue ₹%.0f. Top items: %s. Unavailable items: %s.",
            $salesSummary['total_orders'],
            $salesSummary['total_revenue'],
            $topList ? implode(', ', $topList) : 'No orders yet',
            $unavail
        );
    } else {
        $budget = null;
        if (preg_match('/(?:under|andar|below|within|rs|₹)\s*(\d+)/i', $userMessage, $m)) {
            $budget = (float)$m[1];
        }
        $lower = strtolower($userMessage);
        $wantsCoffee = (bool)preg_match('/coffee|cappuccino|latte|espresso|mocha|americano/i', $lower);
        $wantsTea = (bool)preg_match('/chai|tea|matcha/i', $lower);
        $matched = array_values(array_filter($availableMenu, static function (array $item) use ($lower, $budget, $wantsCoffee, $wantsTea): bool {
            if ($budget !== null && $item['price'] > $budget) {
                return false;
            }
            if ($wantsCoffee && !$wantsTea) {
                return ($item['category'] === 'Coffee' || stripos($item['name'], 'coffee') !== false || stripos($item['name'], 'latte') !== false)
                    && $item['category'] !== 'Tea';
            }
            if ($wantsTea && !$wantsCoffee) {
                return $item['category'] === 'Tea' || stripos($item['name'], 'chai') !== false || stripos($item['name'], 'tea') !== false;
            }
            if (strpos($lower, 'snack') !== false || strpos($lower, 'food') !== false) {
                return stripos($item['category'], 'snack') !== false || stripos($item['category'], 'burger') !== false;
            }
            if (strpos($lower, 'sweet') !== false || strpos($lower, 'dessert') !== false) {
                return stripos($item['category'], 'dessert') !== false;
            }
            return true;
        }));
        if (empty($matched)) {
            $matched = array_slice($availableMenu, 0, 3);
        }
        $picks = array_slice($matched, 0, 3);
        $lines = [];
        foreach ($picks as $item) {
            $lines[] = "• {$item['name']} (₹" . number_format($item['price'], 0) . ") — {$item['category']}";
            $suggestedItems[] = [
                'menu_item_id' => $item['id'],
                'name' => $item['name'],
                'price' => $item['price'],
                'quantity' => 1,
            ];
        }
        $reply = "Live Menu Recommendations:\n" . implode("\n", $lines) . "\n\nAap inhe direct cart mein add kar sakte ho!";
    }
}

$logStmt = $pdo->prepare('INSERT INTO ai_chat_logs (mode, user_message, assistant_reply, provider) VALUES (:mode, :msg, :reply, :provider)');
$logStmt->execute([
    ':mode' => $mode,
    ':msg' => $userMessage,
    ':reply' => $reply,
    ':provider' => $provider,
]);

json_response(true, 'AI response generated', [
    'reply' => $reply,
    'suggested_items' => $suggestedItems,
    'provider' => $provider,
]);
