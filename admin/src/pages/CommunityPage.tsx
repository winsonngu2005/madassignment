import { useConfirmation } from '../components/Confirmation';
import { useLiveRefresh } from '../api/updates';
import { useEffect, useState } from 'react';
import { Navigate } from 'react-router-dom';
import { request } from '../api/realApi';
import { USE_MOCK } from '../api';
import { useWorkspace } from '../api/workspace';
import { withProgress } from '../util';

interface Post { id:number; title:string; body:string; name:string; created_at:string }
export default function CommunityPage(){
  const {sandbox} = useWorkspace();
  if (sandbox || USE_MOCK) return <Navigate to="/statistics" replace />;
  return <Community />;
}

function Community(){
  const [ask, confirmation] = useConfirmation();
  const [notices,setNotices] = useState<Post[]>([]);
  const [reports,setReports] = useState<Post[]>([]);
  const [busy,setBusy] = useState(false);
  const [error,setError] = useState('');
  async function load(){
    const [news,flags] = await Promise.all([request<Post[]>('/announcements'), request<Post[]>('/admin/moderation')]);
    setError('');
    setNotices(news);
    setReports(flags);
  }
  useEffect(()=>{void load().catch(e=>setError(e.message));},[]);
  useLiveRefresh(() => load().catch(e => setError(e.message)), busy || !!confirmation);
  async function save(path:string, data:object, form?:HTMLFormElement){
    setBusy(true);
    setError('');
    try {
      await withProgress(request(path,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)}));
      form?.reset();
      await load();
    } catch(e){setError(e instanceof Error ? e.message : 'Please retry.');}
    finally{setBusy(false);}
  }
  return <>
    {confirmation}
    <div className="page-head"><div className="left"><h1>Community</h1><p>Publish notices and review reported discussions.</p></div></div>
    {error && <div className="err-box" role="alert">{error}</div>}
    <form className="card" onSubmit={async e=>{
      e.preventDefault();
      const form=e.currentTarget;
      const data = Object.fromEntries(new FormData(form));
      if (await ask({ title: 'Publish notice?', subject: String(data.title), detail: 'All residents will be able to read this notice.', action: 'Publish' })) {
        void save('/announcements', data, form);
      }
    }}>
      <h2>New notice</h2>
      <label className="field"><span className="lbl">Title</span><input type="text" name="title" maxLength={140} required /></label>
      <label className="field"><span className="lbl">Message</span><textarea rows={4} name="body" maxLength={3000} required /></label>
      <button disabled={busy} className="btn btn--primary">Publish notice</button>
    </form>
    {[reports,notices].map((list,i)=><section className="card" style={{marginTop:16}} key={i}>
      <h2>{i?'Published notices':'Reported content'}</h2>
      {!list.length && !error && <p className="muted">{i?'No notices published.':'No reports to review.'}</p>}
      {list.map(p=><article key={p.id} style={{overflowWrap:'anywhere'}}>
        <h3>{p.title || 'Reply'}</h3><small>{p.name} · {p.created_at} UTC</small>
        <p style={{whiteSpace:'pre-wrap'}}>{p.body}</p>
        <button className="btn btn--ghost" disabled={busy} onClick={async ()=>{
          const reason = await ask({
            title: i ? 'Withdraw notice?' : 'Hide content?', subject: p.title || 'Reply by ' + p.name,
            detail: 'Residents will no longer see this ' + (i ? 'notice.' : 'message.'),
            action: i ? 'Withdraw' : 'Hide', tone: 'danger', requireReason: true,
          });
          if(reason?.trim()) void save('/'+(i?'announcements':'forum')+'/'+p.id+'/hide',{reason});
        }}>{i?'Withdraw':'Hide content'}</button>
      </article>)}
    </section>)}
  </>;
}
