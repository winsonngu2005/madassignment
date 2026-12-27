<?php
use Google\Auth\ApplicationDefaultCredentials;

if(PHP_SAPI!=='cli') exit(1);
$project=getenv('FCM_PROJECT_ID');
if(!$project || !preg_match('/^[a-z0-9-]+$/D',$project)){
    fwrite(STDERR,"Set FCM_PROJECT_ID before running push delivery.\n");
    exit(1);
}
require __DIR__.'/../vendor/autoload.php';
require __DIR__.'/../src/db.php';

if((int)one("SELECT GET_LOCK('myhanns_push_delivery',0) AS acquired")['acquired']!==1) exit(0);

$pending=rows('SELECT d.fid,d.session_digest,i.id,i.ticket_id,s.user_id
    FROM push_devices d JOIN sessions s ON s.digest=d.session_digest
    JOIN users u ON u.id=s.user_id
    JOIN inbox i ON i.id=(
        SELECT MIN(n.id) FROM inbox n
        WHERE n.user_id=u.id AND n.id>d.last_inbox_id AND n.seen=0
          AND n.created_at>=NOW()-INTERVAL 1 DAY
    )
    WHERE u.archived=0 AND u.alerts=1 AND s.expires>NOW()
      AND (d.retry_after IS NULL OR d.retry_after<=NOW())
    ORDER BY i.id LIMIT 50');
if(!$pending) exit(0);

$credentials=ApplicationDefaultCredentials::getCredentials(['https://www.googleapis.com/auth/firebase.messaging']);
$token=$credentials->fetchAuthToken()['access_token']??null;
if(!$token) throw new RuntimeException('No Firebase OAuth access token.');
$endpoint="https://fcm.googleapis.com/v1/projects/$project/messages:send";
foreach($pending as $notice){
    $data=['user_id'=>(string)$notice['user_id']];
    if($notice['ticket_id']!==null) $data['ticket_id']=(string)$notice['ticket_id'];
    $payload=['message'=>[
        'fid'=>$notice['fid'],
        'notification'=>['title'=>'MyHanns','body'=>'You have a new update. Open MyHanns to view it.'],
        'data'=>$data
    ]];
    $request=curl_init($endpoint);
    curl_setopt_array($request,[
        CURLOPT_POST=>true,CURLOPT_RETURNTRANSFER=>true,
        CURLOPT_CONNECTTIMEOUT=>5,CURLOPT_TIMEOUT=>12,
        CURLOPT_HTTPHEADER=>["Authorization: Bearer $token",'Content-Type: application/json'],
        CURLOPT_POSTFIELDS=>encode($payload),
    ]);
    $body=curl_exec($request);
    $status=curl_getinfo($request,CURLINFO_RESPONSE_CODE);
    if($status===200){
        query('UPDATE push_devices SET last_inbox_id=?,retry_after=NULL WHERE fid=? AND session_digest=?',
            $notice['id'],$notice['fid'],$notice['session_digest']);
    } else {
        $details=is_string($body)?(json_decode($body,true)['error']['details']??[]):[];
        if(in_array('UNREGISTERED',array_column($details,'errorCode'),true)){
            query('DELETE FROM push_devices WHERE fid=? AND session_digest=?',$notice['fid'],$notice['session_digest']);
        } else {
            query('UPDATE push_devices SET retry_after=NOW()+INTERVAL 5 MINUTE WHERE fid=? AND session_digest=?',
                $notice['fid'],$notice['session_digest']);
            fwrite(STDERR,"Firebase delivery failed (HTTP $status).\n");
            if($status===401 || $status===403) exit(1);
        }
    }
}
