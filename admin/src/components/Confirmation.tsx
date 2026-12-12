import { useState } from 'react';
import type { TicketRequest } from '../models';
import { displayTime } from '../util';
import Modal from './Modal';

type Options = {
  title: string;
  subject: string;
  detail: string;
  action: string;
  tone?: 'ok' | 'danger' | 'primary';
  requireReason?: boolean;
};

export function requestDecision(req: TicketRequest, approve: boolean, number: string, title: string): Options {
  const action = approve ? 'Approve' : 'Decline';
  const types = { co_worker: 'co-worker', reject_review: 'rejection', more_time: 'extension', reassign: 'reassignment', cancel: 'cancellation' };
  const detail = req.type === 'co_worker' ? 'Add ' + (req.to_staff_name || 'the requested worker') + ' as a co-worker.'
    : req.type === 'more_time' ? 'Extend the deadline to ' + displayTime(req.new_due_at) + '.'
    : req.type === 'reassign' ? 'Return this ticket to the queue for reassignment.'
    : req.type === 'cancel' ? 'Cancel this ticket.' : 'Reject this ticket.';
  return {
    title: action + ' ' + types[req.type] + ' request?',
    subject: number + ' · ' + title,
    detail: 'Requested by ' + req.from_staff_name + '. ' + (approve ? detail : 'The ticket will stay unchanged.'),
    action,
    tone: approve ? 'ok' : 'danger',
  };
}

// Keep the confirmation inside its page so it inherits the workspace theme.
export function useConfirmation() {
  const [pending, setPending] = useState<(Options & { resolve: (answer: string | null) => void }) | null>(null);
  const ask = (options: Options) => new Promise<string | null>(resolve => setPending({ ...options, resolve }));
  const finish = (answer: string | null) => {
    setPending(null);
    pending?.resolve(answer);
  };
  const dialog = pending && (
    <Modal title={pending.title} onClose={() => finish(null)}>
      <form className="confirmation" onSubmit={event => {
        event.preventDefault();
        const reason = String(new FormData(event.currentTarget).get('reason') ?? '').trim();
        if (!pending.requireReason || reason) finish(reason || pending.action);
      }}>
        <strong>{pending.subject}</strong>
        <p>{pending.detail}</p>
        {pending.requireReason && <label className="field">
          <span className="lbl">Reason for removal</span>
          <textarea name="reason" required maxLength={500} rows={3}
            onChange={e => e.target.setCustomValidity(e.target.value.trim() ? '' : 'Enter a reason.')} />
        </label>}
        <div className="modal-actions">
          <button type="button" className="btn btn--ghost" onClick={() => finish(null)}>Cancel</button>
          <button className={'btn btn--' + (pending.tone ?? 'primary')} type="submit">{pending.action}</button>
        </div>
      </form>
    </Modal>
  );
  return [ask, dialog] as const;
}
