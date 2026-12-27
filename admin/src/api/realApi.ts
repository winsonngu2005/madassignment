import type {
  AssignPayload,
  Category,
  CommunityFeed,
  CommunityPost,
  CompletePayload,
  DutyStatus,
  EditTicketPayload,
  LoginResult,
  NewStaffPayload,
  RejectPayload,
  RequestType,
  Stats,
  Ticket,
  TicketBundle,
  TicketFilter,
  TicketRequest,
  StaffPatch,
  User,
} from '../models';
import { API_BASE } from './config';
import { clearStoredAuth } from './keys';

export class ApiError extends Error {
  status: number;
  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

function qs(params: Record<string, string | number | undefined | null>): string {
  const pairs = Object.entries(params)
    .filter(([, v]) => v !== undefined && v !== null && v !== '')
    .map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(String(v))}`);
  return pairs.length ? `?${pairs.join('&')}` : '';
}

const versions = new Map<number, number>();
export async function request<T>(
  path: string,
  init: RequestInit = {},
  opts: { skipAuth?: boolean } = {},
): Promise<T> {
  const headers: Record<string, string> = {
    Accept: 'application/json',
    ...(init.headers as Record<string, string> | undefined),
  };
  headers['X-MyHanns'] = 'dashboard';
  const ticketId = Number(path.match(/^\/admin\/tickets\/(\d+)/)?.[1]);
  if (init.method && !path.includes('/requests/') && versions.has(ticketId)) headers['If-Match'] = String(versions.get(ticketId));

  const res = await fetch(`${API_BASE}${path}`, { ...init, headers });
  const body = await res.json().catch(() => null);

  if (res.status === 401 && !opts.skipAuth) {
    clearStoredAuth();
    window.location.assign('/login');
    throw new ApiError('Session expired — please sign in again.', 401);
  }
  if (!res.ok || !body || body.success !== true) {
    throw new ApiError(body?.message ?? `Request failed (HTTP ${res.status}).`, res.status);
  }
  if (body.data?.ticket?.version) versions.set(body.data.ticket.id, body.data.ticket.version);
  if (init.method && ticketId) window.dispatchEvent(new Event('queuechange'));
  if (path.startsWith('/admin/tickets?') || path === '/admin/tickets') {
    for (const row of body.data) versions.set(row.id,row.version);
  }
  return (body.data ?? null) as T;
}

function jsonInit(method: string, payload: unknown): RequestInit {
  return { method, headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(payload) };
}

type Resident = Awaited<ReturnType<typeof import('./mock/mockApi').mockApi.listResidents>>[number];
export const realApi = {
  async getCommunity(includeModeration: boolean): Promise<CommunityFeed> {
    const [notices, reports, forum] = await Promise.all([
      includeModeration ? request<CommunityPost[]>('/announcements') : [],
      includeModeration ? request<CommunityPost[]>('/admin/moderation') : [],
      request<CommunityPost[]>('/forum'),
    ]);
    return { notices, reports, forum };
  },
  replyToDiscussion: (id: number, body: string) =>
    request<void>(`/forum/${id}/reply`, jsonInit('POST', { body })),
  publishNotice: (title: string, body: string) =>
    request<void>('/announcements', jsonInit('POST', { title, body })),
  hideCommunityPost: (id: number, notice: boolean, reason: string) =>
    request<void>(`/${notice ? 'announcements' : 'forum'}/${id}/hide`, jsonInit('POST', { reason })),
  dismissCommunityReports: (id: number) =>
    request<void>(`/admin/moderation/${id}/dismiss`, jsonInit('POST', {})),
  listResidents: () => request<Resident[]>('/admin/residents'),
  saveResident: (id: number | undefined, data: Pick<User,'name'|'phone'|'email'|'archived'> & {password?: string}) =>
    request<void>(id ? '/admin/residents/'+id : '/admin/residents', jsonInit(id ? 'PATCH' : 'POST', data)),
  async login(email: string, password: string, rememberMe: boolean): Promise<LoginResult> {
    versions.clear();
    return request<LoginResult>('/admin/login', jsonInit('POST', { email, password, remember_me: rememberMe }), { skipAuth: true });
  },

  async listStaff(): Promise<User[]> {
    return request<User[]>('/admin/staff');
  },

  async addStaff(payload: NewStaffPayload): Promise<User> {
    return request<User>('/admin/staff', jsonInit('POST', payload));
  },

  async updateStaff(id: number, patch: StaffPatch): Promise<User> {
    return request<User>(`/admin/staff/${id}`, jsonInit('PATCH', patch));
  },

  async deleteStaff(id: number): Promise<void> {
    await request<void>(`/admin/staff/${id}`, { method: 'DELETE' });
  },

  async updateDutyStatus(id: number, duty_status: DutyStatus): Promise<User> {
    return request<User>(`/admin/staff/${id}/duty`, jsonInit('PATCH', { duty_status }));
  },

  async listCategories(): Promise<Category[]> {
    return request<Category[]>('/admin/categories');
  },

  async listTickets(filter: TicketFilter): Promise<Ticket[]> {
    const tickets = await request<Ticket[]>(
      `/admin/tickets${qs({
        status: filter.status,
        category_id: filter.category_id,
        priority: filter.priority,
        zone: filter.zone,
        assignee_id: filter.assignee_id,
        scope: filter.scope,
        search: filter.search,
      })}`,
    );
    return tickets;
  },

  async getTicket(id: number): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}`);
  },

  async deleteTicket(id: number): Promise<void> {
    await request<void>(`/admin/tickets/${id}`, { method: 'DELETE' });
  },

  async acceptTicket(id: number): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/accept`, jsonInit('PATCH', {}));
  },

  async forceAccept(id: number): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/force-accept`, jsonInit('PATCH', {}));
  },

  async assignTicket(id: number, payload: AssignPayload): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/assign`, jsonInit('PATCH', payload));
  },

  async editTicket(id: number, payload: EditTicketPayload): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/edit`, jsonInit('PATCH', payload));
  },

  async startTicket(id: number): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/start`, jsonInit('PATCH', {}));
  },

  async callForSupport(id: number, helper_id: number, reason: string): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/support`, jsonInit('POST', { helper_id, reason }));
  },

  async completeTicket(id: number, payload: CompletePayload): Promise<TicketBundle> {
    const form = new FormData();
    if (payload.note) form.append('note', payload.note);
    if (payload.relay_tasks?.length) form.append('relay_tasks', JSON.stringify(payload.relay_tasks));
    payload.photos.forEach((f) => form.append('photos[]', f));
    return request<TicketBundle>(`/admin/tickets/${id}/complete`, { method: 'POST', body: form });
  },

  async rejectTicket(id: number, payload: RejectPayload): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/reject`, jsonInit('PATCH', payload));
  },

  async requestRejectReview(id: number, reason: string): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/request`, jsonInit('POST', { type: 'reject_review', reason }));
  },

  async requestCoWorker(id: number, toStaffId: number, reason?: string): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/request`, jsonInit('POST', { type: 'co_worker', to_staff_id: toStaffId, reason }));
  },

  async requestMoreTime(id: number, newDueAt: string, reason?: string): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/request`, jsonInit('POST', { type: 'more_time', new_due_at: newDueAt, reason }));
  },

  async requestReassign(id: number, reason: string): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/request`, jsonInit('POST', { type: 'reassign', reason }));
  },

  async requestCancel(id: number, reason: string): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/request`, jsonInit('POST', { type: 'cancel', reason }));
  },

  async approveRequest(ticketId: number, requestId: number): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${ticketId}/requests/${requestId}/approve`, jsonInit('PATCH', {}));
  },

  async rejectRequest(ticketId: number, requestId: number): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${ticketId}/requests/${requestId}/reject`, jsonInit('PATCH', {}));
  },

  async listRequests(): Promise<{ ticket_id: number; ticket_no: string; ticket_title: string; request: TicketRequest }[]> {
    return request<{ ticket_id: number; ticket_no: string; ticket_title: string; request: TicketRequest }[]>('/admin/requests');
  },

  async releaseToPool(id: number): Promise<TicketBundle> {
    return request<TicketBundle>(`/admin/tickets/${id}/release`, jsonInit('PATCH', {}));
  },

  async getStats(): Promise<Stats> {
    return request<Stats>('/admin/stats');
  },
};

export type { RequestType };
