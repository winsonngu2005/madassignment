import { useConfirmation, requestDecision } from '../components/Confirmation';
import { useLiveRefresh } from '../api/updates';
import AssistanceDialog from '../components/AssistanceDialog';
import { displayTime } from '../util';
import { USE_MOCK } from '../api/config';
import { ApiError } from '../api/realApi';
import { sampleCompletionFile } from '../api/mock/db';
import { useCallback, useEffect, useRef, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import { useWorkspace } from '../api/workspace';
import Modal from '../components/Modal';
import PhotoViewer from '../components/PhotoViewer';
import PriorityTag from '../components/PriorityTag';
import StatusBadge from '../components/StatusBadge';
import StatusStepper from '../components/StatusStepper';
import Dropdown from '../components/Dropdown';
import { useAuth } from '../auth';
import type { AssignPayload, EditTicketPayload, Priority, TicketBundle, TicketRequest, User } from '../models';
import { toast, withProgress } from '../util';

function pad(n: number) {
  return String(n).padStart(2, '0');
}

/** 'YYYY-MM-DD HH:MM:SS' -> 'YYYY-MM-DDTHH:MM' for <input type="datetime-local"> */
function toLocalInput(ts: string): string {
  if(ts.endsWith('Z')) return defaultDue(0,new Date(ts));
  return ts.slice(0, 16).replace(' ', 'T');
}

function fromLocalInput(v: string): string {
  return `${v.replace('T', ' ')}:00`;
}

function defaultDue(slaHours: number, base: Date = new Date()): string {
  const d = new Date(base.getTime() + slaHours * 3_600_000);
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

const REQ_LABEL: Record<string, string> = {
  reject_review: 'rejection',
  co_worker: 'co-worker',
  more_time: 'extension',
  reassign: 'reassignment',
  cancel: 'cancellation',
};

export default function TicketDetailPage() {
  const [ask, confirmation] = useConfirmation();
  const { api, sandbox } = useWorkspace();
  const { id } = useParams<{ id: string }>();
  const navigate = useNavigate();
  const from = useLocation().state?.from as string | undefined;
  const origin = from === '/requests' || from?.startsWith('/tickets?') ? from : '/tickets';
  const { user, isAdmin } = useAuth();
  const ticketId = Number(id);

  const [bundle, setBundle] = useState<TicketBundle | null>(null);
  const [staff, setStaff] = useState<User[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  const [viewerPhoto, setViewerPhoto] = useState<string | null>(null);
  const [dialog, setDialog] = useState<
    | 'assign'
    | 'complete'
    | 'reject'
    | 'edit'
    | 'release'
    | 'assistance'
    | 'moreTime'
    | 'reassignReq'
    | 'cancelReq'
    | null
  >(null);
  const [busy, setBusy] = useState(false);

  const generation = useRef(0);
  useLiveRefresh(async () => {
    const current = generation.current;
    try {
      const updated = await api.getTicket(ticketId);
      if (current !== generation.current) return;
      setBundle(updated);
      setError('');
      setStaff(await api.listStaff());
    } catch (err) {
      if (current !== generation.current) return;
      if (err instanceof ApiError && [403,404].includes(err.status)) setBundle(null);
      setError(err instanceof Error ? err.message : 'Could not refresh the ticket.');
    }
  }, loading || busy || !!confirmation || !!dialog || !!viewerPhoto);

  const load = useCallback(async () => {
    generation.current++;
    setLoading(true);
    setError('');
    try {
      setBundle(await api.getTicket(ticketId));
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to load ticket.');
    } finally {
      setLoading(false);
    }
  }, [api, ticketId]);

  useEffect(() => {
    void load();
  }, [load]);

  useEffect(() => {
    void api.listStaff().then(setStaff).catch(() => undefined);
  }, [api]);

  const ticket = bundle?.ticket;
  const slaHours = ticket?.category_code
    ? { lighting: 48, garbage: 24, facility: 72, noise: 48 }[ticket.category_code] ?? 48
    : 48;

  const run = async (fn: () => Promise<TicketBundle>, okMsg: string) => {
    generation.current++;
    setBusy(true);
    try {
      const result = await withProgress(fn());
      if (!isAdmin && result.ticket.assignee_id !== user?.id && result.ticket.co_assignee_id !== user?.id && result.ticket.status !== 'pending') navigate(origin, {replace:true});
      else setBundle(result);
      setDialog(null);
      toast(okMsg);
    } catch (err) {
      if (err instanceof ApiError && [404,409].includes(err.status)) { setDialog(null); setBundle(null); void load(); }
      toast(err instanceof Error ? err.message : 'Action failed.', 'err');
    } finally {
      setBusy(false);
    }
  };

  // ---- assign dialog state ----
  const [assigneeId, setAssigneeId] = useState<number | ''>('');
  const [assignPriority, setAssignPriority] = useState<Priority>('normal');
  const [assignDue, setAssignDue] = useState('');
  const [assignNote, setAssignNote] = useState('');

  const openAssign = () => {
    if (ticket) {
      setAssigneeId(ticket.assignee_id ?? staff.find((member) => member.duty_status === 'on_duty')?.id ?? '');
      setAssignPriority(ticket.priority);
      setAssignDue(ticket.due_at ? toLocalInput(ticket.due_at) : defaultDue(slaHours));
    }
    setDialog('assign');
  };

  // ---- admin edit dialog state (assignee + target + priority + note) ----
  const [editAssignee, setEditAssignee] = useState<number | ''>('');
  const [editDue, setEditDue] = useState('');
  const [editPriority, setEditPriority] = useState<Priority>('normal');
  const [editNote, setEditNote] = useState('');

  const openEdit = () => {
    if (ticket) {
      setEditAssignee(ticket.assignee_id ?? staff.find((member) => member.duty_status === 'on_duty')?.id ?? '');
      setEditPriority(ticket.priority);
      setEditDue(ticket.due_at ? toLocalInput(ticket.due_at) : defaultDue(slaHours));
      setEditNote('');
    }
    setDialog('edit');
  };

  // ---- complete dialog state ----
  const [completeNote, setCompleteNote] = useState('');
  const [completePhotos, setCompletePhotos] = useState<File[]>([]);
  const [completePreviews, setCompletePreviews] = useState<string[]>([]);
  const [relayTasks, setRelayTasks] = useState<string[]>([]);

  useEffect(() => () => completePreviews.forEach(url => URL.revokeObjectURL(url)), [completePreviews]);

  const onPickPhotos = (files: FileList | File[] | null) => {
    const picked = Array.from(files ?? []).slice(0, 3);
    setCompletePhotos(picked);
    setCompletePreviews(picked.map((f) => URL.createObjectURL(f)));
  };

  // ---- reject dialog state ----
  const [rejectReason, setRejectReason] = useState('');

  // ---- staff request dialog state ----
  const [moreTimeDue, setMoreTimeDue] = useState('');
  const [moreTimeNote, setMoreTimeNote] = useState('');
  const [reassignReason, setReassignReason] = useState('');
  const [cancelReason, setCancelReason] = useState('');

  // ---- admin request decisions ----
  const decideRequest = async (req: TicketRequest, approve: boolean) => {
    if (!ticket || !await ask(requestDecision(req, approve, ticket.ticket_no, ticket.title))) return;
    void run(
      () =>
        approve
          ? api.approveRequest(ticketId, req.id)
          : api.rejectRequest(ticketId, req.id),
      approve ? 'Request approved.' : 'Request declined.',
    );
  };

  if (loading && !bundle) return <div className="spinner" role="status">Loading ticket…</div>;
  if (error && !bundle) return <div className="err-box">{error}</div>;
  if (!ticket || !bundle) return null;

  const staffOptions = staff.filter((s) => s.duty_status === 'on_duty').map((s) => ({ value: s.id, label: s.name }));
  const priorityOptions = [
    { value: 'urgent' as const, label: 'urgent' },
    { value: 'normal' as const, label: 'normal' },
    { value: 'low' as const, label: 'low' },
  ];

  const assistanceButton = (
    <button className="btn btn--primary" disabled={busy} onClick={() => setDialog('assistance')}>
      <i className="fa-solid fa-handshake-angle" aria-hidden="true" />
      Request Assistance
    </button>
  );

  const pendingRequests = (ticket.requests ?? []).filter((r) => r.status === 'pending');
  const handledRequests = (ticket.requests ?? []).filter((r) => r.status !== 'pending');
  const isMine = ticket.is_public || user?.id === ticket.assignee_id || user?.id === ticket.co_assignee_id || ticket.offered_staff_ids?.includes(user?.id ?? -1);

  return (
    <>
      {confirmation}
      {error && <div role="alert" className="err-box">{error}</div>}
      {busy && !dialog && <div className="saving-status" role="status">Updating ticket…</div>}
      <div className="detail-back">
        <button className="btn btn--ghost" onClick={() => navigate(origin, {replace:true})}>
          <i className="fa-solid fa-arrow-left" aria-hidden="true" />
          {origin === '/requests' ? 'Back to requests' : origin.includes('scope=unassigned') ? 'Back to unassigned' : 'Back to pool'}
        </button>
      </div>

      <div className="card">
        <h1>
          <span style={{ fontFamily: 'Consolas, monospace', fontSize: 16 }}>{ticket.ticket_no}</span>{' '}
          {ticket.acceptance_status === 'awaiting_acceptance' ? <span className="badge badge--completed">Awaiting Acceptance</span> : <StatusBadge status={ticket.status} />} <PriorityTag priority={ticket.priority} />
          {ticket.is_demo && <span className="badge badge--demo">DEMO</span>}
          {ticket.auto_assigned && (
            <span className="zone-tag" title="Auto-matched from zone + category">
              {ticket.assignee_id ? 'Auto-assigned' : 'Offered to staff'}
            </span>
          )}
          {ticket.is_public && !ticket.assignee_id && <span className="badge badge--demo">public pool</span>}
        </h1>
        <p style={{ margin: '4px 0 0', fontWeight: 600 }}>{ticket.title}</p>
        <StatusStepper key={ticket.status} ticket={ticket} logs={bundle.logs} />
        {(ticket.admin_attention || ticket.acceptance_status === 'rework') && <div className="ticket-alert"><b>Admin coordination needed.</b> {ticket.admin_attention_reason || 'This ticket needs review.'} Handoffs: {ticket.handoff_count ?? 0}. {ticket.rework_reason && <>Rework reason: {ticket.rework_reason}</>}</div>}
        {ticket.acceptance_status === 'awaiting_acceptance' && <div className="info-banner"><b>Awaiting resident acceptance.</b> Auto-accept is due {ticket.acceptance_due_at ? displayTime(ticket.acceptance_due_at) : '48 hours after completion'}.</div>}
      </div>

      {['pending','accepted','in_progress'].includes(ticket.status) && (isAdmin || isMine) && (
      <div className="card" style={{ marginTop: 16 }}>
        <h2>Actions</h2>

        {isAdmin && (
          <div className="action-row">
            {ticket.status === 'pending' && (
              <>
                <button className="btn btn--primary" disabled={busy} onClick={openEdit}>
                  <i className="fa-solid fa-user-pen" aria-hidden="true" />
                  {ticket.assignee_id ? 'Edit assignment' : 'Assign staff'}
                </button>
                {ticket.assignee_id && <button className="btn btn--ghost" disabled={busy}
                  onClick={() => void run(() => api.forceAccept(ticket.id), 'Staff forced to accept.')}>
                  Force accept
                </button>}
                <button className="btn btn--danger" disabled={busy} onClick={() => setDialog('reject')}>
                  <i className="fa-solid fa-ban" aria-hidden="true" />
                  Reject
                </button>
                <button
                  className="btn btn--ghost"
                  disabled={busy}
                  onClick={() => setDialog('release')}
                  title="Clear the assignee so any staff can take it"
                >
                  <i className="fa-solid fa-share-nodes" aria-hidden="true" />
                  Put in public pool
                </button>
              </>
            )}
            {ticket.status === 'accepted' && (
              <>
                <button className="btn btn--primary" disabled={busy} onClick={openAssign}>
                  <i className="fa-solid fa-user-gear" aria-hidden="true" />
                  Edit assignment
                </button>
                {(sandbox || USE_MOCK) && <button
                  className="btn btn--ok"
                  disabled={busy}
                  onClick={() => void run(() => api.startTicket(ticket.id), 'Work started.')}
                >
                  <i className="fa-solid fa-play" aria-hidden="true" />
                  Start solving
                </button>}
                <button
                  className="btn btn--ghost"
                  disabled={busy}
                  onClick={() => setDialog('release')}
                  title="Send it back to pending in the public pool"
                >
                  <i className="fa-solid fa-share-nodes" aria-hidden="true" />
                  Put in public pool
                </button>
              </>
            )}
            {ticket.status === 'in_progress' && (
              <>
                <button className="btn btn--primary" disabled={busy} onClick={openAssign}>
                  <i className="fa-solid fa-user-gear" aria-hidden="true" />
                  Edit assignment
                </button>
                {(sandbox || USE_MOCK) && <button className="btn btn--ok" disabled={busy} onClick={() => setDialog('complete')}>
                  <i className="fa-solid fa-clipboard-check" aria-hidden="true" />
                  Mark completed
                </button>}
              </>
            )}
          </div>
        )}

        {!isAdmin && isMine && (
          <div className="action-row">
            {ticket.status === 'pending' && (
              <>
                <button
                  className="btn btn--ok"
                  disabled={busy}
                  onClick={() => void run(() => api.acceptTicket(ticket.id), 'Ticket accepted.')}
                >
                  <i className="fa-solid fa-check" aria-hidden="true" />
                  Accept
                </button>
                <button className="btn btn--danger" disabled={busy} onClick={() => setDialog('reject')}>
                  <i className="fa-solid fa-ban" aria-hidden="true" />
                  Reject
                </button>
              </>
            )}
            {ticket.status === 'accepted' && (
              <>
                <button className="btn btn--ok" disabled={busy} onClick={() => void run(() => api.startTicket(ticket.id), 'Work started.')}>
                  <i className="fa-solid fa-play" aria-hidden="true" />
                  Start Processing
                </button>
                {assistanceButton}
                <button className="btn btn--danger" disabled={busy} onClick={() => setDialog('reject')}>
                  <i className="fa-solid fa-ban" aria-hidden="true" />
                  Reject
                </button>
              </>
            )}
            {ticket.status === 'in_progress' && (
              <>
                <button className="btn btn--ok" disabled={busy} onClick={() => setDialog('complete')}>
                  <i className="fa-solid fa-clipboard-check" aria-hidden="true" />
                  Mark completed
                </button>
                {assistanceButton}
                <button
                  className="btn btn--primary"
                  disabled={busy}
                  onClick={() => {
                    setMoreTimeDue(ticket.due_at ? toLocalInput(ticket.due_at) : defaultDue(slaHours));
                    setDialog('moreTime');
                  }}
                >
                  <i className="fa-regular fa-clock" aria-hidden="true" />
                  Ask for more time
                </button>
                <button className="btn btn--primary" disabled={busy} onClick={() => setDialog('reassignReq')}>
                  <i className="fa-solid fa-people-arrows" aria-hidden="true" />
                  Ask to change staff
                </button>
                <button className="btn btn--danger" disabled={busy} onClick={() => setDialog('cancelReq')}>
                  <i className="fa-solid fa-circle-xmark" aria-hidden="true" />
                  Ask to cancel
                </button>
              </>
            )}
          </div>
        )}

        <p style={{ color: 'var(--ink-soft)', margin: '10px 0 0' }}>
          {isAdmin
            ? 'Changes appear in the resident’s ticket history.'
            : 'Admin approval is required for co-workers, extensions, reassignment, rejection and cancellation.'}
        </p>
      </div>

      )}
      {ticket.work_tasks && ticket.work_tasks.length > 0 && <div className="card" style={{ marginTop: 16 }}><h2>Work plan</h2><div className="work-task-list">{ticket.work_tasks.map((task) => <div key={task.id} className={`work-task${task.task_status === 'blocked' ? ' is-blocked' : ''}`}><span><b>{task.sequence_no}. {task.task_label}</b><small style={{ display: 'block', color: 'var(--ink-soft)' }}>{task.assignee_name || 'Awaiting assignment'}{task.blocked_by_task_id ? ' · waiting for prerequisite' : ''}</small></span><span className={`badge badge--${task.task_status === 'completed' ? 'completed' : task.task_status === 'blocked' ? 'rejected' : task.task_status === 'in_progress' ? 'in_progress' : 'pending'}`}>{task.task_status.replace('_', ' ')}</span></div>)}</div></div>}

      <div className="grid-2" style={{ marginTop: 16 }}>
        <div>
          <div className="card">
            <h2>Report</h2>
            <dl className="dl">
              <dt>Resident</dt>
              <dd>{ticket.resident_name}</dd>
              <dt>Category</dt>
              <dd>{ticket.category_name}</dd>
              <dt>Zone</dt>
              <dd>Zone {ticket.zone}</dd>
              <dt>Priority</dt>
              <dd>
                <PriorityTag priority={ticket.priority} />
              </dd>
              <dt>Reported at</dt>
              <dd>{displayTime(ticket.created_at)}</dd>
              <dt>Location</dt>
              <dd>{ticket.location_desc}</dd>
              <dt>Description</dt>
              <dd>{ticket.description ?? '—'}</dd>
            </dl>
          </div>

          <div className="card">
            <h2>Processing</h2>
            <dl className="dl">
              <dt>Assignee</dt>
              <dd>
                {ticket.assignee_name ?? '—'}
                {ticket.auto_assigned && (
                  <span className="zone-tag" title="Auto-matched from zone + category">
                    auto: {ticket.zone}
                  </span>
                )}
              </dd>
              {ticket.co_assignee_name && (
                <>
                  <dt>Co-worker</dt>
                  <dd>{ticket.co_assignee_name}</dd>
                </>
              )}
              <dt>Due by</dt>
              <dd>
                {ticket.due_at ? (
                  ['accepted','in_progress'].includes(ticket.status) && new Date(ticket.due_at.replace(' ', 'T')).getTime() < Date.now() ? (
                    <span className="overdue-flag">{displayTime(ticket.due_at)} — overdue</span>
                  ) : (
                    displayTime(ticket.due_at)
                  )
                ) : (
                  '—'
                )}
              </dd>
              <dt>Accepted at</dt>
              <dd>{displayTime(ticket.accepted_at)}</dd>
              <dt>Completed at</dt>
              <dd>{displayTime(ticket.completed_at)}</dd>
              {ticket.reject_reason && (
                <>
                  <dt>Rejection reason</dt>
                  <dd>{ticket.reject_reason}</dd>
                </>
              )}
              {ticket.cancelled_reason && (
                <>
                  <dt>Cancelled reason</dt>
                  <dd>{ticket.cancelled_reason}</dd>
                </>
              )}
            </dl>
          </div>

          {bundle.rating && (
            <div className="card">
              <h2>Resident rating</h2>
              <div className="rating-box">
                <span className="stars">
                  {'★'.repeat(bundle.rating.stars)}
                  {'☆'.repeat(5 - bundle.rating.stars)}
                </span>
                <span style={{ color: 'var(--ink-soft)' }}>{bundle.rating.comment ?? 'No comment.'}</span>
              </div>
            </div>
          )}
        </div>

        <div>
          <div className="card">
            <h2>Site photos ({ticket.photo_urls.length})</h2>
            {ticket.photo_urls.length ? (
              <div className="photo-strip">
                {ticket.photo_urls.map((u, i) => (
                  <img
                    key={i}
                    className="ph"
                    src={u}
                    alt={`site photo ${i + 1}`}
                    onClick={() => setViewerPhoto(u)}
                  />
                ))}
              </div>
            ) : (
              <div className="empty">No photos attached.</div>
            )}
          </div>

          <div className="card">
            <h2>Status history</h2>
            <ul className="timeline">
              {bundle.logs.map((l) => (
                <li key={l.id}>
                  <div className="t-head">
                    {l.from_status ? (
                      <StatusBadge status={l.from_status} />
                    ) : (
                      <span className="badge badge--cancelled">new</span>
                    )}
                    <span style={{ color: 'var(--ink-faint)' }}>→</span>
                    <StatusBadge status={l.to_status} />
                    <span className="t-when">{displayTime(l.created_at)}</span>
                  </div>
                  <div style={{ fontSize: 12.5, color: 'var(--ink-soft)', marginTop: 2 }}>by {l.actor_name}</div>
                  {l.note && <div className="t-note">{l.note}</div>}
                  {l.photo_urls && l.photo_urls.length > 0 && (
                    <div className="t-photos">
                      {l.photo_urls.map((u, i) => (
                        <img key={i} src={u} alt={`log photo ${i + 1}`} onClick={() => setViewerPhoto(u)} />
                      ))}
                    </div>
                  )}
                </li>
              ))}
            </ul>
          </div>
        </div>
      </div>

      {/* ---------- staff requests to the admin ---------- */}
      {isAdmin && pendingRequests.length > 0 && (
        <div className="card" style={{ marginTop: 16 }}>
          <h2>Staff requests on this ticket</h2>
          <div className="req-list">
            {pendingRequests.map((r) => (
              <div key={r.id} className="req-row">
                <div className="req-text">
                  <b>{r.from_staff_name}</b> requests {REQ_LABEL[r.type] ?? r.type}
                  {r.type === 'co_worker' && <> — pull in {r.to_staff_name}</>}
                  {r.type === 'more_time' && <> — new target {displayTime(r.new_due_at)}</>}
                  {r.reason ? `: ${r.reason}` : ''}
                  <div className="req-when">{displayTime(r.created_at)}</div>
                </div>
                <div className="req-actions">
                  <button
                    className="btn btn--sm btn--ok"
                    disabled={busy}
                    onClick={() => decideRequest(r, true)}
                  >
                    <i className="fa-solid fa-check" aria-hidden="true" />
                    Approve
                  </button>
                  <button
                    className="btn btn--sm btn--danger"
                    disabled={busy}
                    onClick={() => decideRequest(r, false)}
                  >
                    <i className="fa-solid fa-xmark" aria-hidden="true" />
                    Decline
                  </button>
                </div>
              </div>
            ))}
          </div>
        </div>
      )}
      {handledRequests.length > 0 && (
        <div className="card" style={{ marginTop: 16 }}>
          <h2>Request history</h2>
          <ul className="timeline">
            {handledRequests.map((r) => (
              <li key={r.id}>
                <div className="t-head">
                  <span className={`badge badge--${r.status === 'approved' ? 'completed' : 'rejected'}`}>
                    {r.status}
                  </span>
                  <span>{REQ_LABEL[r.type] ?? r.type} — {r.from_staff_name}</span>
                  <span className="t-when">{displayTime(r.created_at)}</span>
                </div>
                {r.reason && <div className="t-note">{r.reason}</div>}
              </li>
            ))}
          </ul>
        </div>
      )}

      {/* ---------- dialogs ---------- */}

      {dialog === 'assign' && (
        <Modal busy={busy} title="Assign / adjust ticket" onClose={() => setDialog(null)}>
          <div className="field">
            <span className="lbl">Assignee</span>
            <Dropdown
              value={assigneeId}
              onChange={(v) => setAssigneeId(v)}
              ariaLabel="Assignee"
              options={staffOptions}
            />
          </div>
          <div className="field">
            <span className="lbl">Priority</span>
            <Dropdown
              value={assignPriority}
              onChange={(v) => setAssignPriority(v as Priority)}
              ariaLabel="Priority"
              options={priorityOptions}
            />
          </div>
          <div className="field">
            <span className="lbl">Target completion (default SLA: {slaHours} h)</span>
            <input
              type="datetime-local"
              value={assignDue}
              onChange={(e) => setAssignDue(e.target.value)}
            />
          </div>
          <div className="field">
            <span className="lbl">Note (optional)</span>
            <textarea
              value={assignNote}
              onChange={(e) => setAssignNote(e.target.value)}
              placeholder="e.g. bring a spare LED panel…"
            />
          </div>
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--primary"
              disabled={busy || !assigneeId || !assignDue}
              onClick={() =>
                void run(
                  () =>
                    api.assignTicket(ticket.id, {
                      assignee_id: Number(assigneeId),
                      priority: assignPriority,
                      due_at: fromLocalInput(assignDue),
                      note: assignNote.trim() || undefined,
                    } satisfies AssignPayload),
                  'Ticket assigned.',
                )
              }
            >
              <i className="fa-solid fa-user-gear" aria-hidden="true" />
              Assign
            </button>
          </div>
        </Modal>
      )}

      {dialog === 'edit' && (
        <Modal busy={busy} title={ticket.assignee_id ? 'Edit assignment' : 'Assign staff'} onClose={() => setDialog(null)}>
          <div className="info-banner">
            Change the responsible staff, the target completion, the priority — the note goes into the
            status history.
          </div>
          <div className="field">
            <span className="lbl">Responsible staff</span>
            <Dropdown
              value={editAssignee}
              onChange={(v) => setEditAssignee(v)}
              ariaLabel="Responsible staff"
              options={staffOptions}
            />
          </div>
          <div className="field">
            <span className="lbl">Priority</span>
            <Dropdown
              value={editPriority}
              onChange={(v) => setEditPriority(v as Priority)}
              ariaLabel="Priority"
              options={priorityOptions}
            />
          </div>
          <div className="field">
            <span className="lbl">Target completion</span>
            <input
              type="datetime-local"
              value={editDue}
              onChange={(e) => setEditDue(e.target.value)}
            />
          </div>
          <div className="field">
            <span className="lbl">Note (optional, into status history)</span>
            <textarea
              value={editNote}
              onChange={(e) => setEditNote(e.target.value)}
              placeholder="Why this change, instructions for the new staff…"
            />
          </div>
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--primary"
              disabled={busy || !editAssignee || !editDue}
              onClick={() =>
                void run(
                  () =>
                    api.editTicket(ticket.id, {
                      assignee_id: Number(editAssignee),
                      priority: editPriority,
                      due_at: fromLocalInput(editDue),
                      note: editNote.trim() || undefined,
                    } satisfies EditTicketPayload),
                  'Ticket edited.',
                )
              }
            >
              <i className="fa-solid fa-floppy-disk" aria-hidden="true" />
              Save changes
            </button>
          </div>
        </Modal>
      )}

      {dialog === 'release' && (
        <Modal busy={busy} title="Put ticket in the public pool" onClose={() => setDialog(null)}>
          <div className="info-banner">
            The ticket keeps its zone + category but loses its assignee; any staff (from either zone)
            can accept it from their Ticket Pool.
          </div>
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--primary"
              disabled={busy}
              onClick={() => void run(() => api.releaseToPool(ticket.id), 'Ticket released to the public pool.')}
            >
              <i className="fa-solid fa-share-nodes" aria-hidden="true" />
              Release
            </button>
          </div>
        </Modal>
      )}

      {dialog === 'complete' && (
        <Modal busy={busy} title="Mark ticket completed" onClose={() => setDialog(null)}>
          <div className="field">
            <span className="lbl">Does another colleague need to relay / wrap up?</span>
            <div className="chip-row">{[{ code: 'cleaner', label: 'Cleaning / mopping' }, { code: 'masonry_odd_job', label: 'Masonry / odd-job' }].map((task) => <button key={task.code} type="button" className={`chip${relayTasks.includes(task.code) ? ' is-on' : ''}`} onClick={() => setRelayTasks((current) => current.includes(task.code) ? current.filter((x) => x !== task.code) : [...current, task.code])}>{task.label}{relayTasks.includes(task.code) ? ` · Step ${relayTasks.indexOf(task.code) + 1}` : ''}</button>)}</div>
            <small className="muted">Select relay jobs in the order they should happen.</small>
          </div>
          <div className="field">
            <span className="lbl">Completion note</span>
            <textarea
              value={completeNote}
              onChange={(e) => setCompleteNote(e.target.value)}
              placeholder="What was done, parts replaced, follow-up needed…"
            />
          </div>
          <div className="field">
            <span className="lbl">After-repair photos (maximum 3)</span>
            <input type="file" accept="image/*" multiple onChange={(e) => onPickPhotos(e.target.files)} />
            {sandbox && !completePhotos.length && <button type="button" className="btn btn--ghost" onClick={() => onPickPhotos([sampleCompletionFile()])}>Use sandbox sample image</button>}
          </div>
          {completePreviews.length > 0 && (
            <div className="photo-preview">
              {completePreviews.map((src, i) => (
                <img key={i} src={src} alt={`preview ${i + 1}`} />
              ))}
            </div>
          )}
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--ok"
              disabled={busy || !completePhotos.length}
              onClick={() =>
                void run(
                  () =>
                    api.completeTicket(ticket.id, {
                      note: completeNote.trim() || undefined,
                      photos: completePhotos,
                      relay_tasks: relayTasks,
                    }),
                  'Ticket completed.',
                )
              }
            >
              <i className="fa-solid fa-clipboard-check" aria-hidden="true" />
              Complete
            </button>
          </div>
        </Modal>
      )}

      {dialog === 'assistance' && (
        <AssistanceDialog
          ticket={ticket}
          staff={staff}
          workerId={user?.id}
          busy={busy}
          onClose={() => setDialog(null)}
          onSubmit={(mode, colleague, note) => {
            if (mode === 'support') {
              void run(() => api.callForSupport(ticket.id, colleague, note), 'Support assigned. Your work is paused.');
            } else {
              void run(() => api.requestCoWorker(ticket.id, colleague, note || undefined), 'Co-worker request sent to the admin.');
            }
          }}
        />
      )}

      {dialog === 'reject' && (
        <Modal busy={busy}
          title={isAdmin ? 'Reject ticket' : 'Request rejection'}
          onClose={() => setDialog(null)}
        >
          {isAdmin ? (
            <div className="info-banner">
              The staff asked to reject this ticket — check the requests panel before rejecting on
              their behalf.
            </div>
          ) : (
            <div className="info-banner">
              Your rejection goes to the admin first. If they approve, the ticket is rejected; if
              they decline, it stays with you.
            </div>
          )}
          <div className="field">
            <span className="lbl">Reason (required, shown to the resident)</span>
            <textarea
              value={rejectReason}
              onChange={(e) => setRejectReason(e.target.value)}
              placeholder="e.g. outside community jurisdiction — forwarded to municipal council…"
            />
          </div>
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--danger"
              disabled={busy || !rejectReason.trim()}
              onClick={() =>
                void run(
                  () =>
                    isAdmin
                      ? api.rejectTicket(ticket.id, { reason: rejectReason.trim() })
                      : api.requestRejectReview(ticket.id, rejectReason.trim()),
                  isAdmin ? 'Ticket rejected.' : 'Rejection request sent to the admin.',
                )
              }
            >
              <i className="fa-solid fa-ban" aria-hidden="true" />
              {isAdmin ? 'Reject ticket' : 'Send request'}
            </button>
          </div>
        </Modal>
      )}

      {dialog === 'moreTime' && (
        <Modal busy={busy} title="Ask for more time" onClose={() => setDialog(null)}>
          <div className="field">
            <span className="lbl">New target completion</span>
            <input
              type="datetime-local"
              value={moreTimeDue}
              onChange={(e) => setMoreTimeDue(e.target.value)}
            />
          </div>
          <div className="field">
            <span className="lbl">Reason (optional)</span>
            <textarea
              value={moreTimeNote}
              onChange={(e) => setMoreTimeNote(e.target.value)}
              placeholder="e.g. waiting for a spare part delivery…"
            />
          </div>
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--primary"
              disabled={busy || !moreTimeDue}
              onClick={() =>
                void run(
                  () =>
                    api.requestMoreTime(
                      ticket.id,
                      fromLocalInput(moreTimeDue),
                      moreTimeNote.trim() || undefined,
                    ),
                  'Extension request sent to the admin.',
                )
              }
            >
              <i className="fa-regular fa-clock" aria-hidden="true" />
              Send request
            </button>
          </div>
        </Modal>
      )}

      {dialog === 'reassignReq' && (
        <Modal busy={busy} title="Ask to change staff" onClose={() => setDialog(null)}>
          <div className="info-banner">
            The admin decides: send you back, assign someone else, or release the ticket to the
            public pool.
          </div>
          <div className="field">
            <span className="lbl">Reason (required)</span>
            <textarea
              value={reassignReason}
              onChange={(e) => setReassignReason(e.target.value)}
              placeholder="e.g. this needs a noise-control officer, not an electrician…"
            />
          </div>
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--primary"
              disabled={busy || !reassignReason.trim()}
              onClick={() =>
                void run(() => api.requestReassign(ticket.id, reassignReason.trim()), 'Reassignment request sent to the admin.')
              }
            >
              <i className="fa-solid fa-people-arrows" aria-hidden="true" />
              Send request
            </button>
          </div>
        </Modal>
      )}

      {dialog === 'cancelReq' && (
        <Modal busy={busy} title="Ask to cancel the ticket" onClose={() => setDialog(null)}>
          <div className="info-banner">
            Only the admin can actually cancel; if they approve, the resident sees the ticket as
            cancelled with your reason.
          </div>
          <div className="field">
            <span className="lbl">Reason (required)</span>
            <textarea
              value={cancelReason}
              onChange={(e) => setCancelReason(e.target.value)}
              placeholder="e.g. resident confirmed the issue fixed itself…"
            />
          </div>
          <div className="modal-actions">
            <button className="btn btn--ghost" disabled={busy} onClick={() => setDialog(null)}>
              Cancel
            </button>
            <button
              className="btn btn--danger"
              disabled={busy || !cancelReason.trim()}
              onClick={() =>
                void run(() => api.requestCancel(ticket.id, cancelReason.trim()), 'Cancellation request sent to the admin.')
              }
            >
              <i className="fa-solid fa-circle-xmark" aria-hidden="true" />
              Send request
            </button>
          </div>
        </Modal>
      )}

      {viewerPhoto && (
        <PhotoViewer
          src={viewerPhoto}
          downloadName={`${ticket.ticket_no.replace(/[^A-Za-z0-9-]/g, '_')}.jpg`}
          onClose={() => setViewerPhoto(null)}
        />
      )}
    </>
  );
}
