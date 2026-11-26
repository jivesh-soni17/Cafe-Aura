<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$txnRef = trim((string)($input['txn_ref'] ?? ''));
$method = trim((string)($input['method'] ?? 'UPI'));
$outcome = strtolower(trim((string)($input['outcome'] ?? 'success')));

if ($txnRef === '') {
    json_response(false, 'txn_ref required', null, 400);
}

$pdo = get_pdo();
$stmt = $pdo->prepare('SELECT id, order_id, amount FROM payments WHERE txn_ref = :txn LIMIT 1');
$stmt->execute([':txn' => $txnRef]);
$payment = $stmt->fetch();
if (!$payment) {
    json_response(false, 'Payment session not found', null, 404);
}

$orderId = (int)$payment['order_id'];
if ($outcome === 'failed') {
    $pdo->prepare('UPDATE payments SET status = "failed", method = :m WHERE id = :id')
        ->execute([':m' => $method, ':id' => $payment['id']]);
    $pdo->prepare('UPDATE orders SET payment_status = "Failed", payment_method = :m WHERE id = :oid')
        ->execute([':m' => $method, ':oid' => $orderId]);
    json_response(false, 'Payment failed', ['order_id' => $orderId, 'payment_status' => 'Failed'], 402);
}

$gatewayTxnId = 'GW_' . strtoupper(bin2hex(random_bytes(5)));
$payStatus = strcasecmp($method, 'COD') === 0 ? 'COD' : 'Paid';

$pdo->prepare('UPDATE payments SET status = "paid", method = :m, gateway_txn_id = :gw WHERE id = :id')
    ->execute([':m' => $method, ':gw' => $gatewayTxnId, ':id' => $payment['id']]);

$pdo->prepare('UPDATE orders SET status = "Confirmed", eta_minutes = 12, payment_status = :ps, payment_method = :m, payment_txn_id = :gw WHERE id = :oid')
    ->execute([':ps' => $payStatus, ':m' => $method, ':gw' => $gatewayTxnId, ':oid' => $orderId]);

json_response(true, 'Payment verified & order confirmed', [
    'order_id' => $orderId,
    'txn_ref' => $txnRef,
    'gateway_txn_id' => $gatewayTxnId,
    'payment_status' => $payStatus,
    'payment_method' => $method,
    'status' => 'Confirmed',
]);
