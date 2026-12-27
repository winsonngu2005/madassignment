import { useLiveRefresh } from '../api/updates';
import { useEffect, useRef, useState, type FormEvent } from 'react';
import { Link } from 'react-router-dom';
import { realApi } from '../api/realApi';
import { USE_MOCK } from '../api/config';
import { mockApi, sandboxApi } from '../api/mock/mockApi';
import { useWorkspace } from '../api/workspace';
import Modal from '../components/Modal';
import Dropdown, { FormDropdown } from '../components/Dropdown';
import { toast, withProgress } from '../util';

type Resident = Awaited<ReturnType<typeof mockApi.listResidents>>[number];

export default function ResidentsPage() {
  const { sandbox } = useWorkspace();
  return <Directory sandbox={sandbox} />;
}

function Directory({ sandbox }: { sandbox: boolean }) {
  const api = sandbox ? sandboxApi : USE_MOCK ? mockApi : realApi;
  const [rows, setRows] = useState<Resident[]>([]);
  const [query, setQuery] = useState('');
  const searchInput = useRef<HTMLInputElement>(null);
  const [status, setStatus] = useState('all');
  const [editor, setEditor] = useState<Resident | 'new' | null>(null);
  const [busy, setBusy] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const current = editor === 'new' ? null : editor;

  async function refresh() {
    setLoading(true);
    setError(false);
    try {
      setRows(await api.listResidents());
    } catch {
      setError(true);
    } finally {
      setLoading(false);
    }
  }
  useEffect(() => { void refresh(); }, [api]);

  useLiveRefresh(() => api.listResidents().then(list => {
    setRows(list);
    setError(false);
  }).catch(() => setError(true)), loading || busy || !!editor);

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const data = new FormData(event.currentTarget);
    setBusy(true);
    try {
      await withProgress(api.saveResident(current?.id, {
        ...(!current && !sandbox && !USE_MOCK ? {password:String(data.get('password'))} : {}), name: String(data.get('name')), email: String(data.get('email')),
        phone: String(data.get('phone')), archived: data.get('status') === 'archived',
      }));
      setEditor(null);
      setQuery('');
      setStatus('all');
      await refresh();
      toast(current ? 'Resident updated.' : 'Resident added.');
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Could not save resident.', 'err');
    } finally {
      setBusy(false);
    }
  }

  const term = query.trim().toLowerCase();
  const visible = rows.filter(r =>
    (status === 'all' || r.archived === (status === 'archived')) &&
    [r.name, r.email, r.phone].some(value => value?.toLowerCase().includes(term)));
  const active = rows.filter(r => !r.archived).length;

  return <>
    <div className="page-head">
      <div className="left"><h1>Residents</h1></div>
      <button className="btn btn--primary" onClick={() => setEditor('new')}><i className="fa-solid fa-user-plus" /> Add resident</button>
    </div>
    <section className="card">
      <div className="resident-tools">
        <div className="search-wrap">
          <input ref={searchInput} type="text" aria-label="Search residents" placeholder="Search by name, email or phone" value={query} onChange={e => setQuery(e.target.value)} />
          {query.length > 0 && (
            <button
              type="button"
              className="search-clear"
              aria-label="Clear search"
              title="Clear search"
              onClick={() => {
                setQuery('');
                searchInput.current?.focus();
              }}
            >
              <i className="fa-solid fa-xmark" aria-hidden="true" />
            </button>
          )}
        </div>
        <Dropdown ariaLabel="Resident status" value={status} onChange={setStatus} options={[
          { value: 'all', label: `All residents (${rows.length})` },
          { value: 'active', label: `Active (${active})` },
          { value: 'archived', label: `Deactivated (${rows.length - active})` },
        ]} />
      </div>
      {loading ? <p className="empty">Loading residents…</p> :
        error ? <p role="alert">Could not load residents. <button className="btn btn--ghost" onClick={refresh}>Retry</button></p> :
        !visible.length ? <p className="empty">{rows.length ? 'No residents match your search or filter.' : 'Add your first resident to get started.'}</p> :
        <table className="tbl staff-table resident-table">
          <thead><tr><th>Resident</th><th>Phone</th><th>Reports</th><th>Status</th><th>Actions</th></tr></thead>
          <tbody>{visible.map(r => <tr key={r.id}>
            <td><strong>{r.name}</strong><small>{r.email}</small></td>
            <td data-label="Phone">{r.phone || '—'}</td>
            <td data-label="Reports">{r.reports}</td>
            <td data-label="Duty"><span className={'badge badge--' + (r.archived ? 'cancelled' : 'completed')}>{r.archived ? 'Deactivated' : 'Active'}</span></td>
            <td><div className="table-actions">
              <button className="btn btn--ghost btn--sm" aria-label={'Edit ' + r.name} onClick={() => setEditor(r)}>Edit</button>
              {sandbox && !r.archived && <Link className="btn btn--ghost btn--sm" to={'/sandbox?resident=' + r.id}>Simulate report</Link>}
            </div></td>
          </tr>)}</tbody>
        </table>}
    </section>
    {editor && <Modal title={current ? 'Edit resident' : 'Add resident'} busy={busy} onClose={() => setEditor(null)}>
      <form onSubmit={save}>
        <label className="field"><span className="lbl">Full name</span><input type="text" name="name" required maxLength={100} defaultValue={current?.name} /></label>
        <label className="field"><span className="lbl">Email</span><input type="email" name="email" required maxLength={254} defaultValue={current?.email} /></label>
        <label className="field"><span className="lbl">Phone (optional)</span><input type="tel" name="phone" maxLength={25} defaultValue={current?.phone} /></label>
        {!sandbox && !USE_MOCK && !current && <label className="field"><span className="lbl">Initial password</span><input type="password" name="password" minLength={8} required autoComplete="new-password" /></label>}
        {current && <>
          <FormDropdown label="Status" name="status" defaultValue={current.archived ? 'archived' : 'active'}
            options={[{ value: 'active', label: 'Active' }, { value: 'archived', label: current.archived ? 'Deactivated' : 'Deactivate' }]} />
          <small>Deactivating a resident keeps existing reports{sandbox && ' and removes the resident from demo report selection'}.</small>
        </>}
        <div className="modal-actions">
          <button className="btn btn--primary" disabled={busy} aria-busy={busy}>{current ? 'Save changes' : 'Add resident'}</button>
        </div>
      </form>
    </Modal>}
  </>;
}
