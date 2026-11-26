<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$orderId = (int)($input['order_id'] ?? 0);
if ($orderId <= 0) {
    json_response(false, 'Valid order_id required', null, 400);
}

$pdo = get_pdo();
$stmt = $pdo->prepare('SELECT id, total_amount, customer_name FROM orders WHERE id = :id LIMIT 1');
$stmt->execute([':id' => $orderId]);
$order = $stmt->fetch();
if (!$order) {
    json_response(false, 'Order not found', null, 404);
}

$txnRef = 'TXN_' . strtoupper(bin2hex(random_bytes(5)));
$ins = $pdo->prepare('INSERT INTO payments (order_id, txn_ref, amount, status) VALUES (:order_id, :txn_ref, :amount, "created")');
$ins->execute([
    ':order_id' => $orderId,
    ':txn_ref' => $txnRef,
    ':amount' => (float)$order['total_amount'],
]);

$scheme = (!empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off') ? 'https' : 'http';
$host = $_SERVER['HTTP_HOST'] ?? '127.0.0.1';
$checkoutUrl = sprintf('%s://%s/payment/checkout.html?txn=%s&order_id=%d&amount=%.2f', $scheme, $host, urlencode($txnRef), $orderId, (float)$order['total_amount']);

json_response(true, 'Payment session created', [
    'order_id' => $orderId,
    'txn_ref' => $txnRef,
    'amount' => (float)$order['total_amount'],
    'checkout_url' => $checkoutUrl,
], 201);
