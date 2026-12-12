<?php
require __DIR__.'/../src/db.php';
switch($argv[1]??'') {
case 'migrate':
    foreach(glob(__DIR__.'/../migrations/*.sql') as $file) $db->exec(file_get_contents($file));
    break;
case 'admin':
    $pw=getenv('INITIAL_PASSWORD');
    if(strlen($pw)<10 || !filter_var($argv[2]??'',FILTER_VALIDATE_EMAIL)) exit("Provide email and INITIAL_PASSWORD (10+ characters)\n");
    query("INSERT INTO users(role,name,email,password_hash,zones,professions) VALUES('admin',?,?,?,'[]','[]')",$argv[3]??'Admin',$argv[2],password_hash($pw,PASSWORD_DEFAULT));
    break;
case 'reset-password':
    $pw=getenv('INITIAL_PASSWORD');
    if(strlen($pw)<10 || strlen($pw)>72) exit("Provide INITIAL_PASSWORD (10-72 bytes)\n");
    $db->beginTransaction();
    $u=one('SELECT id FROM users WHERE email=? FOR UPDATE',$argv[2]??'');
    if(!$u) exit("Account not found\n");
    query('UPDATE users SET password_hash=? WHERE id=?',password_hash($pw,PASSWORD_DEFAULT),$u['id']);
    query('DELETE FROM sessions WHERE user_id=?',$u['id']);
    $db->commit();
    break;
case 'jobs':
    require __DIR__.'/../src/workflow.php';
    require __DIR__.'/../src/tickets.php';
    foreach(rows("SELECT id FROM tickets WHERE review_due<=NOW() AND removed=0") as $row) {
        $db->beginTransaction();
        $t=loadTicket($row['id'],true);
        if($t && $t['acceptance_status']==='awaiting_acceptance' && strtotime($t['acceptance_due_at'])<=time()){
            confirmRepair($t);
            saveTicket($t,'completed','Repair automatically confirmed');
            signalChange();
        }
        $db->commit();
    }
    query("DELETE FROM sessions WHERE expires<NOW()");
    query("DELETE FROM attempts WHERE created<NOW()-INTERVAL 15 MINUTE");
    break;
default: exit("Use migrate, admin EMAIL NAME or jobs\n");
}
