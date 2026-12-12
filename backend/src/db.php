<?php
date_default_timezone_set('UTC');
$db = new PDO(getenv('DB_DSN') ?: 'mysql:host=127.0.0.1;dbname=myhanns;charset=utf8mb4',
    getenv('DB_USER') ?: 'myhanns', getenv('DB_PASSWORD') ?: '', [
    PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
    PDO::ATTR_EMULATE_PREPARES => false
]);
$db->exec("SET time_zone = '+00:00'");
function query($sql,...$args) {
    global $db;
    $stmt=$db->prepare($sql);
    $stmt->execute($args);
    return $stmt;
}
function rows($sql,...$args) { return query($sql,...$args)->fetchAll(); }
function one($sql,...$args) { return query($sql,...$args)->fetch() ?: null; }
function inserted() { global $db; return (int)$db->lastInsertId(); }
function encode($value) { return json_encode($value,JSON_THROW_ON_ERROR|JSON_UNESCAPED_UNICODE); }
function stamp($time=null) { return gmdate('Y-m-d\TH:i:s\Z',$time ?? time()); }
function notify($id,$text,$ticket=null) {
    query('INSERT INTO inbox(user_id,message,ticket_id) SELECT id,?,? FROM users WHERE id=? AND alerts=1 AND archived=0',$text,$ticket,$id);
}

// Publish only an opaque invalidation signal. Clients still read through role-scoped endpoints.
function signalChange(){
    query('UPDATE change_signal SET revision=? WHERE id=1',bin2hex(random_bytes(16)));
}
