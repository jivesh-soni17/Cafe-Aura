<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$pdo = get_pdo();
require_admin($pdo);

$input = get_json_input();
$id = (int)($input['id'] ?? 0);
$status = trim((string)($input['status'] ?? ''));
$allowed = ['Pending', 'Confirmed', 'Preparing', 'Out for Delivery', 'Completed', 'Cancelled'];

if ($id <= 0 || !in_array($status, $allowed, true)) {
    json_response(false, 'Valid order id and status required', null, 400);
}

$eta = match ($status) {
    'Pending' => 15,
    'Confirmed' => 12,
    'Preparing' => 8,
    'Out for Delivery' => 4,
    default => 0,
};

$stmt = $pdo->prepare('UPDATE orders SET status = :status, eta_minutes = :eta WHERE id = :id');
$stmt->execute([':status' => $status, ':eta' => $eta, ':id' => $id]);

$fetch = $pdo->prepare('SELECT id, customer_name, customer_phone, delivery_address, total_amount, status, payment_status, payment_method, payment_txn_id, eta_minutes, notes, created_at, updated_at FROM orders WHERE id = :id');
$fetch->execute([':id' => $id]);
$order = $fetch->fetch();
if (!$order) {
    json_response(false, 'Order not found', null, 404);
}

json_response(true, 'Order status updated', [
    'id' => (int)$order['id'],
    'customer_name' => $order['customer_name'],
    'customer_phone' => $order['customer_phone'] ?? '',
    'delivery_address' => $order['delivery_address'] ?? 'Counter Pickup',
    'total_amount' => (float)$order['total_amount'],
    'status' => $order['status'],
    'payment_status' => $order['payment_status'] ?? 'Pending',
    'payment_method' => $order['payment_method'] ?? '',
    'payment_txn_id' => $order['payment_txn_id'] ?? '',
    'eta_minutes' => (int)$order['eta_minutes'],
    'notes' => $order['notes'] ?? '',
    'created_at' => $order['created_at'],
    'updated_at' => $order['updated_at'] ?? $order['created_at'],
    'items' => [],
]);
