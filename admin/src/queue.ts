import type { Ticket } from './models';

const PRIORITY_RANK = { urgent: 3, normal: 2, low: 1 };

export function compareTicketPriority(a: Ticket, b: Ticket) {
  return PRIORITY_RANK[b.priority] - PRIORITY_RANK[a.priority] || b.created_at.localeCompare(a.created_at);
}

export function needsAssignment(t: Ticket) {
  return t.status === 'pending' && !t.assignee_id && !t.is_public && !t.offered_staff_ids?.length;
}

export function groupOf(t: Ticket) {
  if (t.status === 'completed') return 'completed';
  if (t.status === 'rejected' || t.status === 'cancelled') return 'closed';
  return 'open';
}
