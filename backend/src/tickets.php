<?php
// The ticket row is the lock boundary for tasks, offers, requests and rating.
function loadTicket($id,$lock=false){
    $row=one('SELECT details FROM tickets WHERE id=? AND removed=0'.($lock?' FOR UPDATE':''),$id);
    return $row?json_decode($row['details'],true):null;
}
function saveTicket(&$t,$from,$note,$photos=[],$internal=false){
    global $actor;
    $t['updated_at']=stamp();
    $t['version']++;
    $review=$t['acceptance_status']==='awaiting_acceptance'?gmdate('Y-m-d H:i:s',strtotime($t['acceptance_due_at'])):null;
    query('UPDATE tickets SET status=?,assignee_id=?,co_assignee_id=?,details=?,review_due=?,version=? WHERE id=?',
        $t['status'],$t['assignee_id'],$t['co_assignee_id'],encode($t),$review,$t['version'],$t['id']);
    $event=['from_status'=>$from,'to_status'=>$t['status'],'note'=>$note,'actor_name'=>$actor['name']??'MyHanns',
        'created_at'=>stamp(),'photo_urls'=>$photos,'internal'=>$internal];
    query('INSERT INTO events(ticket_id,actor_id,details) VALUES(?,?,?)',$t['id'],$actor['id']??null,encode($event));
    $recipients=$internal?[]:[$t['resident_id']];
    if($note==='Review requested'||($t['admin_attention']??false) || unassigned($t)) $recipients=array_merge($recipients,array_column(rows("SELECT id FROM users WHERE role='admin'"),'id'));
    foreach(array_unique(array_filter([...$recipients,...$t['offered_staff_ids'],$t['assignee_id'],$t['co_assignee_id']])) as $uid)
        if($uid!==($actor['id']??0)) notify($uid,$t['ticket_no'].' · '.str_replace('_',' ',$t['status']),$t['id']);
}
function unassigned($t){
    return $t['status']==='pending' && !$t['is_public'] && !$t['assignee_id'] && !$t['offered_staff_ids'];
}
function candidates($zone,$job){
    return array_values(array_filter(array_map('profile',rows("SELECT * FROM users WHERE role='staff' AND archived=0 AND duty_status='on_duty' ORDER BY id")),
        fn($u)=>in_array($zone,$u['zones'],true) && in_array($job,$u['professions'],true)));
}
function offer(&$t){
    $t['offered_staff_ids']=array_column(candidates($t['zone'],$t['profession']),'id');
    if(isset($t['returning_worker'])) $t['offered_staff_ids']=array_values(array_diff($t['offered_staff_ids'],[$t['returning_worker']]));
    $t['auto_assigned']=!!$t['offered_staff_ids'];
    $t['is_public']=$t['category_code']==='others' && !one("SELECT id FROM users WHERE role='admin' AND duty_status='on_duty' AND archived=0");
}
function reroute(){
    foreach(rows("SELECT details FROM tickets WHERE status='pending' AND removed=0 FOR UPDATE") as $row){
        $t=json_decode($row['details'],true);
        if(!empty($t['manual_pool'])) continue;
        $old=$t;
        offer($t);
        if($old!==$t) saveTicket($t,'pending','Offers updated',[],true);
    }
}
function ownsWork($t){
    global $actor;
    return in_array($actor['id'],[$t['assignee_id'],$t['co_assignee_id']],true);
}
function visibleTicket($t){
    global $actor;
    if(!$t) return false;
    if($actor['role']==='admin') return true;
    if($actor['role']==='resident') return $t['resident_id']===$actor['id'];
    return ownsWork($t) || ($actor['duty_status']==='on_duty' && $t['status']==='pending' && ($t['is_public'] || in_array($actor['id'],$t['offered_staff_ids'],true)));
}
function present($t){
    global $actor;
    if($actor['role']==='resident') unset($t['returning_worker'],$t['assignment_note'],$t['requests'],$t['work_tasks'],$t['offered_staff_ids'],$t['admin_attention_reason']);
    if($actor['role']==='staff' && !ownsWork($t)){
        $t['resident_name']='Private';
        $t['offered_staff_ids']=array_values(array_intersect($t['offered_staff_ids'],[$actor['id']]));
        $t['requests']=$t['photo_urls']=[];
        unset($t['assignment_note'],$t['work_tasks'],$t['rework_reason'],$t['resident_id'],$t['description'],$t['lat'],$t['lng']);
    }
    return $t;
}
function bundle($t){
    global $actor;
    $logs=[];
    if($actor['role']!=='staff'||ownsWork($t)){
        foreach(rows('SELECT id,details FROM events WHERE ticket_id=? ORDER BY id',$t['id']) as $r){
            $log=json_decode($r['details'],true);
            if($actor['role']==='resident' && $log['internal']) continue;
            $logs[]=$log+['id'=>$r['id'],'ticket_id'=>$t['id']];
        }
    }
    return ['ticket'=>present($t),'logs'=>$logs,'rating'=>$t['rating']];
}
function photos($id){
    $files=$_FILES['photos']??null;
    if(!$files) return [];
    check(is_array($files['tmp_name']) && count($files['tmp_name'])<=3,'Choose up to 3 photos');
    $urls=[];
    foreach($files['tmp_name'] as $i=>$file){
        check(is_string($file) && $files['error'][$i]===0 && is_uploaded_file($file) && filesize($file)<=5242880,'Photo upload failed (5 MB limit)');
        $info=@getimagesize($file);
        check($info && in_array($info[2],[IMAGETYPE_JPEG,IMAGETYPE_PNG,IMAGETYPE_WEBP]) && $info[0]*$info[1]<=16000000,'Use JPEG, PNG or WebP up to 16 megapixels');
        $image=@imagecreatefromstring(file_get_contents($file));
        check($image,'Unreadable image');
        ob_start();
        imagejpeg($image,null,85);
        $bytes=ob_get_clean();
        unset($image);
        query('INSERT INTO media(ticket_id,image) VALUES(?,?)',$id,$bytes);
        $urls[]='/api/v1/media/'.inserted();
    }
    return $urls;
}
function submitReport(){
    global $actor,$input;
    permit('resident');
    $nonce=$_SERVER['HTTP_IDEMPOTENCY_KEY']??'';
    check(strlen($nonce)>0 && strlen($nonce)<=80,'Missing submission ID');
    $hashes=[];
    foreach($_FILES['photos']['tmp_name']??[] as $file){
        check(is_string($file) && is_uploaded_file($file),'Upload failed');
        $hashes[]=hash_file('sha256',$file);
    }
    $hash=hash('sha256',encode([$input,$hashes]));
    $old=one('SELECT * FROM submissions WHERE user_id=? AND nonce=? FOR UPDATE',$actor['id'],$nonce);
    if($old){
        check($hash===$old['fingerprint'],'Submission ID already used',409);
        $t=loadTicket($old['ticket_id']);
        check($t,'Report removed',404);
        return bundle($t);
    }
    check(filter_var($input['category_id']??null,FILTER_VALIDATE_INT),'Choose a category');
    $c=one('SELECT * FROM categories WHERE id=?',$input['category_id']);
    check($c && in_array($input['zone']??'',['A','B'],true) && in_array($input['priority']??'',['low','normal','urgent'],true),'Check category, zone and priority');
    $no='CS-'.gmdate('Ymd',time()+28800).'-'.strtoupper(bin2hex(random_bytes(4)));
    query("INSERT INTO tickets(resident_id,category_id,ticket_no,status,details) VALUES(?,?,?,'pending','{}')",$actor['id'],$c['id'],$no);
    $id=inserted();
    $t=['id'=>$id,'ticket_no'=>$no,'resident_id'=>$actor['id'],'resident_name'=>$actor['name'],'category_id'=>$c['id'],
        'category_name'=>$c['name'],'category_code'=>$c['code'],'profession'=>$c['profession'],'sla_hours'=>$c['sla_hours'],
        'zone'=>$input['zone'],'title'=>field('title',140),'location_desc'=>field('location_desc',255),'description'=>field('description',3000,false),
        'priority'=>$input['priority'],'status'=>'pending','version'=>0,'rating'=>null,'requests'=>[],'work_tasks'=>[],'handoff_count'=>0,
        'assignee_id'=>null,'co_assignee_id'=>null,'created_at'=>stamp(),'acceptance_status'=>'not_ready','photo_urls'=>photos($id)];
    if(isset($input['lat']) || isset($input['lng'])){
        foreach(['lat'=>90,'lng'=>180] as $k=>$limit){
            check(is_numeric($input[$k]??null) && abs($input[$k])<=$limit);
            $t[$k]=(float)$input[$k];
        }
    }
    offer($t);
    saveTicket($t,null,'Report received');
    query('INSERT INTO submissions VALUES(?,?,?,?)',$actor['id'],$nonce,$hash,$id);
    return bundle($t);
}
function ticketRoute(){
    global $path,$method,$actor;
    $admin=str_starts_with($path,'/admin/');
    if(preg_match('~^/media/(\d+)$~',$path,$m) && $method==='GET'){
        $row=one('SELECT ticket_id FROM media WHERE id=?',$m[1]);
        $t=$row?loadTicket($row['ticket_id']):null;
        check(visibleTicket($t) && ($actor['role']!=='staff'||ownsWork($t)),'Photo unavailable',404);
        header('Content-Type: image/jpeg');
        echo one('SELECT image FROM media WHERE id=?',$m[1])['image'];
        exit;
    }
    if(!$admin) permit('resident');
    if($path==='/tickets' && $method==='POST') return submitReport();
    if(preg_match('~^/(?:admin/)?tickets/(\d+)(?:/(.+))?$~',$path,$m)){
        $t=loadTicket($m[1],$method!=='GET');
        $action=$m[2]??'';
        if($action==='accept' && $t && $t['status']!=='pending') check(false,'Already taken',409);
        check(visibleTicket($t),'Report unavailable',404);
        if($method==='GET' && !$action) return bundle($t);
        if($method==='DELETE' && !$action){
            permit('admin');
            check(in_array($t['status'],['completed','rejected','cancelled']),'Close this ticket first',409);
            saveTicket($t,$t['status'],'Removed from queue',[],true);
            query('UPDATE tickets SET removed=1 WHERE id=?',$t['id']);
            return null;
        }
        check(in_array($method,['POST','PATCH']),'Invalid operation',405);
        return transition($t,$action);
    }
    check($method==='GET','Unknown endpoint',404);
    if(in_array($path,['/admin/requests','/admin/counts','/admin/tickets/unassigned-count'])) permit('admin');
    $list=$requests=[];
    $count=0;
    $sql='SELECT details FROM tickets WHERE removed=0';
    $args=[];
    if(!$admin){$sql.=' AND resident_id=?'; $args[]=$actor['id'];}
    foreach(rows($sql.' ORDER BY id DESC',...$args) as $r){
        $t=json_decode($r['details'],true);
        if(!visibleTicket($t)) continue;
        if(unassigned($t)) $count++;
        foreach($t['requests'] as $req) if($req['status']==='pending') $requests[]=['ticket_id'=>$t['id'],'ticket_no'=>$t['ticket_no'],'ticket_title'=>$t['title'],'request'=>$req];
        if(($_GET['scope']??'')==='unassigned' && !unassigned($t)) continue;
        if(($_GET['scope']??'')==='own' && !ownsWork($t)) continue;
        $t=present($t);
        foreach(['status','priority','category_id','assignee_id','zone'] as $key) if(isset($_GET[$key]) && (string)$t[$key]!==$_GET[$key]) continue 2;
        if(!empty($_GET['search']) && mb_stripos(implode(' ',array_intersect_key($t,array_flip(['title','ticket_no','location_desc','resident_name','category_name','assignee_name','zone']))),$_GET['search'])===false) continue;
        $list[]=$t;
    }
    return match($path){
        '/admin/counts'=>['unassigned'=>$count,'requests'=>count($requests)],
        '/admin/requests'=>$requests,'/admin/tickets/unassigned-count'=>$count,
        '/admin/tickets','/tickets'=>$list,default=>throw new Problem('Unknown endpoint',404)
    };
}
