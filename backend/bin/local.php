<?php
// Local example accounts. This command never overwrites a password.
if(PHP_SAPI!=='cli' || getenv('APP_ENV')!=='local') exit(1);
require __DIR__.'/../src/db.php';
$password=getenv('INITIAL_PASSWORD');
if(strlen($password)<10 || strlen($password)>72) {
    fwrite(STDERR,"Set INITIAL_PASSWORD to a temporary password of 10 to 72 bytes.\n");
    exit(1);
}
$db->beginTransaction();
foreach(['admin'=>'Manager','staff'=>'Worker','resident'=>'Resident'] as $role=>$name){
    $email=$role.'@gmail.com';
    if(one('SELECT id FROM users WHERE email=?',$email)) continue;
    query('INSERT INTO users(role,name,email,password_hash,zones,professions) VALUES(?,?,?,?,?,?)',
        $role,$name,$email,password_hash($password,PASSWORD_DEFAULT),
        encode($role==='staff'?['A','B']:[]),
        encode($role==='staff'?array_column(rows('SELECT DISTINCT profession FROM categories WHERE profession IS NOT NULL'),'profession'):[]));
    echo "Created $email\n";
}
$db->commit();
