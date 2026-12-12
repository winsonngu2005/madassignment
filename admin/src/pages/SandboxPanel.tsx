import { useEffect, useState } from 'react';
import { Link, Navigate, useNavigate, useSearchParams } from 'react-router-dom';
import { useWorkspace } from '../api/workspace';
import { FormDropdown } from '../components/Dropdown';
import { createSandboxTicket, sandboxApi } from '../api/mock/mockApi';
import type { Category, Priority, Zone } from '../models';
import { toast, withProgress } from '../util';

export default function SandboxPanel() {
  const { sandbox } = useWorkspace();
  return sandbox ? <DemoSetup /> : <Navigate to="/tickets" replace />;
}

function DemoSetup() {
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const [residents, setResidents] = useState<Awaited<ReturnType<typeof sandboxApi.listResidents>>>([]);
  async function loadResidents() {
    setResidents((await sandboxApi.listResidents()).filter(r => !r.archived));
  }
  const [categories, setCategories] = useState<Category[]>([]);
  const [restoring, setRestoring] = useState(false);
  const [resetting, setResetting] = useState(false);
  useEffect(() => {
    loadResidents().catch(() => toast('Could not load residents.', 'err'));
    sandboxApi.listCategories().then(setCategories).catch(() => toast('Could not load categories.', 'err'));
  }, []);

  async function reset() {
    setRestoring(true);
    try {
      await sandboxApi.resetDemo();
      await withProgress(sandboxApi.listTickets({}));
      await loadResidents();
      setResetting(false);
      toast('Demo residents, tickets and staff requests restored.');
      navigate('/sandbox', { replace: true });
    } catch {
      toast('Could not restore the demo. Check browser storage.', 'err');
    } finally {
      setRestoring(false);
    }
  }

  return <>
    <div className="page-head">
      <div className="left"><h1>Demo setup</h1><p>Rehearse a complete workflow with local tickets, staff and reports.</p></div>
      <button className="btn btn--ghost" onClick={() => setResetting(true)}><i className="fa-solid fa-rotate-left" /> Reset demo</button>
    </div>
    {resetting && <div className="card" role="alert">
      <h2>Restore the starting data?</h2>
      <p>This replaces all sandbox residents, tickets, staff changes, photos and decisions in this browser. Normal records are unaffected.</p>
      <div className="actions"><button className="btn btn--ghost" onClick={() => setResetting(false)}>Cancel</button>
        <button className="btn btn--danger" disabled={restoring} aria-busy={restoring} onClick={() => void reset()}>Restore demo data</button></div>
    </div>}
    <div className="scenario-grid">
      <Link to="/tickets?scope=unassigned"><i className="fa-solid fa-user-plus" /><strong>Assign a ticket</strong>Choose a pending issue, set a deadline and assign a staff member.</Link>
      <Link to="/requests"><i className="fa-regular fa-clock" /><strong>Review a deadline</strong>Approve the lift repair extension, then check the overdue count.</Link>
      <Link to="/statistics"><i className="fa-solid fa-chart-line" /><strong>Show the impact</strong>Compare ticket totals, overdue work and resident ratings.</Link>
    </div>
    <form className="card demo-form" onSubmit={event => {
      event.preventDefault();
      const data = new FormData(event.currentTarget);
      try {
        const ticket = createSandboxTicket(String(data.get('title')), String(data.get('location')), data.get('zone') as Zone, data.get('priority') as Priority, Number(data.get('category')), Number(data.get('resident')));
        toast('Report added to the sandbox ticket pool.');
        navigate('/tickets?search=' + encodeURIComponent(ticket.ticket_no));
      } catch (e) { toast(e instanceof Error ? e.message : 'Could not add report.', 'err'); }
    }}>
      <h2>Simulate a resident report</h2>
      <p>Use the example or enter your own issue. The report follows the same routing rules as other sandbox tickets.</p>
      <div className="demo-fields">
        <FormDropdown label="Resident" name="resident" key={params.get('resident')} defaultValue={Number(params.get('resident'))}
          options={residents.map(r => ({ value: r.id, label: `${r.name} · ${r.email}` }))} />
        <label>Issue<input name="title" type="text" required defaultValue="Leaking pipe" /></label>
        <label>Location<input name="location" type="text" required defaultValue="Block A, Level 2" /></label>
        <FormDropdown label="Category" name="category" defaultValue={5}
          options={categories.map(c => ({ value: c.id, label: c.name }))} />
        <FormDropdown label="Zone" name="zone" options={['A', 'B'].map(value => ({ value, label: value }))} />
        <FormDropdown label="Priority" name="priority" options={[
          { value: 'urgent', label: 'Urgent' }, { value: 'normal', label: 'Normal' }, { value: 'low', label: 'Low' },
        ]} />
      </div>
      {!residents.length && <p>Add or restore an active resident in <Link to="/residents">Residents</Link> to submit a report.</p>}
      <button className="btn btn--primary" disabled={!categories.length || !residents.length}>Create and view ticket <i className="fa-solid fa-arrow-right" /></button>
    </form>
  </>;
}
