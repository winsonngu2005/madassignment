import type { Ticket } from './models';

export function needsAssignment(t: Ticket) {
  return t.status === 'pending' && !t.assignee_id && !t.is_public && !t.offered_staff_ids?.length;
}

export function groupOf(t: Ticket) {
  if (t.status === 'completed') return 'completed';
  if (t.status === 'rejected' || t.status === 'cancelled') return 'closed';
  return 'open';
}
