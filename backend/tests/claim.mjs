import assert from 'node:assert/strict';
const stamp=Date.now(),password=process.env.INITIAL_PASSWORD;
const main='http://127.0.0.1:18129/api/v1';
async function send(url,data,headers={}){
 const res=await fetch(url,{method:data?'POST':'GET',headers:{'Content-Type':'application/json','X-MyHanns':'dashboard',...headers},body:JSON.stringify(data)});
 return {status:res.status,cookie:res.headers.get('set-cookie')?.split(';')[0],data:(await res.json()).data};
}
const admin=(await send(main+'/admin/login',{email:'manager@example.test',password})).cookie;
const users=[];
for(let i=0;i<2;i++){
 const account={email:'race'+stamp+i+'@example.test',password,name:'Race worker',zones:['A'],professions:['electrician']};
 assert.equal((await send(main+'/admin/staff',account,{cookie:admin})).status,200);
 users.push((await send(main+'/admin/login',account)).cookie);
}
const resident=(await send(main+'/auth/register',{email:'race'+stamp+'@example.test',password,name:'QA'})).data;
const {data}=await send(main+'/tickets',{category_id:1,priority:'normal',zone:'A',title:'Concurrent claim',location_desc:'Lobby'},{Authorization:'Bearer '+resident.token,'Idempotency-Key':String(stamp)});
const path='/admin/tickets/'+data.ticket.id;
const results=await Promise.all(users.map((cookie,i)=>send((i?main.replace('18129','18130'):main)+path+'/accept',{},{cookie})));
assert.deepEqual(results.map(r=>r.status).sort(),[200,409]);
const detail=(await send(main+path,undefined,{cookie:admin})).data;
assert.equal(detail.logs.filter(l=>l.to_status==='accepted').length,1);
console.log('PASS simultaneous claims via two PHP processes. One acceptance event.');
