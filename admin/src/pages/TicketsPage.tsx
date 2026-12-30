import { useConfirmation } from '../components/Confirmation';
import { useLiveRefresh } from '../api/updates';
import { ApiError } from '../api/realApi';
import {USE_MOCK} from '../api/config';
import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { useWorkspace } from '../api/workspace';
import Dropdown from '../components/Dropdown';
import type { DropdownOption } from '../components/Dropdown';
import PriorityTag from '../components/PriorityTag';
import StatusBadge from '../components/StatusBadge';
import SlidingTabs from '../components/SlidingTabs';
import { DismissButton } from '../components/Modal';
import { useAuth } from '../auth';
import type { Category, Priority, Ticket, TicketStatus, User, Zone } from '../models';
import { compareTicketPriority, groupOf, needsAssignment } from '../queue';
import { displayTime, toast, withProgress } from '../util';

type StatusFilter = Exclude<TicketStatus, 'completed'> | '';
type RatingFilter = '' | 'unrated' | 1 | 2 | 3 | 4 | 5;

const STATUS_OPTIONS: StatusFilter[] = [
  '',
  'pending',
  'accepted',
  'in_progress',
  'rejected',
  'cancelled',
];

const RATING_OPTIONS: DropdownOption<RatingFilter>[] = [
  { value: '', label: 'All ratings' },
  { value: 5, label: '5 stars' },
  { value: 4, label: '4 stars' },
  { value: 3, label: '3 stars' },
  { value: 2, label: '2 stars' },
  { value: 1, label: '1 star' },
  { value: 'unrated', label: 'Unrated' },
];

type SortKey = 'priority' | 'newest' | 'due';

const STATUS_LABEL: Record<StatusFilter, string> = { '': 'All statuses', pending: 'Pending', accepted: 'Accepted', in_progress: 'In Progress', rejected: 'Rejected', cancelled: 'Cancelled' };

function AssigneeAvatar({ id, name }: { id: Ticket['assignee_id']; name: string }) {
  const key = id == null ? name.trim().toLowerCase().replace(/\s+/g, ' ') : String(id);
  let hash = 0;
  for (let index = 0; index < key.length; index++) {
    hash = (Math.imul(hash, 31) + key.charCodeAt(index)) | 0;
  }

  const initials = name.trim().split(/\s+/, 2).map(word => word[0]).join('');
  return <span className={(hash & 1) === 0 ? 'person' : 'person person--blue'}>
    <b aria-hidden="true">{initials}</b>{name}
  </span>;
}

