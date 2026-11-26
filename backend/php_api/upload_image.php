<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$pdo = get_pdo();
require_admin($pdo);

$uploadDir = dirname(__DIR__, 2) . '/uploads/menu';
if (!is_dir($uploadDir)) {
    mkdir($uploadDir, 0755, true);
}

$allowedExt = ['jpg', 'jpeg', 'png', 'webp', 'gif'];

if (!empty($_FILES['image']['tmp_name'])) {
    $origName = $_FILES['image']['name'] ?? 'photo.jpg';
    $ext = strtolower(pathinfo($origName, PATHINFO_EXTENSION));
    if (!in_array($ext, $allowedExt, true)) {
        json_response(false, 'Unsupported image format', null, 400);
    }
    if ((int)$_FILES['image']['size'] > 5 * 1024 * 1024) {
        json_response(false, 'Image exceeds 5MB limit', null, 400);
    }
    $filename = 'item_' . bin2hex(random_bytes(6)) . '.' . $ext;
    move_uploaded_file($_FILES['image']['tmp_name'], $uploadDir . '/' . $filename);
    json_response(true, 'Image uploaded', ['image_url' => '/uploads/menu/' . $filename], 201);
}

$input = get_json_input();
$origName = (string)($input['filename'] ?? 'photo.jpg');
$dataB64 = (string)($input['data_base64'] ?? '');

if ($dataB64 === '') {
    json_response(false, 'Image data is required', null, 400);
}

if (preg_match('/^data:image\/([a-zA-Z0-9+]+);base64,(.+)$/', $dataB64, $m)) {
    $ext = strtolower($m[1] === 'jpeg' ? 'jpg' : $m[1]);
    $raw = base64_decode($m[2], true);
} else {
    $ext = strtolower(pathinfo($origName, PATHINFO_EXTENSION) ?: 'jpg');
    $raw = base64_decode($dataB64, true);
}

if ($raw === false || strlen($raw) === 0 || strlen($raw) > 5 * 1024 * 1024) {
    json_response(false, 'Invalid image payload or exceeds 5MB limit', null, 400);
}
if (!in_array($ext, $allowedExt, true)) {
    json_response(false, 'Unsupported image format', null, 400);
}

$filename = 'item_' . bin2hex(random_bytes(6)) . '.' . $ext;
file_put_contents($uploadDir . '/' . $filename, $raw);

json_response(true, 'Image uploaded', ['image_url' => '/uploads/menu/' . $filename], 201);
