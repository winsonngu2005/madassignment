<?php
ini_set('display_errors','0');
header('Content-Type: application/json');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
$requestId=bin2hex(random_bytes(8));
header("X-Request-ID: $requestId");
class Problem extends Exception {}
function check($ok,$message='Invalid input',$code=422) {
    if(!$ok) throw new Problem($message,$code);
}
function field($key,$max=500,$required=true) {
    global $input;
    $s=$input[$key]??'';
    check(is_string($s) && mb_strlen($s)<=$max && (!$required || trim($s)!==''),"Check $key (maximum $max characters)");
    return trim($s);
}
function permit(...$roles) {
    global $actor;
    check(in_array($actor['role'],$roles,true),'Permission denied',403);
}
function route() {
    global $actor,$input,$path,$method,$db;
    $path=parse_url($_SERVER['REQUEST_URI'],PHP_URL_PATH);
    check(str_starts_with($path,'/api/v1/'),'Unknown endpoint',404);
    $path=substr($path,7);
    $method=$_SERVER['REQUEST_METHOD'];
    $input=$_POST;
    if($method!=='GET' && str_starts_with($_SERVER['CONTENT_TYPE']??'','application/json')){
        $input=json_decode(file_get_contents('php://input'),true);
        check(is_array($input),'Invalid JSON');
    }
    if($path==='/health') return ['ready'=>count(rows('SELECT id FROM categories'))===8];
    $browser=isset($_COOKIE['hanns']) || $path==='/admin/login';
    if($browser && $method!=='GET') check(($_SERVER['HTTP_X_MYHANNS']??'')==='dashboard','Missing dashboard header',403);
    if($method==='POST' && in_array($path,['/admin/login','/auth/login','/auth/register'])) return signIn($path);
    $token=preg_match('/^Bearer ([a-f0-9]{64})$/',$_SERVER['HTTP_AUTHORIZATION']??'',$m)?$m[1]:($_COOKIE['hanns']??'');
    $digest=hash('sha256',$token);
    $user=one('SELECT u.* FROM users u JOIN sessions s ON u.id=s.user_id WHERE digest=? AND expires>NOW() AND archived=0',$digest);
    check($user,'Sign in again',401);
    $actor=profile($user);
    if($path==='/auth/logout' && $method==='POST'){
        query('DELETE FROM sessions WHERE digest=?',$digest);
        if($browser) cookieSession('',1);
        return null;
    }
    if($path==='/changes' && $method==='GET') return one('SELECT revision FROM change_signal WHERE id=1')['revision'];
    if($path==='/me' && $method==='GET') return $actor;
    if($path==='/catalogue') return ['categories'=>rows('SELECT * FROM categories'),'zones'=>['A','B'],'professions'=>JOBS];
    if($path==='/admin/categories') return rows('SELECT * FROM categories');
    if(str_starts_with($path,'/admin/')) permit('admin','staff');
    if($method!=='GET') $db->beginTransaction();
    if($path==='/push-device' && $method==='PUT') return registerPushDevice($digest);
    if(preg_match('~^/admin/(staff|residents)(?:/(\d+)(/duty)?)?$~',$path,$m) || $path==='/me')
        return directoryRoute($m,$digest);
    if(preg_match('~^/(?:admin/)?(?:tickets|requests|counts|media)(?:/|$)~',$path)) return ticketRoute();
    return communityRoute();
}
try {
    foreach(['db','users','tickets','workflow','community','push'] as $module) require __DIR__."/../src/$module.php";
    $result=route();
    $response=encode(['success'=>true,'message'=>'OK','data'=>$result]);
    if($db->inTransaction()){
        signalChange();
        $db->commit();
    }
    echo $response;
} catch(Throwable $e) {
    if(isset($db) && $db->inTransaction()) $db->rollBack();
    $known=$e instanceof Problem;
    $duplicate=$e instanceof PDOException && ($e->errorInfo[1]??0)===1062;
    $code=$known?$e->getCode():($duplicate?409:503);
    if(!$known) error_log("$requestId ".get_class($e)." ".$e->getCode()." ".$e->getFile().":".$e->getLine());
    http_response_code($code);
    echo json_encode(['success'=>false,'code'=>$code,'request_id'=>$requestId,'message'=>$known?$e->getMessage():($duplicate?'Already registered or submitted':'Service unavailable')]);
}
