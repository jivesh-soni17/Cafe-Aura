<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$orderId = (int)($input['order_id'] ?? 0);
$reason = trim((string)($input['reason'] ?? 'Cancelled by customer'));

if ($orderId <= 0) {
    json_response(false, 'Valid order_id is required', null, 400);
}

$pdo = get_pdo();
$stmt = $pdo->prepare('SELECT * FROM orders WHERE id = :id LIMIT 1');
$stmt->execute([':id' => $orderId]);
$order = $stmt->fetch();

if (!$order) {
    json_response(false, 'Order not found', null, 404);
}

$nonCancellable = ['Out for Delivery', 'Completed', 'Cancelled'];
if (in_array($order['status'], $nonCancellable, true)) {
    json_response(false, "Order cannot be cancelled once {$order['status']}", null, 400);
}

$newPayStatus = ($order['payment_status'] === 'Paid') ? 'Refunded' : $order['payment_status'];
$upd = $pdo->prepare(
    'UPDATE orders SET status = "Cancelled", eta_minutes = 0, payment_status = :ps, cancel_reason = :reason WHERE id = :id'
);
$upd->execute([
    ':ps' => $newPayStatus,
    ':reason' => $reason ?: 'Cancelled by customer',
    ':id' => $orderId,
]);

$stmt->execute([':id' => $orderId]);
$updated = $stmt->fetch();

json_response(true, 'Order cancelled successfully', [
    'id' => (int)$updated['id'],
    'customer_name' => $updated['customer_name'],
    'customer_phone' => $updated['customer_phone'] ?? '',
    'delivery_address' => $updated['delivery_address'] ?? 'Counter Pickup',
    'total_amount' => (float)$updated['total_amount'],
    'status' => $updated['status'],
    'payment_status' => $updated['payment_status'],
    'payment_method' => $updated['payment_method'] ?? '',
    'payment_txn_id' => $updated['payment_txn_id'] ?? '',
    'eta_minutes' => 0,
    'customer_rating' => $updated['customer_rating'] !== null ? (int)$updated['customer_rating'] : null,
    'customer_review' => $updated['customer_review'] ?? '',
    'cancel_reason' => $updated['cancel_reason'] ?? '',
    'notes' => $updated['notes'] ?? '',
    'created_at' => $updated['created_at'],
    'updated_at' => $updated['updated_at'] ?? $updated['created_at'],
    'items' => [],
]);
