<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$pdo = get_pdo();
require_admin($pdo);

$input = get_json_input();
$name = trim((string)($input['name'] ?? ''));
$iconName = trim((string)($input['icon_name'] ?? 'cup.and.saucer.fill'));

if ($name === '') {
    json_response(false, 'Category name is required', null, 400);
}

$stmt = $pdo->prepare('INSERT INTO categories (name, icon_name) VALUES (:name, :icon)');
try {
    $stmt->execute([':name' => $name, ':icon' => $iconName ?: 'cup.and.saucer.fill']);
} catch (PDOException $e) {
    json_response(false, 'Category already exists', null, 409);
}

$id = (int)$pdo->lastInsertId();
json_response(true, 'Category added', [
    'id' => $id,
    'name' => $name,
    'icon_name' => $iconName ?: 'cup.and.saucer.fill',
    'sort_order' => 0,
], 201);
