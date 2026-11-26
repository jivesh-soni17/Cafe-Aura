<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'GET') {
    json_response(false, 'Method not allowed', null, 405);
}

$orderId = (int)($_GET['id'] ?? 0);
if ($orderId <= 0) {
    json_response(false, 'Valid order id required', null, 400);
}

$pdo = get_pdo();
$stmt = $pdo->prepare('SELECT id, customer_name, customer_phone, delivery_address, total_amount, status, payment_status, payment_method, payment_txn_id, eta_minutes, customer_rating, customer_review, notes, created_at, updated_at FROM orders WHERE id = :id LIMIT 1');
$stmt->execute([':id' => $orderId]);
$order = $stmt->fetch();
if (!$order) {
    json_response(false, 'Order not found', null, 404);
}

$itemsStmt = $pdo->prepare('SELECT menu_item_id, item_name AS name, quantity, unit_price, line_total FROM order_items WHERE order_id = :order_id');
$itemsStmt->execute([':order_id' => $orderId]);
$items = array_map(static fn(array $row): array => [
    'menu_item_id' => (int)$row['menu_item_id'],
    'name' => $row['name'],
    'quantity' => (int)$row['quantity'],
    'unit_price' => (float)$row['unit_price'],
    'line_total' => (float)$row['line_total'],
], $itemsStmt->fetchAll());

json_response(true, 'Order detail fetched', [
    'id' => (int)$order['id'],
    'customer_name' => $order['customer_name'],
    'customer_phone' => $order['customer_phone'] ?? '',
    'delivery_address' => $order['delivery_address'] ?? 'Counter Pickup',
    'total_amount' => (float)$order['total_amount'],
    'status' => $order['status'],
    'payment_status' => $order['payment_status'] ?? 'Unpaid',
    'payment_method' => $order['payment_method'] ?? '',
    'payment_txn_id' => $order['payment_txn_id'] ?? '',
    'eta_minutes' => (int)($order['eta_minutes'] ?? 15),
    'customer_rating' => $order['customer_rating'] !== null ? (int)$order['customer_rating'] : null,
    'customer_review' => $order['customer_review'] ?? '',
    'notes' => $order['notes'] ?? '',
    'created_at' => $order['created_at'],
    'updated_at' => $order['updated_at'] ?? $order['created_at'],
    'items' => $items,
]);
