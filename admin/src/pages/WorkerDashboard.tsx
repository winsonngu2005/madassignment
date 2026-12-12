import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { USE_MOCK } from '../api';
import { useWorkspace } from '../api/workspace';
import { useAuth } from '../auth';
import PriorityTag from '../components/PriorityTag';
import StatusBadge from '../components/StatusBadge';
import type { Ticket } from '../models';
import { groupOf } from '../queue';

const groups = {
  active: ['My open tickets', 'clipboard-list', 'You have no open assignments.'],
  available: ['Available to take', 'hand', 'No offers or public tickets are available.'],
  overdue: ['Overdue', 'clock', 'You have no overdue assignments.'],
  completed: ['Completed', 'circle-check', 'No completed assignments yet.'],
};
type Group = keyof typeof groups;

function deadline(ticket: Ticket) {
  return ticket.due_at ? Date.parse(ticket.due_at.replace(' ', 'T')) : Infinity;
}

export default function WorkerDashboard() {
  const { user } = useAuth();
  const { api } = useWorkspace();
  const [tickets, setTickets] = useState<Ticket[] | null>(null);
  const [error, setError] = useState('');
  const [selection, setSelection] = useState<Group>();

  useEffect(() => {
    let stopped = false;
    let timer: number;
    async function refresh() {
      try {
        const list = await api.listTickets({});
        if (!stopped) {
          setTickets(list);
          setError('');
        }
      } catch (err) {
        if (!stopped) setError(err instanceof Error ? err.message : 'Could not load tickets.');
      } finally {
        if (!stopped) timer = window.setTimeout(refresh, 5000);
      }
    }
    void refresh();
    return () => { stopped = true; window.clearTimeout(timer); };
  }, [api, user?.id]);

  if (!user || !tickets) return error ? <div className="err-box">{error}</div> : <div className="spinner" role="status">Loading your tickets…</div>;

  const mine = tickets.filter(t => t.assignee_id === user.id || t.co_assignee_id === user.id);
  const active = mine.filter(t => groupOf(t) === 'open').sort((a, b) => deadline(a) - deadline(b));
  const available = tickets.filter(t => t.status === 'pending' && !t.assignee_id &&
    (t.is_public || t.offered_staff_ids?.includes(user.id)));
  const rows = {
    active, available,
    overdue: active.filter(t => deadline(t) < Date.now()),
    completed: mine.filter(t => t.status === 'completed'),
  };
  const selected = selection ?? (!active.length && available.length ? 'available' : 'active');

  return (
    <>
      <div className="page-head">
        <div className="left">
          <h1>Worker Dashboard <span className="mock-flag">{USE_MOCK ? 'MOCK DATA' : 'LIVE DATA'}</span></h1>
          <p>Review your assignments, shared jobs and new offers.</p>
        </div>
        <Link className="btn btn--ghost" to="/zones">My Zones</Link>
      </div>
      {error && <div className="err-box">{error}</div>}
      <div className="kpi-grid">
        {(Object.keys(groups) as Group[]).map(key => (
          <button key={key} className="kpi worker-filter" aria-pressed={selected === key} onClick={() => setSelection(key)}>
            <div className="n">{rows[key].length}<i className={'fa-solid fa-' + groups[key][1]} aria-hidden="true" /></div>
            <div className="l">{groups[key][0]}</div>
          </button>
        ))}
      </div>
      <section className="card worker-jobs">
        <h2>{groups[selected][0]}</h2>
        {!rows[selected].length && <p>{groups[selected][2]}</p>}
        {rows[selected].map(t => (
          <Link key={t.id} to={'/tickets/' + t.id}>
            <div>
              <small>{t.ticket_no} · Zone {t.zone}</small>
              <strong>{t.title}</strong>
              <span>{t.location_desc}</span>
            </div>
            {selected === 'available' ? <b>{t.offered_staff_ids?.includes(user.id) ? 'Offered to you' : 'Public pool'}</b>
              : selected !== 'completed' && <span className={deadline(t) < Date.now() ? 'due-overdue' : ''}>{t.due_at ? 'Due ' + t.due_at.slice(0, 16).replace('T', ' ') : 'No due date'}</span>}
            <PriorityTag priority={t.priority} />
            <StatusBadge status={t.status} />
            <i className="fa-solid fa-chevron-right" aria-hidden="true" />
          </Link>
        ))}
      </section>
    </>
  );
}
