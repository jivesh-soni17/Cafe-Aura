<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$pdo = get_pdo();
require_admin($pdo);

$input = get_json_input();
$id = (int)($input['id'] ?? 0);
$hardDelete = !empty($input['hard_delete']);

if ($id <= 0) {
    json_response(false, 'Valid menu item id is required', null, 400);
}

if ($hardDelete) {
    try {
        $stmt = $pdo->prepare('DELETE FROM menu_items WHERE id = :id');
        $stmt->execute([':id' => $id]);
        if ($stmt->rowCount() === 0) {
            json_response(false, 'Menu item not found', null, 404);
        }
        json_response(true, 'Menu item permanently deleted', ['id' => $id, 'deleted' => true]);
    } catch (PDOException $e) {
        // Fallback to soft-disable if referenced by historical orders
        $fallback = $pdo->prepare('UPDATE menu_items SET is_available = 0 WHERE id = :id');
        $fallback->execute([':id' => $id]);
        json_response(true, 'Item has order history, marked unavailable instead', ['id' => $id, 'is_available' => false, 'deleted' => false]);
    }
}

$stmt = $pdo->prepare('UPDATE menu_items SET is_available = 0 WHERE id = :id');
$stmt->execute([':id' => $id]);
json_response(true, 'Menu item marked unavailable', ['id' => $id, 'is_available' => false, 'deleted' => false]);
