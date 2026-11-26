<?php
require_once __DIR__ . '/config.php';

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    json_response(false, 'Method not allowed', null, 405);
}

$input = get_json_input();
$action = strtolower(trim((string)($input['action'] ?? 'login')));
$email = strtolower(trim((string)($input['email'] ?? '')));
$password = (string)($input['password'] ?? '');
$name = trim((string)($input['name'] ?? ''));
$phone = trim((string)($input['phone'] ?? ''));
$firebaseUid = trim((string)($input['firebase_uid'] ?? ''));

$pdo = get_pdo();

if ($action === 'firebase_sync') {
    if ($email === '' || $firebaseUid === '') {
        json_response(false, 'Email and firebase_uid are required', null, 400);
    }
    $stmt = $pdo->prepare('SELECT id, name, email, phone, firebase_uid FROM customer_users WHERE email = :email LIMIT 1');
    $stmt->execute([':email' => $email]);
    $user = $stmt->fetch();
    $token = bin2hex(random_bytes(32));

    if (!$user) {
        $ins = $pdo->prepare(
            'INSERT INTO customer_users (name, email, phone, password_hash, firebase_uid, api_token)
             VALUES (:name, :email, :phone, :hash, :uid, :token)'
        );
        $ins->execute([
            ':name' => $name ?: explode('@', $email)[0],
            ':email' => $email,
            ':phone' => $phone,
            ':hash' => password_hash(bin2hex(random_bytes(16)), PASSWORD_BCRYPT),
            ':uid' => $firebaseUid,
            ':token' => $token,
        ]);
        $userId = (int)$pdo->lastInsertId();
        json_response(true, 'Firebase account synced', [
            'id' => $userId,
            'name' => $name ?: explode('@', $email)[0],
            'email' => $email,
            'phone' => $phone,
            'token' => $token,
            'role' => 'customer',
            'firebase_uid' => $firebaseUid,
        ]);
    }

    $upd = $pdo->prepare('UPDATE customer_users SET firebase_uid = :uid, api_token = :token WHERE id = :id');
    $upd->execute([':uid' => $firebaseUid, ':token' => $token, ':id' => $user['id']]);
    json_response(true, 'Firebase account synced', [
        'id' => (int)$user['id'],
        'name' => $user['name'],
        'email' => $user['email'],
        'phone' => $user['phone'] ?? '',
        'token' => $token,
        'role' => 'customer',
        'firebase_uid' => $firebaseUid,
    ]);
}

if ($email === '' || $password === '') {
    json_response(false, 'Email and password are required', null, 400);
}

if ($action === 'register') {
    if ($name === '') {
        json_response(false, 'Name is required for registration', null, 400);
    }
    $check = $pdo->prepare('SELECT id FROM customer_users WHERE email = :email LIMIT 1');
    $check->execute([':email' => $email]);
    if ($check->fetch()) {
        json_response(false, 'Account with this email already exists', null, 409);
    }
    $token = bin2hex(random_bytes(32));
    $ins = $pdo->prepare(
        'INSERT INTO customer_users (name, email, phone, password_hash, firebase_uid, api_token)
         VALUES (:name, :email, :phone, :hash, :uid, :token)'
    );
    $ins->execute([
        ':name' => $name,
        ':email' => $email,
        ':phone' => $phone,
        ':hash' => password_hash($password, PASSWORD_BCRYPT),
        ':uid' => $firebaseUid ?: null,
        ':token' => $token,
    ]);
    json_response(true, 'Account created successfully', [
        'id' => (int)$pdo->lastInsertId(),
        'name' => $name,
        'email' => $email,
        'phone' => $phone,
        'token' => $token,
        'role' => 'customer',
        'firebase_uid' => $firebaseUid,
    ], 201);
}

$stmt = $pdo->prepare('SELECT id, name, email, phone, password_hash, firebase_uid FROM customer_users WHERE email = :email LIMIT 1');
$stmt->execute([':email' => $email]);
$user = $stmt->fetch();
if (!$user || !password_verify($password, $user['password_hash'])) {
    json_response(false, 'Invalid email or password', null, 401);
}

$token = bin2hex(random_bytes(32));
$pdo->prepare('UPDATE customer_users SET api_token = :token WHERE id = :id')->execute([':token' => $token, ':id' => $user['id']]);

json_response(true, 'Login successful', [
    'id' => (int)$user['id'],
    'name' => $user['name'],
    'email' => $user['email'],
    'phone' => $user['phone'] ?? '',
    'token' => $token,
    'role' => 'customer',
    'firebase_uid' => $user['firebase_uid'] ?? '',
]);
