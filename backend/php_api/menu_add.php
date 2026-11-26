<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$pdo = get_pdo();
require_admin($pdo);

$input = get_json_input();
$name = trim((string)($input['name'] ?? ''));
$price = isset($input['price']) ? (float)$input['price'] : -1;
$category = trim((string)($input['category'] ?? 'Coffee'));
$description = trim((string)($input['description'] ?? ''));
$imageUrl = trim((string)($input['image_url'] ?? ''));
$isAvailable = array_key_exists('is_available', $input) ? ((bool)$input['is_available'] ? 1 : 0) : 1;

if ($name === '' || $price < 0) {
    json_response(false, 'Valid name and non-negative price are required', null, 400);
}

$stmt = $pdo->prepare(
    'INSERT INTO menu_items (name, price, category, description, image_url, is_available)
     VALUES (:name, :price, :category, :description, :image_url, :is_available)'
);
$stmt->execute([
    ':name' => $name,
    ':price' => $price,
    ':category' => $category ?: 'Coffee',
    ':description' => $description,
    ':image_url' => $imageUrl,
    ':is_available' => $isAvailable,
]);

$id = (int)$pdo->lastInsertId();
$fetch = $pdo->prepare('SELECT id, name, price, category, description, image_url, is_available FROM menu_items WHERE id = :id');
$fetch->execute([':id' => $id]);

json_response(true, 'Menu item added', format_menu_item($fetch->fetch()), 201);