export default function TicketsPage() {
  const [ask, confirmation] = useConfirmation();
  const { api, sandbox } = useWorkspace();
  const navigate = useNavigate();
  const { isAdmin, user } = useAuth();
  const [params, setParams] = useSearchParams();
  const tab = params.get('scope') === 'unassigned' ? 'all' : params.get('tab') || 'all';
  const showCompleted = tab === 'completed';
  const [expanded, setExpanded] = useState(() => ['status','due','priority','category','zone','assignee','rating'].some(k => params.has(k)));
  function update(values: Record<string, string | number>) {
    const next = new URLSearchParams(params);
    for (const [key, value] of Object.entries(values)) {
      if (value === '') next.delete(key);
      else next.set(key, String(value));
    }
    setParams(next, { replace: true });
  }

  const [tickets, setTickets] = useState<Ticket[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const latestRequest = useRef(0);

  const status = showCompleted ? '' : STATUS_OPTIONS.find(v => v === params.get('status')) ?? '';
  const ratingFilter = showCompleted ? RATING_OPTIONS.find(v => String(v.value) === params.get('rating'))?.value ?? '' : '';
  const priority = (params.get('priority') || '') as Priority | '';
  const category = Number(params.get('category')) || '';
  const zone = (params.get('zone') || '') as Zone | '';
  const assignee = params.get('assignee') ?? '';
  const dueBucket = (params.get('due') || '') as '' | 'none' | 'almost' | 'overdue';
  const search = params.get('search') || '';
  const sort = (params.get('sort') || 'priority') as SortKey;
  const [pendingRow, setPendingRow] = useState<{id: number; action: 'save' | 'delete'} | null>(null);
  const [rowEdits, setRowEdits] = useState<Record<number, { assigneeId?: number; dueChoice?: string }>>({});
  const [categories, setCategories] = useState<Category[]>([]);
  const [staff, setStaff] = useState<User[]>([]);
  const clearFilters = () => update({status:'', rating:'', priority:'', category:'', zone:'', assignee:'', due:'', search:''});

  // deep link support: /tickets?scope=unassigned from the sidebar badge
  const scope = params.get('scope') === 'unassigned' ? ('unassigned' as const) : undefined;

  useEffect(() => {
    api
      .listCategories()
      .then((list) => setCategories(list as Category[]))
      .catch(() => undefined);
    if (isAdmin) {
      api
        .listStaff()
        .then((list) => setStaff(list as User[]))
        .catch(() => undefined);
    }
  }, [api, isAdmin]);

  const filterCount = [ratingFilter, status, priority, category, zone, assignee, dueBucket].filter(Boolean).length;
  const reload = useCallback(async (silent = false, manual = false) => {
    const requestId = ++latestRequest.current;
    if (!silent) setLoading(true);
    setError('');
    try {
      const request = api.listTickets({
        includeRatings: showCompleted,
        priority,
        category_id: category || undefined,
        zone: zone || undefined,
        assignee_id: assignee || undefined,
        search: search.trim(),
        scope,
      });
      const results = await (manual ? withProgress(request) : request);
      if (requestId !== latestRequest.current) return;
      const visible = scope ? results.filter(needsAssignment) : results;
      setTickets(visible);
    } catch (err) {
      if (requestId === latestRequest.current) setError(err instanceof Error ? err.message : 'Failed to load tickets.');
    } finally {
      if (requestId === latestRequest.current) setLoading(false);
    }
  }, [api, priority, category, zone, assignee, search, scope, showCompleted]);

  // A row action may finish after the user changes the search or filters.
  const currentReload = useRef(reload);
  useEffect(() => {
    currentReload.current = reload;
    const id = window.setTimeout(() => {
      void reload();
    }, search ? 220 : 0);
    return () => {
      latestRequest.current++;
      window.clearTimeout(id);
    };
  }, [reload, search]);

  useLiveRefresh(async () => {
    await Promise.all([
      reload(true),
      isAdmin && api.listStaff().then(setStaff).catch(() => undefined),
    ]);
  }, loading || !!confirmation || !!pendingRow || Object.keys(rowEdits).length > 0);

  const filtered = useMemo(() => tickets.filter((ticket) => {
      if (dueBucket === 'none' && ticket.due_at) return false;
      if (dueBucket === 'almost' || dueBucket === 'overdue') {
        if (!ticket.due_at) return false;
        const remaining = new Date(ticket.due_at.replace(' ', 'T')).getTime() - Date.now();
        if (dueBucket === 'overdue' && (!['accepted','in_progress'].includes(ticket.status) || remaining >= 0)) return false;
        if (dueBucket === 'almost' && (groupOf(ticket) !== 'open' || remaining < 0 || remaining > 86_400_000)) return false;
      }
      return true;
    }), [tickets, dueBucket]);

  const sorted = useMemo(() => {
    const list = filtered.filter((ticket) => {
      if (status && ticket.status !== status) return false;
      if (!showCompleted) return tab === 'all' || groupOf(ticket) === tab;
      if (ticket.status !== 'completed') return false;
      if (ratingFilter === '') return true;
      if (ratingFilter === 'unrated') return ticket.rating === null;
      return ticket.rating?.stars === ratingFilter;
    });
    if (sort === 'newest') list.sort((a, b) => b.created_at.localeCompare(a.created_at));
    else if (sort === 'due') list.sort((a, b) => (a.due_at ?? '9999').localeCompare(b.due_at ?? '9999'));
    else list.sort(compareTicketPriority);
    return list;
  }, [filtered, status, sort, tab, showCompleted, ratingFilter]);

  const discardEdit = (id: number) => setRowEdits(all => {
    const next = { ...all };
    delete next[id];
    return next;
  });

  const savePoolRow = async (ticket: Ticket) => {
    setPendingRow({id: ticket.id, action: 'save'});
    const edit = rowEdits[ticket.id] ?? {};
    const dueAt = edit.dueChoice === 'none' ? null : edit.dueChoice && edit.dueChoice !== 'existing' ? new Date(Date.now() + Number(edit.dueChoice) * 86_400_000).toISOString() : ticket.due_at ?? null;
    try {
      if (edit.assigneeId && dueAt) await withProgress(api.assignTicket(ticket.id, { assignee_id: edit.assigneeId, priority: ticket.priority, due_at: dueAt }));
      else if (edit.assigneeId) await withProgress(api.editTicket(ticket.id, { assignee_id: edit.assigneeId, due_at: dueAt }));
      else await withProgress(api.editTicket(ticket.id, { ...(edit.assigneeId === 0 ? { assignee_id: null } : {}), due_at: dueAt }));
      discardEdit(ticket.id);
      await currentReload.current(true);
      toast('Ticket changes saved.');
    } catch (err) {
      if (err instanceof ApiError && [404, 409].includes(err.status)) {
        discardEdit(ticket.id);
        await currentReload.current(true);
      }
      toast(err instanceof Error ? err.message : 'Could not save ticket.', 'err');
    }
    finally { setPendingRow(null); }
  };

  const deletePoolRow = async (ticket: Ticket) => {
    if (!await ask({ title: 'Delete ticket?', subject: ticket.ticket_no + ' · ' + ticket.title, detail: 'This removes the ticket and its history.', action: 'Delete', tone: 'danger' })) return;
    setPendingRow({id: ticket.id, action: 'delete'});
    try { await withProgress(api.deleteTicket(ticket.id)); discardEdit(ticket.id); await currentReload.current(true); toast('Ticket deleted.'); }
    catch (err) { toast(err instanceof Error ? err.message : 'Could not delete ticket.', 'err'); }
    finally { setPendingRow(null); }
  };

  return (
    <>
      {confirmation}
      <div className="page-head">
        <div className="left">
          <h1>{scope ? 'Unassigned' : 'Ticket Pool'}</h1>
        </div>
        <div className="actions">
          <button className="btn btn--ghost" disabled={loading} aria-busy={loading} onClick={() => void reload(false, true)} title="Refresh">
            <i className="fa-solid fa-rotate-right" aria-hidden="true" />
            Refresh
          </button>
        </div>
      </div>

      <div className="card queue">
        {!scope && <SlidingTabs className="queue-tabs" label="Ticket groups">
          {Object.entries({all:'All tickets', open:'Open', completed:'Completed', closed:'Closed'}).map(([key, label]) =>
            <button key={key} aria-pressed={tab === key} onClick={() => update({tab:key, rating:'', status:''})}>
              {label} ({tab === key ? sorted.length : filtered.filter(t => key === 'all' || groupOf(t) === key).length})
            </button>)}
        </SlidingTabs>}
        <div className="queue-tools">
          <div className="search-wrap">
            <i className="fa-solid fa-magnifying-glass" /><input aria-label="Search tickets"
              type="text"
              placeholder={
                isAdmin
                  ? 'Search by issue, ticket no., zone or assignee…'
                  : 'Search ticket no / title / location / resident…'
              }
              value={search}
              onChange={(e) => update({search: e.target.value})}
            />
            {search.length > 0 && (
              <button
                type="button"
                className="search-clear"
                aria-label="Clear search"
                title="Clear search"
                onClick={() => update({search: ''})}
              >
                <i className="fa-solid fa-xmark" aria-hidden="true" />
              </button>
            )}
          </div>
          <button type="button" className="btn btn--ghost filter-toggle" aria-expanded={expanded} onClick={() => setExpanded(value => !value)}>
            <i className="fa-solid fa-filter" aria-hidden="true" />
            <span>Filters{filterCount > 0 && ` (${filterCount})`}</span>
            <i className="fa-solid fa-angle-down disclosure-arrow" aria-hidden="true" />
          </button>
          <Dropdown
            value={sort}
            onChange={(v) => update({sort: v})}
            ariaLabel="Sort tickets"
            options={[
              { value: 'priority', label: 'Sort by priority' },
              { value: 'newest', label: 'Newest first' },
              { value: 'due', label: 'Due soonest' },
            ]}
          />

        </div>
        {expanded && <div className="filterbar">
          {!scope && (showCompleted ? (
            <Dropdown value={ratingFilter} onChange={v => update({rating: v})} ariaLabel="Filter by rating" options={RATING_OPTIONS} />
          ) : (
            <Dropdown value={status} onChange={v => update({status: v, tab: 'all'})} ariaLabel="Filter by status" options={STATUS_OPTIONS.map((value) => ({ value, label: STATUS_LABEL[value] }))} />
          ))}
          <Dropdown
            value={priority}
            onChange={(v) => update({priority: v})}
            ariaLabel="Filter by priority"
            options={[
              { value: '' as const, label: 'All priorities' },
              { value: 'urgent', label: 'Urgent' },
              { value: 'normal', label: 'Normal' },
              { value: 'low', label: 'Low' },
            ]}
          />
          <Dropdown value={dueBucket} onChange={(value) => update({due: value})} ariaLabel="Filter by due date" options={[{ value: '', label: 'All due dates' }, { value: 'none', label: 'No due' }, { value: 'almost', label: 'Almost due' }, { value: 'overdue', label: 'Overdue' }]} />
          {isAdmin && (
            <>
              <Dropdown
                value={category}
                onChange={(v) => update({category: v})}
                ariaLabel="Filter by category"
                options={[
                  { value: '' as const, label: 'All categories' },
                  ...categories.map((c) => ({ value: c.id, label: c.name })),
                ]}
              />
              <Dropdown
                value={zone}
                onChange={(v) => update({zone: v})}
                ariaLabel="Filter by zone"
                options={[
                  { value: '' as const, label: 'All zones' },
                  { value: 'A' as const, label: 'Zone A' },
                  { value: 'B' as const, label: 'Zone B' },
                ]}
              />
              {!scope && <Dropdown
                value={assignee}
                onChange={(v) => update({assignee: v})}
                ariaLabel="Filter by staff"
                options={[
                  { value: '' as const, label: 'All staff' },
                  ...staff.map((s) => ({ value: String(s.id), label: s.name })),
                ]}
              />}
            </>
          )}
          <button className="btn btn--ghost clear-filters" type="button" onClick={clearFilters}>Clear All Filters</button>
        </div>}

        {error && <div className="err-box">{error}</div>}
        {loading && sorted.length === 0 ? (
          <div className="spinner" role="status">Loading tickets…</div>
        ) : sorted.length === 0 ? (
          <div className="empty queue-empty">
            <span role="status">No matching tickets.</span>
            {(filterCount > 0 || search) && (
              <button type="button" className="btn btn--ghost" onClick={clearFilters}>Clear filters</button>
            )}
          </div>
        ) : (
          <div className="table-wrap">
            <table className="tbl queue-table">
              <thead>
                <tr>
                  <th>Issue</th>

                  <th>Zone</th>
                  <th>Status</th>
                  <th>Priority</th>
                  <th>Assignee</th>
                  <th>Due</th>

                  {showCompleted && <th>Resident rating</th>}
                  <th aria-label="Actions" />
                </tr>
              </thead>
              <tbody key={tab}>
                {sorted.map((t) => (
                  <Fragment key={t.id}>
                  <tr className="ticket-row" onClick={() => navigate(`/tickets/${t.id}`, {state:{from:'/tickets?' + params.toString()}})}>
                    <td className="issue-cell">
                      <button className="issue-link" title={t.location_desc}>
                        {t.admin_attention && <i className="fa-solid fa-triangle-exclamation" aria-label="Admin attention required" />} {t.title}
                      </button>
                      <small title={`Reported ${displayTime(t.created_at)}`}>{t.ticket_no} · {t.category_name}</small>
                    </td>
                    <td className="ticket-zone">Zone {t.zone}<small className="place" title={t.location_desc}>{t.location_desc}</small></td>
                    <td className="ticket-status">
                      {t.acceptance_status === 'awaiting_acceptance' ? <span className="badge badge--completed">Awaiting Acceptance</span> : <StatusBadge status={t.status} />}
                    </td>
                    <td className="ticket-priority">
                      <PriorityTag priority={t.priority} />
                    </td>
                    <td className="ticket-assignee" onClick={(event) => event.stopPropagation()}>
                      <span className="ticket-field-label">Assignee</span>
                      {scope === 'unassigned' && isAdmin ? (
                        <Dropdown value={rowEdits[t.id]?.assigneeId ?? t.assignee_id ?? 0} onChange={(id) => setRowEdits((all) => ({ ...all, [t.id]: { ...all[t.id], assigneeId: id } }))} ariaLabel={`Assignee for ${t.ticket_no}`} options={[{ value: 0, label: 'None' }, ...staff.filter((member) => member.role === 'staff' && member.duty_status === 'on_duty').map((member) => ({ value: member.id, label: member.name }))]} />
                      ) : t.is_public && !t.assignee_id ? (
                        <span className="badge badge--demo">public pool</span>
                      ) : !t.assignee_id && t.offered_staff_ids?.length ? (
                        user?.role === 'staff' && t.offered_staff_ids.includes(user.id) ? (
                          <span className="badge badge--accepted">Offered to you</span>
                        ) : (
                          <>
                            <span className="badge badge--accepted" title="The system invited eligible staff to accept this ticket.">
                              {t.offered_staff_ids.length} staff invited
                            </span>
                            <small>Waiting for staff to accept</small>
                          </>
                        )
                      ) : t.assignee_name ? (
                        <AssigneeAvatar id={t.assignee_id} name={t.assignee_name} />
                      ) : (
                        <span className="none-value">{groupOf(t) === 'open' ? 'Unassigned' : '—'}</span>
                      )}
                    </td>
                    <td className={`ticket-time${['accepted','in_progress'].includes(t.status) && t.due_at && new Date(t.due_at.replace(' ', 'T')).getTime() < Date.now() ? ' due-overdue' : ''}`} onClick={(event) => event.stopPropagation()}>
                      <span className="ticket-field-label">Due</span>
                      {scope === 'unassigned' && isAdmin ? <Dropdown value={rowEdits[t.id]?.dueChoice ?? (t.due_at ? 'existing' : 'none')} onChange={(dueChoice) => setRowEdits((all) => ({ ...all, [t.id]: { ...all[t.id], dueChoice } }))} ariaLabel={`Due date for ${t.ticket_no}`} options={[{ value: 'existing', label: t.due_at ? displayTime(t.due_at) : 'Existing due date' }, { value: 'none', label: 'No due' }, { value: '1', label: 'Due in 1 day' }, { value: '2', label: 'Due in 2 days' }, { value: '7', label: 'Due in 7 days' }]} /> : t.due_at ? (
                        <span className="ticket-due-value" title={displayTime(t.due_at)}>{new Date(t.due_at.replace(' ', 'T')).toLocaleDateString('en-GB', {day:'numeric',month:'short',year:'numeric'})}</span>
                      ) : <span className="ticket-no-due">—</span>}
                    </td>
                    {showCompleted && (
                      <td className="ticket-rating">
                        {t.rating ? (
                          <>
                            <span className="stars" role="img" aria-label={`${t.rating.stars} out of 5 stars`}>
                              {'★'.repeat(t.rating.stars)}{'☆'.repeat(5 - t.rating.stars)}
                            </span>
                            {t.rating.comment && <span className="ticket-rating__remark">{t.rating.comment}</span>}
                          </>
                        ) : (
                          <span className="none-value">{t.rating === null ? 'Unrated' : 'Rating unavailable'}</span>
                        )}
                      </td>
                    )}
                    <td className="row-actions"><i className="fa-solid fa-chevron-right" aria-hidden="true" /></td>
                  </tr>
                  {scope && isAdmin && rowEdits[t.id] && (
                    <tr className="queue-edit">
                      <td colSpan={7}>
                        <div className="table-actions">
                          <span>Unsaved changes</span>
                          <button className="btn btn--sm btn--primary" disabled={!!pendingRow} aria-busy={pendingRow?.id === t.id && pendingRow.action === 'save'} onClick={() => void savePoolRow(t)}>Save</button>
                          {(sandbox || USE_MOCK) && <button className="btn btn--sm btn--danger" disabled={!!pendingRow} aria-busy={pendingRow?.id === t.id && pendingRow.action === 'delete'} onClick={() => void deletePoolRow(t)}>Delete</button>}
                          <DismissButton label="Discard ticket edits" disabled={!!pendingRow} onClose={() => discardEdit(t.id)} />
                        </div>
                      </td>
                    </tr>
                  )}
                  </Fragment>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </>
  );
}
