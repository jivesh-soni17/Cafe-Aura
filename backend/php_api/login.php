<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$username = trim((string)($input['username'] ?? ''));
$password = (string)($input['password'] ?? '');

if ($username === '' || $password === '') {
    json_response(false, 'Username and password are required', null, 400);
}

$pdo = get_pdo();
$stmt = $pdo->prepare('SELECT id, username, password_hash, role FROM admin_users WHERE username = :username LIMIT 1');
$stmt->execute([':username' => $username]);
$user = $stmt->fetch();

if (!$user || !password_verify($password, $user['password_hash'])) {
    json_response(false, 'Invalid username or password', null, 401);
}

$token = bin2hex(random_bytes(32));
$update = $pdo->prepare('UPDATE admin_users SET api_token = :token WHERE id = :id');
$update->execute([':token' => $token, ':id' => $user['id']]);

json_response(true, 'Login successful', [
    'token' => $token,
    'username' => $user['username'],
    'role' => $user['role'],
]);
