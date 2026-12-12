<?php
function worker($id){
    check(is_numeric($id),'Select a worker');
    $u=one("SELECT id,name,zones FROM users WHERE role='staff' AND archived=0 AND duty_status='on_duty' AND id=?",$id);
    check($u,'Choose an available worker',409);
    return $u;
}
function assignWork(&$t,$u){
    $t['assignee_id']=$u['id']??null;
    $t['assignee_name']=$u['name']??null;
    $t['co_assignee_id']=$t['co_assignee_name']=null;
    $t['offered_staff_ids']=[];
    $t['is_public']=$t['manual_pool']=false;
    if($u){
        $t['accepted_at']??=stamp();
        $t['due_at']??=stamp(time()+3600*$t['sla_hours']);
    }
}
function task(&$t,$code,$u,$state='ready'){
    $id=count($t['work_tasks'])+1;
    $t['work_tasks'][]=['id'=>$id,'sequence_no'=>$id,'task_code'=>$code,'task_label'=>ucfirst(str_replace('_',' ',$code)),
        'assignee_id'=>$u['id'],'assignee_name'=>$u['name'],'task_status'=>$state];
    return $id;
}
function closeTasks(&$t){
    foreach($t['work_tasks'] as &$job) if($job['task_status']!=='completed') $job['task_status']='cancelled';
    $t['is_public']=false;
    $t['offered_staff_ids']=[];
}
function confirmRepair(&$t){
    $t['acceptance_status']='accepted';
    $t['confirmed_at']=stamp();
}
function deadline($value){
    check(is_string($value) && preg_match('/^\d{4}-\d\d-\d\d[ T]\d\d:\d\d(:\d\d)?(Z|[+-]\d\d:\d\d)?$/D',$value),'Check deadline');
    if(strlen($value)<=19) $value.='+08:00';
    check(strtotime($value)>time(),'Choose a future deadline');
    return stamp(strtotime($value));
}
function completeWork(&$t,$current){
    $relay=json_decode(field('relay_tasks',250,false)?:'[]',true);
    check(is_array($relay) && count($relay)<=2 && !array_diff($relay,['cleaner','masonry_odd_job']));
    foreach($relay as $job){
        $u=candidates($t['zone'],$job)[0]??null;
        check($u,"No available $job in this zone",409);
        task($t,$job,$u,'queued');
    }
    $t['work_tasks'][$current]['task_status']='completed';
    foreach(['blocked','queued'] as $state){
        foreach($t['work_tasks'] as &$job){
            if($job['task_status']!==$state || ($state==='blocked' && $job['blocked_by_task_id']!==$current+1)) continue;
            $u=worker($job['assignee_id']);
            $job['task_status']='ready';
            unset($job['blocked_by_task_id']);
            $t['status']='accepted';
            $t['handoff_count']++;
            assignWork($t,$u);
            return;
        }
        unset($job);
    }
    $t['status']='completed';
    $t['completed_at']=stamp();
    $t['acceptance_status']='awaiting_acceptance';
    $t['acceptance_due_at']=stamp(time()+48*3600);
}
function requestChange(&$t){
    global $actor,$input;
    permit('staff');
    $type=field('type',30);
    check(in_array($type,['co_worker','more_time','cancel','reject_review','reassign'],true));
    check(ownsWork($t) && in_array($t['status'],['accepted','in_progress']) || ($type==='reject_review' && $t['status']==='pending'),'Request unavailable',409);
    foreach($t['requests'] as $r) check($r['status']!=='pending' || $r['type']!==$type,'Already requested',409);
    $r=['id'=>count($t['requests'])+1,'type'=>$type,'from_staff_id'=>$actor['id'],'from_staff_name'=>$actor['name'],
        'reason'=>field('reason',500,!in_array($type,['more_time','co_worker'])),'status'=>'pending','created_at'=>stamp()];
    if($type==='more_time'){
        $r['new_due_at']=deadline($input['new_due_at']??'');
        check($r['new_due_at']>$t['due_at'],'Choose a later deadline');
    }
    if($type==='co_worker'){
        $u=worker($input['to_staff_id']??0);
        check(!in_array($u['id'],[$actor['id'],$t['assignee_id']]),'Choose another worker');
        $r+=['to_staff_id'=>$u['id'],'to_staff_name'=>$u['name']];
    }
    $t['requests'][]=$r;
}
function transition($t,$action){
    global $actor,$input;
    $from=$t['status'];
    $note=field('note',1500,false);
    $images=[];
    $private=false;
    $sameAssignment=false;
    $current=null;
    foreach($t['work_tasks'] as $i=>$job) if(in_array($job['task_status'],['ready','in_progress'])) $current=$i;
    $version=$_SERVER['HTTP_IF_MATCH']??$input['version']??null;
    if($version!==null) check((int)$version===$t['version'],'Ticket changed. Refresh and retry.',409);
    $decision=preg_match('~^requests/(\d+)/(approve|reject)$~',$action,$match);
    if($decision){
        permit('admin');
        $index=(int)$match[1]-1;
        check(($t['requests'][$index]['status']??null)==='pending','Request already handled',409);
        $r=&$t['requests'][$index];
        $yes=$match[2]==='approve';
        $r['status']=$yes?'approved':'rejected';
        $r['reviewer']=$actor['id'];
        $r['reviewed_at']=stamp();
        $action=$yes?$r['type']:'decline';
        if($action==='reject_review') $action='reject';
        $input['reason']=$r['reason'];
        $note=$r['type'].' '.$r['status'];
        $private=true;
        notify($r['from_staff_id'],$note,$t['id']);
    }
    $active=in_array($from,['accepted','in_progress']);
    if(!$decision && in_array($action,['co_worker','more_time','reassign','decline'])) throw new Problem('Requires approval',403);
    if(in_array($action,['start','support','complete'])){
        permit('staff');
        check(ownsWork($t) && $active && $current!==null,'Work is no longer assigned',409);
    }
    switch($action){
    case 'accept': case 'assign': case 'edit': case 'force-accept':
        if($action==='accept'){
            permit('staff');
            check($from==='pending','Already taken',409);
            $u=worker($actor['id']);
        }else{
            permit('admin');
            check($from==='pending'||$active,'Ticket closed',409);
            if(isset($input['priority'])){
                check(in_array($input['priority'],['normal','low','urgent'],true));
                $t['priority']=$input['priority'];
            }
            if($action==='edit' && $from==='pending' && empty($input['assignee_id'])){
                $t['due_at']=isset($input['due_at'])?deadline($input['due_at']):null;
                $sameAssignment=true;
                $note='Ticket updated';
                $private=true;
                break;
            }
            $u=worker($input['assignee_id']??$t['assignee_id']);
            if(isset($input['due_at']) && $input['due_at']!==($t['due_at']??null)) $t['due_at']=deadline($input['due_at']);
            $t['auto_assigned']=false;
            $t['assignment_note']=$note;
            if($active && $t['assignee_id']===$u['id']){
                $sameAssignment=true;
                $note='Assignment updated';
                $private=true;
                break;
            }
        }
        assignWork($t,$u);
        if($current===null) task($t,$t['category_code'],$u);
        else {
            $t['work_tasks'][$current]['assignee_id']=$u['id'];
            $t['work_tasks'][$current]['assignee_name']=$u['name'];
        }
        $t['status']=$from==='in_progress'?$from:'accepted';
        $note='Assigned to '.$u['name'];
        break;
    case 'start':
        check($from==='accepted','Already started',409);
        $t['work_tasks'][$current]['task_status']=$t['status']='in_progress';
        $note='Work started';
        break;
    case 'support':
        check($from==='in_progress','Start work first',409);
        $helper=worker($input['helper_id']??0);
        check($helper['id']!==$actor['id'] && in_array($t['zone'],json_decode($helper['zones'],true),true),'Choose another worker covering this zone');
        foreach($t['work_tasks'] as $j) check(!in_array($j['task_status'],['blocked','in_progress']) || $j['assignee_id']!==$helper['id'],'Choose a different helper');
        $next=task($t,'support',$helper);
        $t['work_tasks'][$current]['task_status']='blocked';
        $t['work_tasks'][$current]['blocked_by_task_id']=$next;
        $t['handoff_count']++;
        assignWork($t,$helper);
        $t['status']='accepted';
        $note=field('reason');
        $private=true;
        break;
    case 'complete':
        check($from==='in_progress','Start work first',409);
        $images=photos($t['id']);
        check($images,'Attach a completion photo');
        completeWork($t,$current);
        $note=$note?:'Work completed';
        break;
    case 'request':
        requestChange($t);
        $private=true;
        $note='Review requested';
        break;
    case 'decline': break;
    case 'co_worker':
        $u=worker($r['to_staff_id']);
        $t['co_assignee_id']=$u['id'];
        $t['co_assignee_name']=$u['name'];
        break;
    case 'more_time':
        check($r['new_due_at']>$t['due_at'],'Deadline changed',409);
        $r['previous_due_at']=$t['due_at'];
        $t['due_at']=$r['new_due_at'];
        break;
    case 'reassign': case 'release':
        permit('admin');
        check($action==='reassign'||in_array($from,['pending','accepted']),'Cannot release',409);
        if($action==='reassign') $t['returning_worker']=$r['from_staff_id'];
        closeTasks($t);
        assignWork($t,null);
        $t['status']='pending';
        $t['due_at']=null;
        if($action==='release') $t['manual_pool']=$t['is_public']=true;
        else offer($t);
        $note='Returned to queue';
        break;
    case 'cancel': case 'reject':
        if($action==='reject'||$decision) permit('admin'); else permit('resident');
        check(in_array($from,['pending','accepted']) || ($decision && $active),'Cannot close ticket',409);
        $note=field('reason');
        $private=false;
        $t['status']=$action==='reject'?'rejected':'cancelled';
        $t[$action==='reject'?'reject_reason':'cancelled_reason']=$note;
        if($action==='cancel') $t['cancelled_at']=stamp();
        closeTasks($t);
        break;
    case 'confirm': case 'rework':
        permit('resident');
        check($t['acceptance_status']==='awaiting_acceptance' && $t['acceptance_due_at']>stamp(),'Review period closed',409);
        if($action==='confirm'){
            confirmRepair($t);
            $note='Repair confirmed';
        }else{
            $t['rework_reason']=$note=field('reason');
            $t['acceptance_status']='rework';
            $t['acceptance_due_at']=$t['completed_at']=null;
            $u=one("SELECT id,name FROM users WHERE id=? AND archived=0 AND duty_status='on_duty'",$t['assignee_id']);
            $t['due_at']=null;
            assignWork($t,$u);
            $t['status']=$u?'accepted':'pending';
            if($u) task($t,'rework',$u);
            else $t['admin_attention']=true;
        }
        break;
    case 'rate':
        permit('resident');
        check($t['acceptance_status']==='accepted' && !$t['rating'],'Rating unavailable',409);
        check(in_array($input['stars']??0,[1,2,3,4,5],true),'Choose 1 to 5 stars');
        $t['rating']=['id'=>$t['id'],'ticket_id'=>$t['id'],'resident_id'=>$actor['id'],'stars'=>$input['stars'],'comment'=>field('comment',500,false),'created_at'=>stamp()];
        $note='Feedback received';
        break;
    default: throw new Problem('Unknown action',404);
    }
    // Starting work only invalidates a rejection review. Assistance can still be approved.
    if(!$sameAssignment && !in_array($action,['request','decline','more_time','co_worker'])){
        foreach($t['requests'] as &$pending){
            if($action==='start' && $pending['type']!=='reject_review') continue;
            if($pending['status']==='pending') $pending['status']='rejected';
        }
    }
    if($t['handoff_count']>=4){
        $t['admin_attention']=true;
        $t['admin_attention_reason']='Four or more handoffs';
    }
    saveTicket($t,$from,$note,$images,$private);
    return bundle($t);
}