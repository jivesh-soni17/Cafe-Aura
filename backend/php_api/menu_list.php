<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
    json_response(false, 'Method not allowed', null, 405);
}

$includeUnavailable = isset($_GET['include_unavailable']) && $_GET['include_unavailable'] === '1';
$category = trim((string)($_GET['category'] ?? ''));

$pdo = get_pdo();
$sql = 'SELECT id, name, price, original_price, category, description, image_url, is_veg, rating, prep_time_mins, tag, is_available FROM menu_items WHERE 1=1';
$params = [];

if (!$includeUnavailable) {
    $sql .= ' AND is_available = 1';
}
if ($category !== '' && strcasecmp($category, 'All') !== 0) {
    $sql .= ' AND category = :category';
    $params[':category'] = $category;
}
$sql .= ' ORDER BY id ASC';

$stmt = $pdo->prepare($sql);
$stmt->execute($params);
$items = array_map(static function (array $row): array {
    return [
        'id' => (int)$row['id'],
        'name' => $row['name'],
        'price' => (float)$row['price'],
        'original_price' => $row['original_price'] !== null ? (float)$row['original_price'] : null,
        'category' => $row['category'],
        'description' => $row['description'] ?? '',
        'image_url' => $row['image_url'] ?? '',
        'is_veg' => ((int)($row['is_veg'] ?? 1)) === 1,
        'rating' => (float)($row['rating'] ?? 4.6),
        'prep_time_mins' => (int)($row['prep_time_mins'] ?? 10),
        'tag' => $row['tag'] ?? '',
        'is_available' => ((int)$row['is_available']) === 1,
    ];
}, $stmt->fetchAll());

json_response(true, 'Menu fetched successfully', $items);
