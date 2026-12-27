<?php
const JOBS=['electrician','sanitation','maintenance','noise_control','plumber','gardener','cleaner','security','lift_technician','pest_control','plumbing_electrical_repair','masonry_odd_job'];
function profile($u){
    unset($u['password_hash']);
    foreach(['zones','professions'] as $key) $u[$key]=json_decode($u[$key],true);
    foreach(['alerts','archived'] as $key) $u[$key]=(bool)$u[$key];
    return $u;
}
function cookieSession($token,$expiry){
    setcookie('hanns',$token,['expires'=>$expiry,'path'=>'/api/v1','secure'=>getenv('APP_ENV')!=='local','httponly'=>true,'samesite'=>'Strict']);
}
function passwordValue(){
    global $input;
    $pw=$input['password']??'';
    check(is_string($pw) && strlen($pw)>=8 && strlen($pw)<=72,'Use a password of 8–72 bytes');
    return password_hash($pw,PASSWORD_DEFAULT);
}
function emailValue(){
    $email=strtolower(field('email',254));
    check(filter_var($email,FILTER_VALIDATE_EMAIL),'Enter a valid email');
    return $email;
}
function signIn($path){
    global $input;
    $email=emailValue();
    $client=hash('sha256',$_SERVER['REMOTE_ADDR'].'|'.$email);
    check(one('SELECT COUNT(*) n FROM attempts WHERE client=? AND created>NOW()-INTERVAL 15 MINUTE',$client)['n']<10,'Try again in 15 minutes',429);
    query('INSERT INTO attempts(client) VALUES(?)',$client);
    if($path==='/auth/register'){
        check(getenv('APP_ENV')==='local' || getenv('ALLOW_REGISTRATION')==='1','Contact management to register',403);
        query("INSERT INTO users(name,email,phone,role,password_hash,zones,professions) VALUES(?,?,?,'resident',?,'[]','[]')",field('name',100),$email,field('phone',25,false),passwordValue());
    }
    $u=one('SELECT * FROM users WHERE email=?',$email);
    $web=$path==='/admin/login';
    check($u && is_string($input['password']??null) && password_verify($input['password'],$u['password_hash']) && ($web===($u['role']!=='resident')),'Check email, password and sign-in portal',401);
    check(!$u['archived'],'Account deactivated. Contact management.',403);
    query('DELETE FROM attempts WHERE client=?',$client);
    $token=bin2hex(random_bytes(32));
    query('INSERT INTO sessions VALUES(?,?,NOW()+INTERVAL 1 DAY)',hash('sha256',$token),$u['id']);
    if($path==='/auth/register') signalChange();
    if($web) cookieSession($token,($input['remember_me']??true)===true?time()+86400:0);
    return profile($u)+['token'=>$web?'cookie':$token];
}
function directoryRoute($m,$digest){
    global $method,$input,$actor,$path;
    $self=$path==='/me';
    $role=$self?$actor['role']:($m[1]==='staff'?'staff':'resident');
    $id=$self?$actor['id']:(int)($m[2]??0);
    $duty=isset($m[3]);
    if($duty && $id===$actor['id']) $role=$actor['role'];
    if(!$self && !($duty && $id===$actor['id']) && !($method==='GET' && $role==='staff')) permit('admin');
    if($method==='GET' && !$id){
        $all=$actor['role']==='admin' && ($_GET['include_inactive']??'')==='1';
        $list=rows("SELECT u.*,(SELECT COUNT(*) FROM tickets t WHERE t.resident_id=u.id AND removed=0) reports FROM users u WHERE role=? AND (role='resident' OR archived=0 OR ?=1) ORDER BY name",$role,(int)$all);
        return array_map(function($u)use($actor){
            $u=profile($u);
            if($actor['role']==='staff' && $actor['id']!==$u['id']) $u['email']=$u['phone']='';
            return $u;
        },$list);
    }
    check($id?in_array($method,['PATCH','DELETE']):$method==='POST','Invalid operation',405);
    if($id){
        $old=one('SELECT * FROM users WHERE id=? AND role=? FOR UPDATE',$id,$role);
        check($old,'Account unavailable',404);
        $old=profile($old);
    }
    if($duty){
        check($method==='PATCH' && in_array($input['duty_status']??'', ['on_duty','off_duty'],true));
        query('UPDATE users SET duty_status=? WHERE id=?',$input['duty_status'],$id);
    } elseif($self){
        check($method==='PATCH');
        if(!empty($input['password'])){
            check(is_string($input['current']??null) && password_verify($input['current'],one('SELECT password_hash FROM users WHERE id=?',$id)['password_hash']),'Check current password');
            query('UPDATE users SET password_hash=? WHERE id=?',passwordValue(),$id);
            query('DELETE FROM sessions WHERE user_id=? AND digest<>?',$id,$digest);
        }
        query('UPDATE users SET name=?,phone=?,alerts=? WHERE id=?',field('name',100),field('phone',25,false),(int)($input['alerts']??$old['alerts']),$id);
    } else {
        $input+=$old??[];
        $archived=$method==='DELETE' || !empty($input['archived']);
        $zones=$role==='staff'?($input['zones']??[]):[];
        $jobs=$role==='staff'?($input['professions']??[]):[];
        check(is_array($zones) && is_array($jobs) && !array_diff($zones,['A','B']) && !array_diff($jobs,JOBS));
        $args=[field('name',100),emailValue(),field('phone',25,false),encode($zones),encode($jobs)];
        if(!$id){
            query('INSERT INTO users(name,email,phone,zones,professions,role,password_hash) VALUES(?,?,?,?,?,?,?)',...array_merge($args,[$role,passwordValue()]));
            $id=inserted();
        } else {
            if($archived || $args[1]!==$old['email']) query('DELETE FROM sessions WHERE user_id=?',$id);
            if($archived && $role==='staff'){
                foreach(rows("SELECT details FROM tickets WHERE status IN ('accepted','in_progress') AND removed=0 FOR UPDATE") as $row){
                    $t=json_decode($row['details'],true);
                    check($t['co_assignee_id']!==$id,'Reassign shared work first',409);
                    foreach($t['work_tasks'] as $task)
                        check($task['assignee_id']!==$id || in_array($task['task_status'],['completed','cancelled']),'Reassign active work first',409);
                }
            }
            query('UPDATE users SET name=?,email=?,phone=?,zones=?,professions=?,archived=? WHERE id=?',...array_merge($args,[(int)$archived,$id]));
        }
    }
    if(!$self && $role!=='resident') reroute();
    return profile(one('SELECT * FROM users WHERE id=?',$id));
}
