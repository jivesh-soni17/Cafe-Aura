<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$customerName = trim((string)($input['customer_name'] ?? 'Walk-in Guest'));
$customerPhone = trim((string)($input['customer_phone'] ?? ''));
$deliveryAddress = trim((string)($input['delivery_address'] ?? 'Counter Pickup'));
$notes = trim((string)($input['notes'] ?? ''));
$itemsInput = $input['items'] ?? [];

if (!is_array($itemsInput) || count($itemsInput) === 0) {
    json_response(false, 'Order must contain at least one item', null, 400);
}

$pdo = get_pdo();
$pdo->beginTransaction();

try {
    $resolvedItems = [];
    $totalAmount = 0.0;
    $maxPrepMins = 8;
    $menuStmt = $pdo->prepare('SELECT id, name, price, prep_time_mins, is_available FROM menu_items WHERE id = :id LIMIT 1');

    foreach ($itemsInput as $entry) {
        $menuId = (int)($entry['menu_item_id'] ?? 0);
        $qty = max(1, (int)($entry['quantity'] ?? 1));
        $menuStmt->execute([':id' => $menuId]);
        $menuRow = $menuStmt->fetch();

        if (!$menuRow || ((int)$menuRow['is_available']) !== 1) {
            throw new RuntimeException("Item #$menuId is unavailable or does not exist");
        }

        $unitPrice = (float)$menuRow['price'];
        $lineTotal = round($unitPrice * $qty, 2);
        $totalAmount += $lineTotal;
        $maxPrepMins = max($maxPrepMins, (int)($menuRow['prep_time_mins'] ?? 10));
        $resolvedItems[] = [
            'menu_item_id' => (int)$menuRow['id'],
            'name' => $menuRow['name'],
            'quantity' => $qty,
            'unit_price' => $unitPrice,
            'line_total' => $lineTotal,
        ];
    }

    $etaMinutes = $maxPrepMins + (stripos($deliveryAddress, 'pickup') !== false ? 2 : 8);

    $orderStmt = $pdo->prepare(
        'INSERT INTO orders (customer_name, customer_phone, delivery_address, total_amount, status, payment_status, eta_minutes, notes)
         VALUES (:name, :phone, :addr, :total, "Pending", "Pending", :eta, :notes)'
    );
    $orderStmt->execute([
        ':name' => $customerName ?: 'Walk-in Guest',
        ':phone' => $customerPhone,
        ':addr' => $deliveryAddress ?: 'Counter Pickup',
        ':total' => round($totalAmount, 2),
        ':eta' => $etaMinutes,
        ':notes' => $notes,
    ]);
    $orderId = (int)$pdo->lastInsertId();

    $lineStmt = $pdo->prepare(
        'INSERT INTO order_items (order_id, menu_item_id, item_name, quantity, unit_price, line_total)
         VALUES (:order_id, :menu_item_id, :item_name, :quantity, :unit_price, :line_total)'
    );
    foreach ($resolvedItems as $line) {
        $lineStmt->execute([
            ':order_id' => $orderId,
            ':menu_item_id' => $line['menu_item_id'],
            ':item_name' => $line['name'],
            ':quantity' => $line['quantity'],
            ':unit_price' => $line['unit_price'],
            ':line_total' => $line['line_total'],
        ]);
    }

    $pdo->commit();

    $createdStmt = $pdo->prepare('SELECT id, customer_name, customer_phone, delivery_address, total_amount, status, payment_status, payment_method, payment_txn_id, eta_minutes, notes, created_at, updated_at FROM orders WHERE id = :id');
    $createdStmt->execute([':id' => $orderId]);
    $order = $createdStmt->fetch();

    json_response(true, 'Order placed successfully', [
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
        'items' => $resolvedItems,
    ], 201);
} catch (Throwable $e) {
    $pdo->rollBack();
    json_response(false, $e->getMessage(), null, 400);
}
