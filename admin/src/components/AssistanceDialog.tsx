import { useState } from 'react';
import type { Ticket, User } from '../models';
import { professionLabel } from '../api/professions';
import Modal from './Modal';
import Dropdown from './Dropdown';

type Mode = 'together' | 'support';

interface Props {
  ticket: Ticket;
  staff: User[];
  workerId?: number;
  busy: boolean;
  onClose: () => void;
  onSubmit: (mode: Mode, colleague: number, note: string) => void;
}

export default function AssistanceDialog({ ticket, staff, workerId, busy, onClose, onSubmit }: Props) {
  const pending = ticket.requests?.some(r => r.type === 'co_worker' && r.status === 'pending');
  const started = ticket.status === 'in_progress';
  const isPrimary = workerId !== undefined && workerId === ticket.assignee_id;
  const canRequestSupport = isPrimary && started;
  const [mode, setMode] = useState<Mode | null>(!canRequestSupport && !pending ? 'together' : null);
  const [colleague, setColleague] = useState<number | ''>('');
  const [note, setNote] = useState('');
  const support = mode === 'support';
  const canSubmit = !busy && !!colleague && (support ? canRequestSupport && !!note.trim() : mode === 'together' && !pending);
  const options = staff.filter(s =>
    s.role === 'staff' && !s.archived && s.duty_status === 'on_duty' &&
    s.id !== workerId && s.id !== ticket.assignee_id &&
    (support ? s.zones.includes(ticket.zone) && !ticket.work_tasks?.some(task =>
      task.task_status === 'blocked' && task.assignee_id === s.id) : s.id !== ticket.co_assignee_id)
  ).map(s => ({ value: s.id, label: [s.name, ...s.professions.map(professionLabel)].join(' · ') }));

  function choice(value: Mode, label: string, description: string, disabled = false) {
    return (
      <label className="assistance-option">
        <input type="radio" name="assistance" value={value} checked={mode === value} disabled={disabled}
          onChange={() => { setMode(value); setColleague(''); setNote(''); }} />
        <span><strong>{label}</strong><small>{description}</small></span>
      </label>
    );
  }

  return (
    <Modal title="Request Assistance" busy={busy} onClose={onClose}>
      <fieldset className="assistance-options" disabled={busy}>
        <legend>What kind of help do you need?</legend>
        {choice('together', 'Work Together', pending
          ? 'A co-worker request is awaiting admin approval.'
          : 'Keep working. A colleague joins you after admin approval.', pending)}
        {isPrimary && choice('support', 'Specialist Support', started
          ? 'Pause your work and assign a prerequisite directly to a colleague. No admin approval needed.'
          : 'Start processing this ticket before requesting specialist support.', !canRequestSupport)}
      </fieldset>
      {mode && (options.length ? <>
        <div className="field">
          <span className="lbl">{support ? 'Specialist in Zone ' + ticket.zone : 'Co-worker'}</span>
          <Dropdown<number | ''> ariaLabel="On-duty colleague" value={colleague} onChange={setColleague}
            options={[{ value: '', label: 'Choose an on-duty colleague' }, ...options]} />
        </div>
        <label className="field">
          <span className="lbl">{support ? 'What needs to be done first?' : 'How can they help? (optional)'}</span>
          <textarea value={note} disabled={busy} required={support} maxLength={500}
            onChange={e => setNote(e.target.value)}
            placeholder={support ? 'Fix the leak before cleaning can continue.' : 'Help move the equipment.'} />
        </label>
      </> : <p role="status">{support ? 'No eligible specialist is on duty in Zone ' + ticket.zone + '.' : 'No other eligible co-worker is on duty.'}</p>)}
      <div className="modal-actions">
        <button className="btn btn--primary" disabled={!canSubmit}
          onClick={() => canSubmit && mode && colleague && onSubmit(mode, colleague, note.trim())}>
          {support ? 'Assign support task' : mode ? 'Send to admin' : 'Select assistance type'}
        </button>
      </div>
    </Modal>
  );
}
