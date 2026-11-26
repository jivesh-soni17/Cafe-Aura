<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$pdo = get_pdo();
require_admin($pdo);

$input = get_json_input();
$id = (int)($input['id'] ?? 0);
if ($id <= 0) {
    json_response(false, 'Valid menu item id is required', null, 400);
}

$existingStmt = $pdo->prepare('SELECT id, name, price, category, description, image_url, is_available FROM menu_items WHERE id = :id');
$existingStmt->execute([':id' => $id]);
$existing = $existingStmt->fetch();
if (!$existing) {
    json_response(false, 'Menu item not found', null, 404);
}

$name = array_key_exists('name', $input) ? trim((string)$input['name']) : $existing['name'];
$price = array_key_exists('price', $input) ? (float)$input['price'] : (float)$existing['price'];
$category = array_key_exists('category', $input) ? trim((string)$input['category']) : $existing['category'];
$description = array_key_exists('description', $input) ? trim((string)$input['description']) : ($existing['description'] ?? '');
$imageUrl = array_key_exists('image_url', $input) ? trim((string)$input['image_url']) : ($existing['image_url'] ?? '');
$isAvailable = array_key_exists('is_available', $input) ? ((bool)$input['is_available'] ? 1 : 0) : (int)$existing['is_available'];

if ($name === '' || $price < 0) {
    json_response(false, 'Valid name and non-negative price are required', null, 400);
}

$stmt = $pdo->prepare(
    'UPDATE menu_items
     SET name = :name, price = :price, category = :category, description = :description, image_url = :image_url, is_available = :is_available
     WHERE id = :id'
);
$stmt->execute([
    ':id' => $id,
    ':name' => $name,
    ':price' => $price,
    ':category' => $category ?: 'Coffee',
    ':description' => $description,
    ':image_url' => $imageUrl,
    ':is_available' => $isAvailable,
]);

$existingStmt->execute([':id' => $id]);
json_response(true, 'Menu item updated', format_menu_item($existingStmt->fetch()));
