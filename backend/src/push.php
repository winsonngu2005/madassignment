<?php
function registerPushDevice($digest){
    global $actor;
    permit('resident');
    check($actor['alerts'],'Notifications are disabled',403);
    $fid=field('fid',255);
    check(preg_match('/^[A-Za-z0-9_-]{16,255}$/D',$fid),'Invalid device ID');
    query('INSERT INTO push_devices(fid,session_digest,last_inbox_id)
        VALUES(?,?,(SELECT COALESCE(MAX(id),0) FROM inbox WHERE user_id=?))
        ON DUPLICATE KEY UPDATE
          last_inbox_id=IF(session_digest=VALUES(session_digest),last_inbox_id,VALUES(last_inbox_id)),
          retry_after=NULL, session_digest=VALUES(session_digest)',
        $fid,$digest,$actor['id']);
    return null;
}
