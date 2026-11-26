<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$orderId = (int)($input['order_id'] ?? 0);
$rating = (int)($input['rating'] ?? 0);
$review = trim((string)($input['review'] ?? ''));

if ($orderId <= 0 || $rating < 1 || $rating > 5) {
    json_response(false, 'Valid order_id and rating (1-5) required', null, 400);
}

$pdo = get_pdo();
$stmt = $pdo->prepare('UPDATE orders SET customer_rating = :rating, customer_review = :review WHERE id = :id');
$stmt->execute([':rating' => $rating, ':review' => $review, ':id' => $orderId]);

json_response(true, 'Thank you for rating your order!', [
    'order_id' => $orderId,
    'customer_rating' => $rating,
    'customer_review' => $review,
]);
