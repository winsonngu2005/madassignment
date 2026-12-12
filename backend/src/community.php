<?php
function communityRoute(){
    global $path,$method,$actor;
    $uid=$actor['id'];
    if($path==='/notifications' && $method==='GET') return rows('SELECT * FROM inbox WHERE user_id=? ORDER BY id DESC LIMIT 100',$uid);
    if(preg_match('~^/notifications/(\d+)$~',$path,$m) && $method==='PATCH'){
        query('UPDATE inbox SET seen=1 WHERE user_id=? AND id=?',$uid,$m[1]);
        return null;
    }
    if($path==='/admin/stats' && $method==='GET'){
        permit('admin');
        return statistics();
    }
    if($path==='/admin/moderation' && $method==='GET'){
        permit('admin');
        return rows('SELECT p.*,u.name FROM posts p JOIN users u ON u.id=p.author WHERE hidden=0 AND EXISTS(SELECT 1 FROM reactions r WHERE r.post_id=p.id AND flagged=1)');
    }
    check(preg_match('~^/(announcements|forum)(?:/(\d+)(?:/(like|report|reply|hide))?)?$~',$path,$m),'Unknown endpoint',404);
    $notice=$m[1]==='announcements';
    $id=(int)($m[2]??0);
    $action=$m[3]??'';
    if($method==='GET' && !$id){
        return rows("SELECT p.id,p.title,p.body,p.topic,p.author,p.parent,p.created_at,u.name,
            (SELECT COUNT(*) FROM reactions WHERE post_id=p.id AND liked=1) likes,
            EXISTS(SELECT 1 FROM reactions WHERE post_id=p.id AND user_id=? AND liked=1) liked
            FROM posts p JOIN users u ON u.id=p.author WHERE p.hidden=0 AND (p.topic='Notice')=?
            AND (p.parent IS NULL OR EXISTS(SELECT 1 FROM posts root WHERE root.id=p.parent AND root.hidden=0))
            ORDER BY p.id DESC",$uid,(int)$notice);
    }
    check($method==='POST','Invalid operation',405);
    if($notice) permit('admin');
    if($id){
        $p=one("SELECT * FROM posts WHERE id=? AND hidden=0 AND (topic='Notice')=? FOR UPDATE",$id,(int)$notice);
        check($p,'Post unavailable',404);
        if($action==='hide'){
            check($actor['role']==='admin' || $uid===$p['author'],'Permission denied',403);
            query('UPDATE posts SET hidden=1,moderator=?,moderated_at=NOW(),reason=? WHERE id=?',$uid,field('reason'),$id);
            return null;
        }
        check(!$notice && in_array($action,['reply','like','report']));
        if($action==='like'||$action==='report'){
            query($action==='like'?'INSERT INTO reactions(post_id,user_id,liked) VALUES(?,?,1) ON DUPLICATE KEY UPDATE liked=1-liked':
                'INSERT INTO reactions(post_id,user_id,flagged) VALUES(?,?,1) ON DUPLICATE KEY UPDATE flagged=1',$id,$uid);
            return null;
        }
        check(!$p['parent']);
    }
    $topic=$notice?'Notice':($id?$p['topic']:field('topic',40));
    check(in_array($topic,['General','Safety','Lost and found','Suggestion'],true)||$notice);
    query('INSERT INTO posts(author,topic,title,body,parent) VALUES(?,?,?,?,?)',$uid,$topic,$id?'':field('title',140),field('body',3000),$id?:null);
    if($notice) query("INSERT INTO inbox(user_id,message) SELECT id,? FROM users WHERE role='resident' AND alerts=1 AND archived=0",'Notice · '.field('title',140));
    if($id && $p['author']!==$uid) notify($p['author'],'New reply · '.$p['title']);
    return null;
}
function meanValue($values){ return $values?round(array_sum($values)/count($values),1):null; }
function statistics(){
    $s=array_fill_keys(['pending','accepted','in_progress','completed','cancelled','rejected','overdue','total'],0);
    $trend=$categories=$avg_hours=$durations=$stars=$byDay=$counts=$times=[];
    foreach(rows('SELECT details FROM tickets WHERE removed=0') as $row){
        $t=json_decode($row['details'],true);
        $s['total']++;
        $s[$t['status']]++;
        $id=$t['category_id'];
        $counts[$id]=($counts[$id]??0)+1;
        $date=gmdate('Y-m-d',strtotime($t['created_at'])+28800);
        $byDay[$date]=($byDay[$date]??0)+1;
        if($t['rating']) $stars[]=$t['rating']['stars'];
        if(in_array($t['status'],['accepted','in_progress']) && $t['due_at']<stamp()) $s['overdue']++;
        if($t['status']==='completed' && !empty($t['accepted_at']) && $t['completed_at']>=$t['accepted_at']){
            $times[$id][]=$durations[]=(strtotime($t['completed_at'])-strtotime($t['accepted_at']))/3600;
        }
    }
    for($i=89;$i>=0;$i--){
        $date=gmdate('Y-m-d',time()+28800-86400*$i);
        $trend[]= ['date'=>$date,'count'=>$byDay[$date]??0];
    }
    foreach(rows('SELECT id,name,code FROM categories ORDER BY id') as $c){
        $categories[]=$c+['count'=>$counts[$c['id']]??0];
        $values=$times[$c['id']]??[];
        $avg_hours[]=$c+['completed'=>count($values),'avg_hours'=>meanValue($values)];
    }
    $summary=$s+['avg_hours_all'=>meanValue($durations),'avg_stars'=>meanValue($stars)];
    return compact('trend','categories','avg_hours','summary');
}